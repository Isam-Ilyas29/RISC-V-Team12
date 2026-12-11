#!/usr/bin/env python3
"""Golden model and test tools for the LD19 LiDAR pipeline.

  gen   OUTDIR        Make a synthetic LD19 byte stream (a rectangular room,
                      with faults injected) plus the points, revolutions and
                      LCD text the hardware should produce.
  check OUTDIR        Compare simulation output in OUTDIR against those files.
  parse FILE          Parse a raw capture from a real LD19 (binary bytes) and
                      report packets, CRC errors and the first few points.
                      Use this to confirm the CRC on your own sensor.
  capture PORT FILE [SECONDS]
                      Record raw LD19 bytes from a USB-serial adapter
                      (needs pyserial: pip install pyserial).

The angle interpolation and revolution logic copy the RTL exactly, so the
comparison is bit-for-bit.
"""

import math
import random
import sys

import pc_link
from pathlib import Path

HEADER, VER_LEN = 0x54, 0x2C
PACKET_BYTES, POINTS, FULL_CIRCLE = 47, 12, 36000
MIN_DIST_MM, MIN_INTENSITY = 20, 0  # Must match scan_nearest's parameters


def crc8_update(crc, byte):
    crc ^= byte
    for _ in range(8):
        crc = ((crc << 1) ^ 0x4D) & 0xFF if crc & 0x80 else (crc << 1) & 0xFF
    return crc


def crc8(data):
    crc = 0
    for b in data:
        crc = crc8_update(crc, b)
    return crc


def build_packet(speed, start, points, end, timestamp):
    """points: 12 (distance_mm, intensity) pairs."""
    body = bytearray([HEADER, VER_LEN])
    body += speed.to_bytes(2, "little") + start.to_bytes(2, "little")
    for dist, intensity in points:
        body += dist.to_bytes(2, "little") + bytes([intensity])
    body += end.to_bytes(2, "little") + timestamp.to_bytes(2, "little")
    body.append(crc8(body))
    assert len(body) == PACKET_BYTES
    return bytes(body)


def unpack(packet):
    """The 12 points the framer emits for a good packet: (angle, dist, intensity)."""
    start = packet[4] | packet[5] << 8
    end = packet[42] | packet[43] << 8
    diff = end - start if end >= start else end + FULL_CIRCLE - start
    step = diff * 5958  # 5958 / 65536 ~= 1/11, as in ld19_framer.sv
    out = []
    for i in range(POINTS):
        angle = start + ((step * i) >> 16)
        if angle >= FULL_CIRCLE:
            angle -= FULL_CIRCLE
        base = 6 + 3 * i
        out.append((angle, packet[base] | packet[base + 1] << 8, packet[base + 2]))
    return out


def revolutions(points):
    """scan_nearest.sv in Python: (valid, dist, angle, count) per finished revolution."""
    scans = []
    prev = None
    run_valid, run_dist, run_angle, run_points = False, 0xFFFF, 0, 0
    for angle, dist, intensity in points:
        usable = dist >= MIN_DIST_MM and intensity >= MIN_INTENSITY
        if prev is not None and angle + 18000 < prev:
            scans.append((int(run_valid), run_dist, run_angle, run_points))
            run_points, run_valid = 1, usable
            run_dist, run_angle = (dist if usable else 0xFFFF), angle
        else:
            run_points += 1
            if usable and (not run_valid or dist < run_dist):
                run_valid, run_dist, run_angle = True, dist, angle
        prev = angle
    return scans


def lcd_lines(scan):
    """The two LCD lines slam_top.sv shows for a finished revolution."""
    valid, dist, angle, _ = scan
    if not valid:
        return "Near:   --- mm  ", "Nothing in range"
    deg = f"{angle // 100:3d}.{(angle // 10) % 10}"
    return f"Near: {dist:5d} mm  ", f"At: {deg} deg   "


def room_distance(angle_deg, sx=1.2, sy=1.0, width=4.0, height=3.0):
    """Distance in mm from (sx, sy) to the walls of a width x height room."""
    a = math.radians(angle_deg)
    dx, dy = math.cos(a), math.sin(a)
    hits = []
    if dx > 1e-9: hits.append((width - sx) / dx)
    if dx < -1e-9: hits.append(-sx / dx)
    if dy > 1e-9: hits.append((height - sy) / dy)
    if dy < -1e-9: hits.append(-sy / dy)
    return int(min(hits) * 1000)


def synthetic_packets(count, seed=1):
    rng = random.Random(seed)
    packets = []
    start, timestamp = rng.randrange(FULL_CIRCLE), 0
    for _ in range(count):
        pts = []
        for i in range(POINTS):
            angle = (start + 80 * i) % FULL_CIRCLE  # 0.8 degree spacing, ~4500 points/s at 10 Hz
            if rng.random() < 0.03:
                pts.append((0, 0))  # No return
            else:
                pts.append((room_distance(angle / 100.0) + rng.randint(-5, 5), rng.randint(150, 250)))
        end = (start + 80 * (POINTS - 1)) % FULL_CIRCLE
        packets.append(build_packet(3600, start, pts, end, timestamp))
        start = (start + 80 * POINTS) % FULL_CIRCLE
        timestamp = (timestamp + 3) % 30000
    return packets


