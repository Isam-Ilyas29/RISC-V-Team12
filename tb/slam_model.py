#!/usr/bin/env python3
"""Bit-exact golden model of the SLAM hardware (Stage 3), and test tools.

  tables          Write lidar/src/sincos_q14.hex (the rotator's sin table).
  gen OUTDIR      Simulate a robot moving through a furnished room with a drifting
                  gyro; write the LiDAR points (with per-point yaw) for the
                  testbench, plus the poses and final map the hardware must produce.
  check OUTDIR    Compare simulation output with those files.

Every step copies the RTL's integer arithmetic exactly:
  scan_builder.sv  bearing conversion, per-point yaw (deskew), double buffering
  slam_loop.s      (the RISC-V CPU's program) prediction from the gyro, the
                   heading search, the accept / reject decision, pose update
  slam_accel.sv    per-heading scan scoring (search order and tie-break
                   included) and the ray-traced map update
All parameters are read from lidar/src/slam_pkg.sv.
"""

import math
import random
import sys
from pathlib import Path

import sv_params

P = sv_params.read("slam_pkg")
RTL = Path(__file__).resolve().parent.parent / "src"
M16, M32 = 0xFFFF, 0xFFFFFFFF
DEG_TO_BAM16 = 119305  # 65536 / 36000 in Q16: LD19 0.01-degree units -> binary angle


def s16(v):
    v &= M16
    return v - 0x10000 if v & 0x8000 else v


def s32(v):
    v &= M32
    return v - 0x100000000 if v & 0x80000000 else v


# ----------------------------------------------------------------------------
# Rotator: 1024-entry sine table, Q14
# ----------------------------------------------------------------------------
SIN = [int(round(16384 * math.sin(2 * math.pi * k / 1024))) for k in range(1024)]


def write_tables():
    (RTL / "sincos_q14.hex").write_text("".join(f"{v & M16:04x}\n" for v in SIN))
    print(f"Wrote {RTL / 'sincos_q14.hex'}")


def rotate(dist, phi):
    """(px, py) in mm for a point at distance dist and binary angle phi (rotator.sv, used by slam_accel.sv)."""
    i = (phi & M16) >> 6
    return (dist * SIN[(i + 256) & 1023]) >> 14, (dist * SIN[i]) >> 14


def cell(v_mm):
    return (v_mm >> P["CELL_SHIFT"]) + P["ORIGIN"]


# ----------------------------------------------------------------------------
# scan_builder.sv
# ----------------------------------------------------------------------------
def build_scans(points):
    """points: (ld19_angle, dist, yaw32). Returns published scans:
    (list of (beta, dist) up to SCAN_CAP, yaw_end16)."""
    cap = 1 << P["SCAN_CAP_LOG2"]
    scans, current, prev = [], [], None
    for angle, dist, yaw in points:
        wrapped = prev is not None and angle + 18000 < prev
        prev = angle
        theta_s = (-((angle * DEG_TO_BAM16) >> 16)) & M16
        beta = (theta_s + (yaw >> 16)) & M16
        if wrapped:
            scans.append((current, (yaw >> 16) & M16))
            current = []
        if len(current) < cap:
            current.append((beta, dist))
    return scans


