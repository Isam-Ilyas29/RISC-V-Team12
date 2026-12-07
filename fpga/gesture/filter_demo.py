import argparse

import cv2
import numpy as np

from webcam import board


def show_edges(camera_index):
    camera = cv2.VideoCapture(camera_index)
    try:
        with board() as send:
            send(0x46494C54)  # "FILT" mode
            while True:
                ok, frame = camera.read()
                if not ok:
                    raise RuntimeError("failed to read webcam frame")
                height, width = frame.shape[:2]
                side = min(height, width) // 2
                x, y = (width - side) // 2, (height - side) // 2
                crop = frame[y:y+side, x:x+side]
                gray = cv2.cvtColor(crop, cv2.COLOR_BGR2GRAY)
                pixels = cv2.resize(gray, (8, 8), interpolation=cv2.INTER_AREA)

                for row in ((-1, 0, 1), (-2, 0, 2), (-1, 0, 1)):
                    send(int.from_bytes(bytes(w & 255 for w in row), "little"))

                edges = np.zeros((6, 6), dtype=np.uint8)
                for (row, col), pixel in np.ndenumerate(pixels):
                    reply = send(int(pixel))
                    if row >= 2 and col >= 2:
                        if not reply & (1 << 31):
                            raise RuntimeError("missing valid flag from conv3x3")
                        edges[row-2, col-2] = min(255, (reply & 0x7fffffff) // 4)

                cv2.imshow("Camera crop", crop)
                cv2.imshow("FPGA edge response", cv2.resize(
                    edges, (240, 240), interpolation=cv2.INTER_NEAREST))
                if cv2.waitKey(1) & 255 in (27, ord("q")):
                    break
    finally:
        camera.release()
        cv2.destroyAllWindows()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--device", type=int, default=0)
    show_edges(parser.parse_args().device)
