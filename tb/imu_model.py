#!/usr/bin/env python3
"""Golden model and test tools for the IMU path (Stage 2).

  gen   OUTDIR          Make a scripted gyro/accel sample sequence for the I2C
                        slave model, and the yaw values the hardware should produce.
  check OUTDIR          Compare simulation output with those files.
  yawk  LSB_PER_DPS HZ  Print YAW_K_Q16 for imu_config_pkg.sv.

All IMU details come from lidar/src/imu_config_pkg.sv.
"""

import math
import random
import sys
from pathlib import Path

import sv_params

CFG = sv_params.read("imu_config_pkg")
MASK32 = 0xFFFFFFFF


def yaw_k(lsb_per_dps, hz):
    return round(2 ** 48 / (360 * lsb_per_dps * hz))


def s16(v):
    return v - 0x10000 if v & 0x8000 else v


def register_bytes(ax, ay, az, gx, gy, gz):
    """The DATA_BYTES the IMU returns for one sample, per the configured layout."""
    data = [0] * CFG["DATA_BYTES"]
    for value, key in ((ax, "AX"), (ay, "AY"), (az, "AZ"), (gx, "GX"), (gy, "GY"), (gz, "GZ")):
        off = CFG[f"{key}_OFFSET"]
        hi, lo = (value >> 8) & 0xFF, value & 0xFF
        data[off], data[off + 1] = (hi, lo) if CFG["BIG_ENDIAN"] else (lo, hi)
    return data


class YawModel:
    """gyro_yaw.sv in Python."""

    def __init__(self, cal_log2):
        self.cal_log2 = cal_log2
        self.sum = self.count = self.bias = self.yaw = 0
        self.cal_done = False

    def sample(self, gz):
        gz = -gz if CFG["GYRO_SIGN"] < 0 else gz
        if not self.cal_done:
            if self.count == (1 << self.cal_log2) - 1:
                self.bias = (self.sum + gz) >> self.cal_log2
                self.cal_done = True
            self.sum += gz
            self.count += 1
            return None
        rate = gz - self.bias
        self.yaw = (self.yaw + ((rate * CFG["YAW_K_Q16"]) >> 16)) & MASK32
        return self.yaw


def cmd_gen(outdir, cal_log2=4, count=120):
    out = Path(outdir)
    out.mkdir(parents=True, exist_ok=True)
    rng = random.Random(3)
    bias = 37  # A typical small gyro offset, in raw counts
    samples = []
    for k in range(count):
        if k < (1 << cal_log2) + 4:
            rate = 0.0                          # Still during calibration
        elif k < 60:
            rate = 45.0                         # Turning at 45 deg/s
        elif k < 90:
            rate = -90.0                        # Turning back at 90 deg/s
        else:
            rate = 0.0
        gz = int(round(rate * 131)) + bias + rng.randint(-3, 3)
        samples.append(((rng.randint(-200, 200)) & 0xFFFF, (rng.randint(-200, 200)) & 0xFFFF,
                        16384 & 0xFFFF, rng.randint(-50, 50) & 0xFFFF, rng.randint(-50, 50) & 0xFFFF, gz & 0xFFFF))

    model = YawModel(cal_log2)
    yaws = [y for s in samples if (y := model.sample(s16(s[5]))) is not None]

    with open(out / "imu_regs.hex", "w") as f:  # One sample per line: DATA_BYTES bytes
        for s in samples:
            f.write(" ".join(f"{b:02x}" for b in register_bytes(*s)) + "\n")
    (out / "imu_samples.txt").write_text("".join(" ".join(str(s16(v)) for v in s) + "\n" for s in samples))
    (out / "expected_yaw.txt").write_text("".join(f"{y}\n" for y in yaws))
    (out / "expected_bias.txt").write_text(f"{model.bias}\n")
    turn = yaws[-1] * 360 / 2 ** 32
    print(f"{count} samples, bias {model.bias}, final yaw {turn - 360 if turn > 180 else turn:.2f} deg")


def cmd_check(outdir):
    out = Path(outdir)
    ok = True

    def compare(name, got, want):
        nonlocal ok
        if got == want:
            print(f"PASS  {name}: {len(got)} match")
        else:
            ok = False
            print(f"FAIL  {name}: got {len(got)}, expected {len(want)}")
            for k, (g, w) in enumerate(zip(got, want)):
                if g != w:
                    print(f"      first difference at {k}: got {g}, expected {w}")
                    break

    want_samples = [tuple(int(x) for x in l.split()) for l in (out / "imu_samples.txt").read_text().splitlines()]
    got_samples = [tuple(int(x) for x in l.split()) for l in (out / "sim_imu_samples.txt").read_text().splitlines()]
    compare("IMU samples read over I2C", got_samples, want_samples[:len(got_samples)] if got_samples else want_samples)
    if len(got_samples) < len(want_samples):
        print(f"      ({len(got_samples)} of {len(want_samples)} samples were read)")
    compare("gyro bias", (out / "sim_bias.txt").read_text().split(), (out / "expected_bias.txt").read_text().split())
    got_yaw = (out / "sim_yaw.txt").read_text().split()
    want_yaw = (out / "expected_yaw.txt").read_text().split()
    compare("yaw", got_yaw, want_yaw[:len(got_yaw)])
    print("ALL PASS" if ok else "FAILURES")
    return ok


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) >= 2 and a[0] == "gen":
        cmd_gen(a[1])
    elif len(a) >= 2 and a[0] == "check":
        sys.exit(0 if cmd_check(a[1]) else 1)
    elif len(a) == 3 and a[0] == "yawk":
        print(f"localparam int YAW_K_Q16 = {yaw_k(float(a[1]), float(a[2]))};")
    else:
        print(__doc__)
        sys.exit(1)