# ----------------------------------------------------------------------------
# slam_loop.s (CPU) + slam_accel.sv
# ----------------------------------------------------------------------------
class SlamModel:
    def __init__(self):
        g = P["GRID"]
        self.map = [P["CELL_UNKNOWN"]] * (g * g)
        self.x = self.y = self.theta = 0
        self.yaw_prev = 0
        self.index = 0

    def in_range(self, d):
        return P["MIN_RANGE_MM"] <= d <= P["MAX_RANGE_MM"]

    def in_grid(self, cx, cy):
        return 0 <= cx < P["GRID"] and 0 <= cy < P["GRID"]

    def process(self, scan, yaw_end):
        """One scan; returns (index, x, y, theta, score, matched)."""
        score, matched = 0, 0
        if self.index == 0:
            self.x = self.y = self.theta = 0
        else:
            theta_pred = (self.theta + yaw_end - self.yaw_prev) & M16
            best = None  # (score, j, dx, dy); first strictly-greater wins
            m = 0
            for j in range(-P["ANGLE_STEPS"], P["ANGLE_STEPS"] + 1):
                d_off = (theta_pred + j * P["ANGLE_STEP"] - yaw_end) & M16
                rot = []
                for k in range(0, len(scan), 1 << P["MATCH_SUB_LOG2"]):
                    beta, d = scan[k]
                    if self.in_range(d):
                        px, py = rotate(d, beta + d_off)
                        rot.append((s16(cell(self.x + px)), s16(cell(self.y + py))))
                m = len(rot)
                for dy in range(-P["XY_STEPS"], P["XY_STEPS"] + 1):
                    for dx in range(-P["XY_STEPS"], P["XY_STEPS"] + 1):
                        s = 0
                        for cx, cy in rot:
                            X, Y = cx + dx, cy + dy
                            if self.in_grid(X, Y):
                                s += self.map[(Y << P["GRID_BITS"]) | X]
                        if best is None or s > best[0]:
                            best = (s, j, dx, dy)
            score = best[0]
            if m > 0 and score >= m * P["MIN_AVG_SCORE"]:
                matched = 1
                self.theta = (theta_pred + best[1] * P["ANGLE_STEP"]) & M16
                self.x = s32(self.x + (best[2] << P["CELL_SHIFT"]))
                self.y = s32(self.y + (best[3] << P["CELL_SHIFT"]))
            else:
                self.theta = theta_pred
        self.yaw_prev = yaw_end
        self.update_map(scan, yaw_end)
        result = (self.index, self.x, self.y, self.theta, score, matched)
        self.index = (self.index + 1) & M16
        return result

    def update_map(self, scan, yaw_end):
        rx, ry = s16(cell(self.x)), s16(cell(self.y))
        d_off = (self.theta - yaw_end) & M16
        for beta, d in scan:
            if not self.in_range(d):
                continue
            px, py = rotate(d, beta + d_off)
            ex, ey = s16(cell(self.x + px)), s16(cell(self.y + py))
            # Bresenham from the robot to the hit; every cell before it is free
            x, y = rx, ry
            dx, sx = abs(ex - rx), (1 if ex >= rx else -1)
            dy, sy = -abs(ey - ry), (1 if ey >= ry else -1)
            err = dx + dy
            while not (x == ex and y == ey):
                if self.in_grid(x, y):
                    a = (y << P["GRID_BITS"]) | x
                    self.map[a] = max(self.map[a] - P["CELL_MISS"], 0)
                e2 = 2 * err
                if e2 >= dy:
                    err += dy
                    x += sx
                if e2 <= dx:
                    err += dx
                    y += sy
            if self.in_grid(ex, ey):
                a = (ey << P["GRID_BITS"]) | ex
                self.map[a] = min(self.map[a] + P["CELL_HIT"], 255)


# ----------------------------------------------------------------------------
# Synthetic world
# ----------------------------------------------------------------------------
ROOM = (4.0, 3.2)
BOXES = [(2.6, 0.4, 3.0, 0.8), (0.5, 2.2, 0.9, 2.7), (3.2, 2.3, 3.5, 2.9)]


def segments():
    w, h = ROOM
    segs = [((0, 0), (w, 0)), ((w, 0), (w, h)), ((w, h), (0, h)), ((0, h), (0, 0))]
    for x0, y0, x1, y1 in BOXES:
        segs += [((x0, y0), (x1, y0)), ((x1, y0), (x1, y1)), ((x1, y1), (x0, y1)), ((x0, y1), (x0, y0))]
    return segs


SEGS = segments()


def raycast(px, py, bearing):
    dx, dy = math.cos(bearing), math.sin(bearing)
    best = math.inf
    for (x0, y0), (x1, y1) in SEGS:
        ex, ey = x1 - x0, y1 - y0
        den = dx * ey - dy * ex
        if abs(den) < 1e-12:
            continue
        t = ((x0 - px) * ey - (y0 - py) * ex) / den
        u = ((x0 - px) * dy - (y0 - py) * dx) / den
        if t > 1e-9 and -1e-9 <= u <= 1 + 1e-9:
            best = min(best, t)
    return best


