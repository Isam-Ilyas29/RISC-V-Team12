#!/bin/bash
# Stage 2 IMU test: I2C sequencer and yaw integrator against an I2C IMU model.
#   bash lidar/tb/run_imu_sim.sh
set -eu
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="$root/lidar/test_out/imu"
mkdir -p "$out"
export LIBRARY_PATH=/usr/lib/x86_64-linux-gnu
source /tools/Xilinx/2026.1/Vivado/settings64.sh >/dev/null

cd "$root/lidar/tools" && python3 imu_model.py gen "$out"
cd "$out"
rtl="$root/lidar/src"
xvlog -sv "$rtl/imu_config_pkg.sv" "$rtl/i2c_master.sv" "$rtl/imu_sequencer.sv" "$rtl/gyro_yaw.sv" \
    "$root/lidar/tb/tb_imu.sv" > xvlog.log || { grep ERROR xvlog.log; exit 1; }
xelab tb_imu -s tb_imu > xelab.log || { grep ERROR xelab.log; exit 1; }
xsim tb_imu -R -testplusarg "DIR=$out" > xsim.log
grep -E "identity|samples,|PASS|ERROR|Fatal" xsim.log || true
cd "$root/lidar/tools" && python3 imu_model.py check "$out"
