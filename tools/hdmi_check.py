#!/usr/bin/env python3
"""Checks the HDMI simulation (lidar/tb/tb_hdmi.sv).

Decodes every TMDS symbol as a monitor would, and checks that:
  - each symbol decodes to the pixel or sync the video generator meant to send
  - the DC balance stays bounded on every channel
  - the timing is 640 x 480 in 800 x 525 clocks, both syncs active low
  - the picture shows tb_hdmi's test map, robot and text
then saves the decoded frame as hdmi_frame.png.

    python3 lidar/tools/hdmi_check.py <dir with hdmi_trace.txt>
"""
import sys
from pathlib import Path

CTRL = {0b1101010100: (0, 0), 0b0010101011: (1, 0),
        0b0101010100: (0, 1), 0b1010101011: (1, 1)}   # symbol -> (c0, c1)

H_TOTAL, V_TOTAL, H_ACTIVE, V_ACTIVE = 800, 525, 640, 480

fails = []


def check(cond, msg):
    if not cond:
        fails.append(msg)
        if len(fails) <= 20:
            print("FAIL ", msg)


def decode(sym):
    """('ctrl', (c0, c1)) or ('data', byte), as in DVI 1.0 section 3.3.3."""
    if sym in CTRL:
        return "ctrl", CTRL[sym]
    d = sym & 0xFF
    if sym & 0x200:
        d ^= 0xFF
    out = d & 1
    for i in range(1, 8):
        b = (d >> i) & 1
        prev = (d >> (i - 1)) & 1
        bit = (b ^ prev) if sym & 0x100 else 1 - (b ^ prev)
        out |= bit << i
    return "data", out


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
    rows = []
    for line in open(out / "hdmi_trace.txt"):
        de, hs, vs, rgb, b, g, r = line.split()
        rows.append((int(de), int(hs), int(vs), int(rgb, 16), int(b, 16), int(g, 16), int(r, 16)))
    print(f"{len(rows)} clocks recorded")

    # ---- Symbols carry what the generator meant (encoder output lags by one clock)
    disparity = [0, 0, 0]
    worst = 0
    bad = 0
    for t in range(1, len(rows)):
        de, hs, vs, rgb = rows[t - 1][:4]
        syms = rows[t][4:]
        for ch, sym in enumerate(syms):
            kind, val = decode(sym)
            if de:
                want = (rgb >> (8 * ch)) & 0xFF
                ok = kind == "data" and val == want
                ones = bin(sym).count("1")
                disparity[ch] += ones - (10 - ones)
                worst = max(worst, abs(disparity[ch]))
            else:
                want = (hs, vs) if ch == 0 else (0, 0)
                ok = kind == "ctrl" and val == want
                disparity[ch] = 0
            if not ok:
                bad += 1
                if bad <= 5:
                    check(False, f"clock {t} channel {ch}: symbol {sym:010b} decodes to {kind} {val}, wanted {want}")
    check(bad == 0, f"{bad} symbols decoded wrongly")
    check(worst <= 20, f"DC balance drifted to {worst}")
    print(f"PASS  TMDS symbols decode to the intended pixels and syncs ({len(rows) - 1} clocks x 3 channels)"
          if bad == 0 else "")
    print(f"PASS  DC balance within +-{worst} bits" if worst <= 20 else "")

    # ---- Timing, from the decoded syncs (channel 0)
    syncs = []
    for t in range(1, len(rows)):
        kind, val = decode(rows[t][4])
        syncs.append((kind == "data",) + ((1, 1) if kind == "data" else val))
    vs_falls = [t for t in range(1, len(syncs)) if syncs[t - 1][2] == 1 and syncs[t][2] == 0]
    hs_falls = [t for t in range(1, len(syncs)) if syncs[t - 1][1] == 1 and syncs[t][1] == 0]
    check(len(vs_falls) >= 2, f"expected 2 vsync pulses, saw {len(vs_falls)}")
    if len(vs_falls) >= 2:
        check(vs_falls[1] - vs_falls[0] == H_TOTAL * V_TOTAL,
              f"frame is {vs_falls[1] - vs_falls[0]} clocks, expected {H_TOTAL * V_TOTAL}")
    periods = {hs_falls[i + 1] - hs_falls[i] for i in range(len(hs_falls) - 1)}
    check(periods == {H_TOTAL}, f"line periods {sorted(periods)}, expected {H_TOTAL}")
    hs_width = {next(i for i in range(t, len(syncs)) if syncs[i][1] == 1) - t for t in hs_falls[:-1]}
    check(hs_width == {96}, f"hsync width {hs_width}, expected 96")

    # One frame: the first active pixel after the first vsync
    start = next(t for t in range(vs_falls[0], len(syncs)) if syncs[t][0])
    frame = []
    t = start
    for _ in range(V_ACTIVE):
        line = []
        while not syncs[t][0]:
            t += 1
        while syncs[t][0]:
            px = [decode(rows[t + 1][4 + ch])[1] for ch in range(3)]   # b, g, r
            line.append((px[2], px[1], px[0]))
            t += 1
        frame.append(line)
    widths = {len(l) for l in frame}
    check(widths == {H_ACTIVE}, f"active line widths {widths}, expected {H_ACTIVE}")
    if not fails:
        print("PASS  timing: 640 x 480 active, 800 x 525 total, hsync 96 clocks, syncs active low")

    # ---- Picture: map cell (cx, cy) is pixels x = 2cx..2cx+1, y = 2(247 - cy)..+1
    def cell_px(cx, cy):
        return frame[2 * (247 - cy)][2 * cx]

    grey_unknown = 255 - ((128 >> 4) * 17)
    picture = [
        ((5, 20), (grey_unknown,) * 3, "unknown cell is grey"),
        ((100, 140), (0, 0, 0), "wall cell is black"),
        ((150, 120), (255, 255, 255), "free cell is white"),
        ((179, 160), (0, 0, 0), "right wall is black"),
    ]
    for (cx, cy), want, what in picture:
        got = cell_px(cx, cy)
        check(got == want, f"{what}: cell ({cx},{cy}) is {got}, expected {want}")
    rx, ry = 2 * 138 + 1, 2 * (247 - 148) + 1
    check(frame[ry][rx] == (0xFF, 0x20, 0x20), f"robot centre ({rx},{ry}) is {frame[ry][rx]}, expected red")
    check(frame[ry - 7][rx + 7] == (0xFF, 0xE0, 0x00),
          f"heading dot at 45 deg ({rx + 7},{ry - 7}) is {frame[ry - 7][rx + 7]}, expected yellow")
    check(frame[ry][rx + 7] != (0xFF, 0xE0, 0x00), "heading dot drawn at 0 deg instead of 45")
    panel = [p for y in range(32, 48) for p in frame[y][512:640]]
    check((0xFF, 0xFF, 0xFF) in panel, "no white text in the panel's LiDAR line")
    head = [p for y in range(16, 32) for p in frame[y][512:640]]
    check((0x40, 0xD0, 0xFF) in head, "no heading text in the panel's first heading")
    check(all(frame[y][512] == (0x60, 0x60, 0x60) for y in range(480)), "separator line missing at x = 512")
    if not any(f.startswith(("unknown", "wall", "free", "right", "robot", "heading", "no ", "separator"))
               for f in fails):
        print("PASS  picture: map colours, robot, heading dot, text and separator where expected")

    try:
        from PIL import Image
        im = Image.new("RGB", (H_ACTIVE, V_ACTIVE))
        im.putdata([p for line in frame for p in line])
        im.save(out / "hdmi_frame.png")
        print(f"saved {out / 'hdmi_frame.png'}")
    except ImportError:
        print("(Pillow not installed: no PNG)")

    print("ALL PASS" if not fails else f"{len(fails)} FAILURES")
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
