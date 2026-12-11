"""Decoder for the frames lidar/src/pc_link.sv sends to the PC.

    0xA5 type payload... check      (check = XOR of the payload bytes)
"""

import struct

SYNC = 0xA5
POINT, POSE, MAP_ROW, IMU = 0x5A, 0x5B, 0x5C, 0x5D
PAYLOAD = {POINT: 5, POSE: 17, MAP_ROW: 257, IMU: 20}


def unpack(ftype, p):
    if ftype == POINT:
        return struct.unpack("<HHB", p)                        # angle, dist, intensity
    if ftype == POSE:
        return struct.unpack("<HiiHIB", p)                     # index, x, y, theta, score, matched
    if ftype == MAP_ROW:
        return p[0], p[1:]                                     # row, 256 cells
    return struct.unpack("<IhhhhhhI", p)                       # time_us, ax..gz, yaw


class Decoder:
    """Feed bytes in any chunks; yields (type, fields). Counts bad frames."""

    def __init__(self):
        self.buf = bytearray()
        self.bad = 0

    def feed(self, data):
        self.buf += data
        out = []
        i, b = 0, self.buf
        while i + 2 <= len(b):
            if b[i] != SYNC or b[i + 1] not in PAYLOAD:
                i += 1
                continue
            n = PAYLOAD[b[i + 1]]
            if i + 3 + n > len(b):
                break                                          # Wait for the rest
            p = bytes(b[i + 2:i + 2 + n])
            chk = 0
            for x in p:
                chk ^= x
            if chk == b[i + 2 + n]:
                out.append((b[i + 1], unpack(b[i + 1], p)))
                i += 3 + n
            else:
                self.bad += 1
                i += 1
        del self.buf[:i]
        return out


def decode(data):
    d = Decoder()
    frames = d.feed(data)
    return frames, d.bad
