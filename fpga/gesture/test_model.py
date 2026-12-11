import subprocess
import sys

import numpy as np
from webcam import EDGE_MODE, board, classify, edges, features, fit, packed, upload_model

background = np.zeros((64, 64), dtype=np.uint8)


def hand(fingers, offset):
    mask = background.copy()
    mask[28:55, 16+offset:48+offset] = 220
    for x in fingers:
        mask[8:36, x+offset:x+offset+5] = 220
    return features(mask, background)


# Finger positions for fist, open palm and peace, in firmware class order.
shapes = [[], [16, 23, 30, 37, 44], [23, 37]]


def check_mode(edge_mode):
    # Train at three horizontal offsets and test at a fourth (+1) across successive frames.
    samples = [[hand(shape, dx) for dx in (-2, 0, 2)] for shape in shapes]
    if edge_mode:
        samples = [[edges(frame) for frame in group] for group in samples]
    centers, bias = fit(samples)
    labels = (0, 1, 2, 1, 0, 2)

    if sys.argv[1:] == ["--board"]:
        with board() as send:
            upload_model(send, centers, bias)
            for label in labels:
                assert classify(hand(shapes[label], 1), centers, bias, send) == label
    else:
        # Each pair is a host word and its expected firmware reply.
        words = [(EDGE_MODE, EDGE_MODE)] if edge_mode else []
        for center, offset in zip(centers, bias):
            words.append((int(offset) & 0xffffffff, 0))
            words.extend((word, 0) for word in packed(center))
        for label in labels:
            frame = hand(shapes[label], 1)
            assert classify(frame, centers, bias) == label
            frame_words = packed(frame)
            words.extend((word, 0) for word in frame_words[:-1])
            words.append((frame_words[-1], label))
        stream = "".join(f"{word} {reply}\n" for word, reply in words)
        subprocess.run([sys.argv[1], "--mailbox"], input=stream, text=True, check=True)
    mode = "edge" if edge_mode else "coverage"
    print(f"Six synthetic gestures passed in {mode} mode")


check_mode(False)
check_mode(True)