def cmd_gen(outdir):
    out = Path(outdir)
    out.mkdir(parents=True, exist_ok=True)
    rng = random.Random(7)
    packets = synthetic_packets(100)

    # A good packet whose payload contains 0x54 0x2C (distance 0x2C54 = 11348 mm)
    p = bytearray(packets[10])
    p[9], p[10] = 0x54, 0x2C
    p[46] = crc8(p[:46])
    packets[10] = bytes(p)

    stream = bytearray()
    good = []
    # Garbage before the first header, including false headers
    stream += bytes([0x12, 0x54, 0x00, 0x54, 0x2C, 0x99, 0x54, 0x54, 0x2C]) + bytes(rng.randrange(256) for _ in range(20))
    for i, pkt in enumerate(packets):
        if i == 25:    # Corrupted byte: CRC fails, packet dropped
            bad = bytearray(pkt)
            bad[20] ^= 0x01
            stream += bad
        elif i == 50:  # Truncated: the next packet's header follows mid-packet
            stream += pkt[:20]
        else:
            stream += pkt
            good.append(pkt)

    points = [pt for pkt in good for pt in unpack(pkt)]
    scans = revolutions(points)

    (out / "stim.hex").write_text("".join(f"{b:02x}\n" for b in stream))
    (out / "expected_points.txt").write_text("".join(f"{a} {d} {i}\n" for a, d, i in points))
    (out / "expected_scans.txt").write_text("".join(f"{v} {d} {a} {n}\n" for v, d, a, n in scans))
    line1, line2 = lcd_lines(scans[-1])
    (out / "expected_lcd.txt").write_text(f"{line1}\n{line2}\n")
    print(f"{len(stream)} bytes, {len(good)} good packets, {len(points)} points, {len(scans)} revolutions")


def read_rows(path):
    return [tuple(int(x) for x in line.split()) for line in Path(path).read_text().splitlines() if line.strip()]


def tx_points(raw):
    """The point frames sent to the PC (other frame types are skipped)."""
    frames, bad = pc_link.decode(raw)
    return [f for t, f in frames if t == pc_link.POINT], bad


def cmd_check(outdir):
    out = Path(outdir)
    failures = 0

    def compare(name, got, want):
        nonlocal failures
        if got == want:
            print(f"PASS  {name}: {len(got)} match")
            return
        failures += 1
        print(f"FAIL  {name}: got {len(got)}, expected {len(want)}")
        for k, (g, w) in enumerate(zip(got, want)):
            if g != w:
                print(f"      first difference at {k}: got {g}, expected {w}")
                break

    compare("framer points", read_rows(out / "sim_points.txt"), read_rows(out / "expected_points.txt"))
    compare("revolutions", read_rows(out / "sim_scans.txt"), read_rows(out / "expected_scans.txt"))
    raw = bytes(int(x, 16) for x in (out / "sim_tx.hex").read_text().split())
    pts, bad = tx_points(raw)
    compare("points sent to PC", pts, read_rows(out / "expected_points.txt"))
    if bad:
        failures += 1
        print(f"FAIL  {bad} bad frames on the PC link")
    compare("LCD text", (out / "sim_lcd.txt").read_text().splitlines(),
            (out / "expected_lcd.txt").read_text().splitlines())
    print("ALL PASS" if failures == 0 else f"{failures} FAILURE(S)")
    return failures == 0


def cmd_parse(path):
    data = Path(path).read_bytes()
    good = bad = 0
    i = 0
    first = None
    while i + PACKET_BYTES <= len(data):
        if data[i] == HEADER and data[i + 1] == VER_LEN:
            pkt = data[i:i + PACKET_BYTES]
            if crc8(pkt[:46]) == pkt[46]:
                good += 1
                first = first or pkt
                i += PACKET_BYTES
                continue
            bad += 1
        i += 1
    print(f"{len(data)} bytes: {good} good packets, {bad} CRC failures")
    if first:
        speed = first[2] | first[3] << 8
        print(f"rotation speed {speed} deg/s ({speed / 360:.1f} Hz)")
        for a, d, inten in unpack(first)[:6]:
            print(f"  angle {a / 100:7.2f} deg  distance {d:5d} mm  intensity {inten}")
    if good == 0:
        print("No good packets: check baud rate (230400) and wiring, or the CRC may be wrong.")


def cmd_capture(port, path, seconds=5.0):
    import time
    import serial  # pip install pyserial
    with serial.Serial(port, 230400, timeout=0.1) as s, open(path, "wb") as f:
        end = time.time() + seconds
        while time.time() < end:
            f.write(s.read(4096))
    print(f"Saved to {path}; check it with: {sys.argv[0]} parse {path}")


if __name__ == "__main__":
    args = sys.argv[1:]
    if len(args) >= 2 and args[0] == "gen":
        cmd_gen(args[1])
    elif len(args) >= 2 and args[0] == "check":
        sys.exit(0 if cmd_check(args[1]) else 1)
    elif len(args) >= 2 and args[0] == "parse":
        cmd_parse(args[1])
    elif len(args) >= 3 and args[0] == "capture":
        cmd_capture(args[1], args[2], float(args[3]) if len(args) > 3 else 5.0)
    else:
        print(__doc__)
        sys.exit(1)
