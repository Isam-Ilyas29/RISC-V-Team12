import subprocess
import sys

import numpy as np
from webcam import LABELS, board, features, fit, packed

background = np.zeros((64, 64), dtype=np.uint8)


def hand(fingers, offset):
    mask = background.copy()
    mask[28:55, 16+offset:48+offset] = 220
    for x in fingers:
        mask[8:36, x+offset:x+offset+5] = 220
    return features(mask, background)


shapes = [[], [16, 23, 30, 37, 44], [23, 37]]
centers, bias = fit([[hand(shape, dx) for dx in (-2, 0, 2)] for shape in shapes])
weights = []
for center, offset in zip(centers, bias):
    weights.extend([int(offset) & 0xffffffff, *packed(center)])

frames = []
for label in (0, 1, 2, 1, 0, 2):
    frame = hand(shapes[label], 1)
    expected = int(np.argmax(2 * (centers @ frame) + bias))
    assert expected == label
    frames.append((packed(frame), label))

if sys.argv[1:] == ["--board"]:
    with board() as send:
        for word in weights:
            send(word)
        for words, label in frames:
            for word in words:
                result = send(word)
            if result != label:
                raise AssertionError(f"Expected {LABELS[label]}, board returned {result}")
            print(f"Synthetic {LABELS[label]} passed", flush=True)
else:
    stream = weights.copy()
    for words, label in frames:
        stream.extend([*words, label])
    subprocess.run([sys.argv[1], "--vectors"], input=" ".join(map(str, stream)),
                   text=True, check=True)
print("Six synthetic masks matched the Python reference")