def cmd_gen(outdir, scans=12):
    out = Path(outdir)
    out.mkdir(parents=True, exist_ok=True)
    rng = random.Random(11)
    x, y, heading = 1.5, 1.2, 0.0
    x0, y0, h0 = x, y, heading
    step_xy = (0.040, 0.012)          # metres per scan
    turn = math.radians(2.0)          # radians per scan
    drift = math.radians(0.4)         # gyro error per scan
    points, truth = [], []
    for s in range(scans + 1):        # The extra scan's first point publishes the last one
        truth.append((x, y, heading))
        n = 450 if s < scans else 1
        for k in range(n):
            frac = k / 450
            h = heading + turn * frac
            a = (13 + 80 * k) % 36000              # LD19 angle, clockwise, 0.01 degree
            bearing = h - math.radians(a / 100)
            r = raycast(x, y, bearing)
            dist = 0 if r == math.inf else int(r * 1000) + rng.randint(-4, 4)
            gyro = h + drift * (s + frac)
            yaw32 = int(round(gyro / (2 * math.pi) * 2 ** 32)) & M32
            points.append((a, max(dist, 0), yaw32))
        x += step_xy[0] * math.cos(heading) - step_xy[1] * math.sin(heading)
        y += step_xy[0] * math.sin(heading) + step_xy[1] * math.cos(heading)
        heading += turn

    published = build_scans(points)
    model = SlamModel()
    poses = [model.process(scan, yaw_end) for scan, yaw_end in published]

    (out / "slam_points.txt").write_text("".join(f"{a} {d} {yw}\n" for a, d, yw in points))
    (out / "expected_poses.txt").write_text("".join(" ".join(str(v) for v in p) + "\n" for p in poses))
    (out / "expected_map.hex").write_text("".join(f"{v:02x}\n" for v in model.map))

    print(f"{len(points)} points, {len(published)} scans")
    print(" scan   estimate x,y (mm), heading      truth x,y (mm), heading    score  matched")
    for p, t in zip(poses, truth[1:]):
        # Truth at each scan end, in the map frame (the first scan's end pose)
        tx, ty, th = t
        rx0, ry0, rh0 = truth[1]
        c, s_ = math.cos(-rh0), math.sin(-rh0)
        mx = (tx - rx0) * c - (ty - ry0) * s_
        my = (tx - rx0) * s_ + (ty - ry0) * c
        est_deg = (p[3] * 360 / 65536 + 180) % 360 - 180
        print(f"{p[0]:5d}  {p[1]:6d} {p[2]:6d} {est_deg:7.2f}      {mx*1000:6.0f} {my*1000:6.0f} "
              f"{math.degrees(th - rh0):7.2f}   {p[4]:6d}  {p[5]}")


def cmd_check(outdir):
    out = Path(outdir)
    ok = True
    got = (out / "sim_poses.txt").read_text().splitlines()
    want = (out / "expected_poses.txt").read_text().splitlines()
    if got == want:
        print(f"PASS  poses: {len(got)} match")
    else:
        ok = False
        print(f"FAIL  poses: got {len(got)}, expected {len(want)}")
        for k, (g, w) in enumerate(zip(got, want)):
            if g != w:
                print(f"      first difference at scan {k}: got {g}, expected {w}")
                break
    got_map = (out / "sim_map.hex").read_text().split()
    want_map = (out / "expected_map.hex").read_text().split()
    diff = sum(1 for g, w in zip(got_map, want_map) if g != w)
    if got_map == want_map:
        known = sum(1 for v in want_map if v != f"{P['CELL_UNKNOWN']:02x}")
        print(f"PASS  map: all {len(got_map)} cells match ({known} mapped)")
    else:
        ok = False
        print(f"FAIL  map: {diff} of {len(want_map)} cells differ")
    link = out / "sim_link.hex"
    if link.exists():
        import pc_link
        frames, bad = pc_link.decode(bytes(int(x, 16) for x in link.read_text().split()))
        poses = [" ".join(str(v) for v in f) for t, f in frames if t == pc_link.POSE]
        rows = {}
        for t, f in frames:
            if t == pc_link.MAP_ROW:
                rows[f[0]] = f[1]                       # Keep the latest copy of each row
        g = P["GRID"]
        streamed = [f"{c:02x}" for r in range(g) for c in rows.get(r, b"\x00" * g)]
        if bad == 0 and poses == want and streamed == want_map:
            print(f"PASS  PC link: {len(poses)} pose frames, {len(rows)} map rows, final map matches")
        else:
            ok = False
            print(f"FAIL  PC link: {bad} bad frames, poses {'ok' if poses == want else 'differ'}, "
                  f"{len(rows)} rows, {sum(a != b for a, b in zip(streamed, want_map))} map cells differ")
    print("ALL PASS" if ok else "FAILURES")
    return ok


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["tables"]:
        write_tables()
    elif len(a) >= 2 and a[0] == "gen":
        cmd_gen(a[1])
    elif len(a) >= 2 and a[0] == "check":
        sys.exit(0 if cmd_check(a[1]) else 1)
    else:
        print(__doc__)
        sys.exit(1)
