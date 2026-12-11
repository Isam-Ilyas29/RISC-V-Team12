#!/bin/bash
# Stage 1 end-to-end test: generate LD19 data, simulate slam_top in Vivado's
# xsim, and compare everything against the Python golden model.
#   bash lidar/tb/run_sim.sh
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
out="$root/lidar/test_out"
mkdir -p "$out"

# Vivado's simulator needs this on Linux Mint (see the F1 notes)
export LIBRARY_PATH=/usr/lib/x86_64-linux-gnu
source /tools/Xilinx/2026.1/Vivado/settings64.sh >/dev/null

python3 "$root/lidar/tools/ld19_model.py" gen "$out"

bash "$root/lidar/sw/build.sh"
src="$root/lidar/src"
cp "$src/sincos_q14.hex" "$src/slam_cpu.hex" "$src/font8x16.hex" "$out/"
cd "$out"
xvlog -sv \
    "$src/ld19_pkg.sv" \
    "$src/uart_rx.sv" "$src/sync_fifo.sv" \
    "$src/ld19_framer.sv" "$src/scan_nearest.sv" \
    "$src/bin2bcd.sv" "$src/lidar_pipeline.sv" \
    "$src/imu_config_pkg.sv" "$src/i2c_master.sv" \
    "$src/imu_sequencer.sv" "$src/gyro_yaw.sv" "$src/timebase.sv" \
    "$src/slam_pkg.sv" "$src/rotator.sv" "$src/scan_builder.sv" \
    "$src/alu.sv" "$src/branch_unit.sv" "$src/control_unit.sv" \
    "$src/data_mem.sv" "$src/instr_mem.sv" "$src/mux.sv" "$src/pc.sv" \
    "$src/reg_file.sv" "$src/sign_extend.sv" "$src/top.sv" \
    "$src/slam_accel.sv" "$src/slam_system.sv" \
    "$src/lcd_hd44780.sv" "$src/tmds_encoder.sv" "$src/hdmi_video.sv" "$src/slam_top.sv" \
    "$root/lidar/tb/tb_slam_top.sv" > xvlog.log || { grep -E "ERROR" xvlog.log; exit 1; }
xelab tb_slam_top -s tb_slam_top > xelab.log || { grep -E "ERROR" xelab.log; exit 1; }
xsim tb_slam_top -R -testplusarg "DIR=$out" > xsim.log
grep -vE "^(INFO|\*\*|  \*\*|run -all|exit|source|#|Time resolution)|xsim v|Build|Copyright|session" xsim.log || true

python3 "$root/lidar/tools/ld19_model.py" check "$out"
