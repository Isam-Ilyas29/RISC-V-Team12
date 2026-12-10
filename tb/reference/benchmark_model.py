#!/usr/bin/env python3
"""Reference model of tb/asm/benchmark.S: prints the EXPECTED value for one pass."""

N = 128
SEED = 0x2545F491
M = 0xFFFFFFFF


def s32(x):
    x &= M
    return x - (1 << 32) if x & 0x80000000 else x


def sext(x, bits):
    x &= (1 << bits) - 1
    return x - (1 << bits) if x >> (bits - 1) else x


def one_pass():
    # 1. fill
    x = SEED
    words, halves, bytes_ = [], [], []
    for _ in range(N):
        x ^= (x << 13) & M
        x ^= x >> 17
        x ^= (x << 5) & M
        words.append(x)
        h = (s32(x) >> 8) & M          # srai by 8
        halves.append(h & 0xFFFF)
        bytes_.append(h & 0xFF)

    # 2./3. sort, signed
    words.sort(key=s32)

    # 4. checksum
    s4 = s7 = 0
    for h, b in zip(halves, bytes_):
        hs, bs = sext(h, 16), sext(b, 8)
        n = b & 31
        s4 = ((s4 << n) | (s4 >> ((32 - n) & 31))) & M
        s4 ^= hs & M
        s4 = (s4 + h) & M
        s4 = (s4 - ((hs >> (b & 15)) & M)) & M
        s7 += (bs < 0) + (b < 100) + (hs < bs) + (b < h) + (h & b)
    s7 &= M

    # 5. products of neighbouring low halves
    s6 = 0
    for i in range(N - 1):
        a, c = words[i] & 0xFFFF, words[i + 1] & 0xFFFF
        s6 = (s6 + a * c) & M
        if a < c:
            s6 = (s6 + 1) & M

    # 6. dispatch
    s5 = 0x1234
    for t2 in range(64, 0, -1):
        case = t2 & 3
        if case == 0:
            s5 |= 0x135
        elif case == 1:
            s5 ^= 0x2A5
        elif case == 2:
            s5 = (s32(s5) >> 1) & M
        else:
            s5 = (s5 + t2) & M

    return ((s4 ^ s5) + s6 - s7) & M


if __name__ == "__main__":
    print(f"EXPECTED = 0x{one_pass():08x}")
