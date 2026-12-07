import argparse
from contextlib import contextmanager
from pathlib import Path
import socket
import subprocess
import sys

import cv2
import numpy as np

LABELS = ("fist", "open palm", "peace")
MODEL = Path(__file__).with_name("gestures.npz")


def features(roi, background):
    difference = cv2.absdiff(roi, background)
    mask = (difference > 30).astype(np.float32)
    # scale 8x8 occupancy to 0..127 (signed int8)
    small = cv2.resize(mask, (8, 8), interpolation=cv2.INTER_AREA)
    return np.rint(small * 127).astype(np.int32).ravel()


def fit(samples):
    # nearest centroid: argmin ||x - c||^2 == argmax (2*x*c - c*c)
    centers = np.rint([np.mean(group, axis=0) for group in samples]).astype(np.int32)
    return centers, -(centers * centers).sum(axis=1)


def packed(values):
    # little-endian packing (pixel 0 -> lane 0)
    data = values.astype(np.int8).tobytes()
    return [int.from_bytes(data[i:i + 4], "little") for i in range(0, len(data), 4)]


@contextmanager
def board():
    bridge = Path(__file__).with_name("bridge.tcl")
    # use local socket because quartus_stp buffers stdout on Windows
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        listener.settimeout(10)
        port = str(listener.getsockname()[1])
        with subprocess.Popen(["quartus_stp", "-t", str(bridge), port]) as process:
            try:
                connection, _ = listener.accept()
                with connection, connection.makefile("rwb", buffering=0) as link:
                    connection.settimeout(10)
                    if link.readline().strip() != b"READY":
                        raise RuntimeError("failed to open JTAG bridge")

                    def send(word):
                        bits = f"{int(word) & 0xffffffff:032b}\n"
                        connection.sendall(bits.encode("ascii"))
                        reply = link.readline().split()
                        if len(reply) != 2 or reply[0] != b"RESULT":
                            raise RuntimeError("bridge disconnected")
                        return int(reply[1], 2)

                    yield send
            finally:
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.terminate()


def load_model(send=None):
    with np.load(MODEL) as model:
        centers, bias = model["centers"], model["bias"]
    if send:
        for center, offset in zip(centers, bias):
            send(offset)
            for word in packed(center):
                send(word)
    return centers, bias


def classify(pixels, centers, bias, send=None):
    label = int(np.argmax(2 * (centers @ pixels) + bias))
    if send is None:
        return label
    # first 15 writes ack; 16th returns the predicted class
    for word in packed(pixels):
        received = send(word)
    if received != label:
        raise RuntimeError(f"mismatch: fpga={received}, python={label}")
    return received


def test_recording(path, send):
    centers, bias = load_model(send)
    correct = 0
    with np.load(path) as recording:
        for pixels, expected in zip(recording["frames"], recording["labels"]):
            actual = classify(pixels, centers, bias, send)
            correct += int(actual == expected)
            print(f"Held {LABELS[expected]}, board read {LABELS[actual]}", flush=True)
        total = len(recording["labels"])
    print(f"{correct}/{total} labelled test poses correct")
    return total > 0 and correct == total


def camera(mode, device, send=None, capture_path=None):
    samples = [[], [], []]
    if mode in ("preview", "board"):
        centers, bias = load_model(send)
    capture = cv2.VideoCapture(device, cv2.CAP_DSHOW if sys.platform == "win32" else cv2.CAP_ANY)
    trials = []
    background = None
    try:
        while True:
            ok, frame = capture.read()
            if not ok:
                raise RuntimeError("failed to read webcam frame")
            frame = cv2.flip(frame, 1)
            h, w = frame.shape[:2]
            size = min(w, h) // 2
            x, y = (w - size) // 2, (h - size) // 2
            roi = cv2.cvtColor(frame[y:y+size, x:x+size], cv2.COLOR_BGR2GRAY)
            label = None
            message = "Empty box: B to capture background"
            if background is not None:
                pixels = features(roi, background)
                if mode in ("train", "record"):
                    message = "1 fist / 2 palm / 3 peace: " + str([len(s) for s in samples])
                elif pixels.max() < 15:
                    message = "Place hand in box"
                else:
                    label = classify(pixels, centers, bias, send)
                    message = LABELS[label]
            cv2.rectangle(frame, (x, y), (x+size, y+size), (0, 255, 0), 2)
            cv2.putText(frame, message, (10, 30), cv2.FONT_HERSHEY_SIMPLEX, 0.6,
                        (0, 255, 0), 2)
            if mode == "board":
                cv2.putText(frame, "Mark pose: 1 fist / 2 palm / 3 peace", (10, h - 15),
                            cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 255, 0), 2)
            cv2.imshow("Gesture classifier", frame)
            key = cv2.waitKey(10) & 255
            if key in (27, ord("q")):
                break
            if key == ord("b"):
                background = roi.copy()
            elif mode in ("train", "record") and background is not None and key in b"123":
                if pixels.max() >= 15:
                    group = samples[key - ord("1")]
                    group.append(pixels.copy())
                    if mode == "record" and all(samples):
                        np.savez(capture_path, frames=np.concatenate(samples),
                                 labels=np.repeat(np.arange(len(samples)), [len(s) for s in samples]))
                        print("Saved labelled test poses", flush=True)
                        break
            elif mode == "board" and label is not None and key in b"123":
                expected = key - ord("1")
                trials.append(label == expected)
                print(f"Held {LABELS[expected]}, board read {LABELS[label]} "
                      f"({sum(trials)}/{len(trials)} correct)", flush=True)
            elif mode == "train" and key == ord("s"):
                if min(map(len, samples)) < 5:
                    print("Capture at least five examples per gesture.")
                    continue
                centers, bias = fit(samples)
                np.savez(MODEL, centers=centers, bias=bias)
                print("Saved", MODEL)
                break
    finally:
        capture.release()
        cv2.destroyAllWindows()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=["train", "record", "test-recording", "preview", "board"])
    parser.add_argument("--device", type=int, default=0)
    parser.add_argument("--capture-path", type=Path, help=".npz file for record or test-recording")
    args = parser.parse_args()
    if args.mode in ("record", "test-recording") and args.capture_path is None:
        parser.error(f"{args.mode} needs --capture-path")
    if args.mode == "test-recording":
        with board() as send:
            passed = test_recording(args.capture_path, send)
        sys.exit(0 if passed else 1)
    elif args.mode == "board":
        with board() as send:
            camera(args.mode, args.device, send)
    else:
        camera(args.mode, args.device, capture_path=args.capture_path)
