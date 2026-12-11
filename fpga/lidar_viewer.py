#!/usr/bin/env python3
"""Live view of everything the FPGA sends over its PC link (lidar/src/pc_link.sv).

    python3 lidar_viewer.py /dev/ttyUSB0                  # adapter on Pmod JB pin 2
    python3 lidar_viewer.py /dev/ttyUSB0 921600           # baud rate (default 921600)
    python3 lidar_viewer.py /dev/ttyUSB0 921600 run.bin   # also save the raw stream
    python3 lidar_viewer.py --replay run.bin              # play a saved stream back

Needs: pip install pyserial matplotlib numpy

Left:  the latest LiDAR revolution around the sensor (front = up).
Right: the SLAM occupancy map built on the FPGA (dark = occupied, light = free),
       the robot's path, and its current pose. The map frame is the robot's pose
       at the first scan, with its front along +x.
"""

import math
import sys
import time

import matplotlib.pyplot as plt
import numpy as np

import pc_link
import sv_params

P = sv_params.read("slam_pkg")


def byte_source(args):
    if args[0] == "--replay":
        data = open(args[1], "rb").read()
        for i in range(0, len(data), 2048):
            yield data[i:i + 2048]
            time.sleep(2048 / 92160)            # Roughly real time at 921600 baud
        return
    import serial
    baud = int(args[1]) if len(args) > 1 else 921600
    port = serial.Serial(args[0], baud, timeout=0.05)
    save = open(args[2], "wb") if len(args) > 2 else None
    while True:
        chunk = port.read(4096)
        if save and chunk:
            save.write(chunk)
        yield chunk


def main():
    args = sys.argv[1:]
    if not args or (args[0] == "--replay" and len(args) < 2):
        print(__doc__)
        sys.exit(1)

    g, cell_mm = P["GRID"], 1 << P["CELL_SHIFT"]
    half = g * cell_mm / 2000                    # Map half-width in metres
    grid = np.full((g, g), P["CELL_UNKNOWN"], dtype=np.uint8)

    plt.ion()
    fig, (ax_scan, ax_map) = plt.subplots(1, 2, figsize=(13, 6.5))
    scatter = ax_scan.scatter([], [], s=4, c=[], cmap="viridis", vmin=0, vmax=255)
    ax_scan.plot(0, 0, "r^", markersize=10)
    for ax in (ax_scan, ax_map):
        ax.set_aspect("equal")
        ax.set_xlabel("x (m)")
        ax.set_ylabel("y (m)")
    ax_scan.set_xlim(-6, 6)
    ax_scan.set_ylim(-6, 6)
    ax_scan.grid(True)
    image = ax_map.imshow(grid, cmap="gray_r", vmin=0, vmax=255, origin="lower",
                          extent=(-half, half, -half, half), interpolation="nearest")
    path_line, = ax_map.plot([], [], "c-", linewidth=1)
    robot, = ax_map.plot([], [], "r-", linewidth=2)

    decoder = pc_link.Decoder()
    xs, ys, cs, path = [], [], [], []
    prev = None
    pose = None
    yaw_deg = None
    last_draw = 0.0

    for chunk in byte_source(args):
        for ftype, f in decoder.feed(chunk):
            if ftype == pc_link.POINT:
                angle, dist, intensity = f[0] / 100.0, f[1], f[2]
                if prev is not None and angle + 180 < prev:          # New revolution
                    scatter.set_offsets(list(zip(xs, ys)) or [(0, 0)])
                    scatter.set_array(np.array(cs or [0]))
                    ax_scan.set_title(f"Last revolution: {len(xs)} points")
                    xs, ys, cs = [], [], []
                prev = angle
                if dist > 0:
                    a = math.radians(angle)                          # Clockwise from the front
                    xs.append(dist / 1000 * math.sin(a))
                    ys.append(dist / 1000 * math.cos(a))
                    cs.append(intensity)
            elif ftype == pc_link.POSE:
                pose = f
                path.append((f[1] / 1000, f[2] / 1000))
            elif ftype == pc_link.MAP_ROW:
                grid[f[0], :] = np.frombuffer(f[1], dtype=np.uint8)
            elif ftype == pc_link.IMU:
                yaw_deg = f[7] * 360 / 2 ** 32

        now = time.monotonic()
        if now - last_draw > 0.2:
            last_draw = now
            image.set_data(grid)
            if path:
                path_line.set_data(*zip(*path))
            title = "SLAM map"
            if pose:
                idx, x, y, theta, score, matched = pose
                th = theta * 2 * math.pi / 65536
                x, y = x / 1000, y / 1000
                robot.set_data([x, x + 0.3 * math.cos(th)], [y, y + 0.3 * math.sin(th)])
                title = (f"Scan {idx}: x {x:+.2f} m  y {y:+.2f} m  heading {math.degrees(th):.1f} deg  "
                         f"({'matched' if matched else 'gyro only'})")
            if yaw_deg is not None:
                title += f"\nIMU yaw {yaw_deg:.1f} deg"
            if decoder.bad:
                title += f"   [{decoder.bad} bad frames]"
            ax_map.set_title(title, fontsize=9)
            fig.canvas.draw_idle()
            plt.pause(0.001)
            if not plt.fignum_exists(fig.number):
                break


if __name__ == "__main__":
    main()
