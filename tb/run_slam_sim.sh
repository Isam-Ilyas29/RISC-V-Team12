#!/bin/bash
# Stage 3 SLAM test: scan builder + the CPU-driven SLAM system against the
# bit-exact Python model.
#   bash lidar/tb/run_slam_sim.sh
set -eu
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="$root/lidar/test_out/slam"
mkdir -p "$out"
export LIBRARY_PATH=/usr/lib/x86_64-linux-gnu
source /tools/Xilinx/2026.1/Vivado/settings64.sh >/dev/null

cd "$root/lidar/tools" && python3 slam_model.py tables >/dev/null && python3 slam_model.py gen "$out"
bash "$root/lidar/sw/build.sh"
rtl="$root/lidar/src"
cpu="$rtl"
cp "$rtl/sincos_q14.hex" "$rtl/slam_cpu.hex" "$out/"
cd "$out"
xvlog -sv "$rtl/slam_pkg.sv" "$rtl/rotator.sv" "$rtl/scan_builder.sv" \
    "$cpu/alu.sv" "$cpu/branch_unit.sv" "$cpu/control_unit.sv" "$cpu/data_mem.sv" \
    "$cpu/instr_mem.sv" "$cpu/mux.sv" "$cpu/pc.sv" "$cpu/reg_file.sv" "$cpu/sign_extend.sv" \
    "$cpu/top.sv" "$rtl/slam_accel.sv" "$rtl/slam_system.sv" \
    "$rtl/sync_fifo.sv" "$rtl/uart_tx.sv" "$rtl/uart_rx.sv" "$rtl/pc_link.sv" \
    "$root/lidar/tb/tb_slam_core.sv" > xvlog.log || { grep ERROR xvlog.log; exit 1; }
xelab tb_slam_core -s tb_slam_core > xelab.log || { grep ERROR xelab.log; exit 1; }
xsim tb_slam_core -R -testplusarg "DIR=$out" > xsim.log
grep -E "scan |overruns|ERROR|Fatal" xsim.log || true
cd "$root/lidar/tools" && python3 slam_model.py check "$out"
