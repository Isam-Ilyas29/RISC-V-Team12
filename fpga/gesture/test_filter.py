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

# Check every filter reply, including the zero replies before the first complete window.
commands = []
for kernel in filters:
    for row in kernel:
        word = int.from_bytes(bytes(weight & 255 for weight in row), "little")
        commands.append((word, 0))

    image = [[rng.randrange(256) for _ in range(8)] for _ in range(8)]
    # A full-strength first window exercises the extreme kernel weights above.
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

def pack_bytes(values):
    return [int.from_bytes(bytes(values[i:i + 4]), "little") for i in range(0, len(values), 4)]


# A step at either border gives a single column of 127s in the 6x6 edge map.
# Use those two templates and a blank one to check the full classifier.
edge_command = 0x45444745
commands = [(edge_command, edge_command)]
for edge_column in (None, 0, 5):
    template = [127 if i % 6 == edge_column else 0 for i in range(36)]
    bias = -sum(value * value for value in template)
    commands.append((bias & 0xffffffff, 0))
    commands.extend((word, 0) for word in pack_bytes(template))

for step, label in ((1, 1), (7, 2), (8, 0), (1, 1)):
    frame = [127 if i % 8 >= step else 0 for i in range(64)]
    words = pack_bytes(frame)
    commands.extend((word, 0) for word in words[:-1])
    commands.append((words[-1], label))

stream = "".join(f"{word} {reply}\n" for word, reply in commands)
subprocess.run([sys.argv[1], "--mailbox"], input=stream, text=True, check=True)
print("CPU classified the left edge, right edge and blank frame correctly")
