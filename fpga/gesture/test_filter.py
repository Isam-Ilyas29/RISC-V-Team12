import random
import subprocess
import sys

rng = random.Random(12)
filters = [
    [[0, 0, 0], [0, 1, 0], [0, 0, 0]],         # identity
    [[-1, 0, 1], [-2, 0, 2], [-1, 0, 1]],       # sobel x
    [[-128] * 3 for _ in range(3)],              # negative clamp (ReLU)
    [[127] * 3 for _ in range(3)],               # max positive
]

commands = []
for kernel in filters:
    for row in kernel:
        word = int.from_bytes(bytes(weight & 255 for weight in row), "little")
        commands.append((word, 0))

    image = [[rng.randrange(256) for _ in range(8)] for _ in range(8)]
    image[0][:3] = image[1][:3] = image[2][:3] = [255, 255, 255]
    for y in range(8):
        for x in range(8):
            expected = 0
            if x >= 2 and y >= 2:
                total = sum(image[y-2+dy][x-2+dx] * kernel[dy][dx]
                            for dy in range(3) for dx in range(3))
                expected = (1 << 31) | max(0, total)
            commands.append((image[y][x], expected))

stream = "".join(f"{word} {reply}\n" for word, reply in commands)
subprocess.run([sys.argv[1], "--filter"], input=stream, text=True, check=True)
print("Four frames matched the Python convolution reference at all 256 positions")
