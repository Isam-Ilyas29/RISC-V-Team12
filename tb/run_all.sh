#!/bin/bash
# Runs every LiDAR / SLAM test and summarises.
#   bash lidar/tb/run_all.sh
here="$(cd "$(dirname "$0")" && pwd)"
status=0
out="$here/../test_out"; mkdir -p "$out"
# lidar/src holds copies of the CPU and LCD driver: they must match the originals
echo "=== copies in lidar/src"
src="$here/../src"; repo="$here/../.."
for f in alu branch_unit control_unit data_mem instr_mem mux pc reg_file sign_extend; do
    cmp -s "$src/$f.sv" "$repo/rtl/$f.sv" || { echo "FAIL  lidar/src/$f.sv differs from rtl/$f.sv"; status=1; }
done
cmp -s "$src/lcd_hd44780.sv" "$repo/fpga/lcd_hd44780.sv" || { echo "FAIL  lidar/src/lcd_hd44780.sv differs from fpga/"; status=1; }
[ $status -eq 0 ] && echo "PASS  CPU files (except top.sv) and LCD driver match rtl/ and fpga/"
for t in run_sim.sh run_imu_sim.sh run_slam_sim.sh run_hdmi_sim.sh; do
    echo "=== $t"
    if bash "$here/$t" > "$out/lidar_${t%.sh}.log" 2>&1 && grep -q "ALL PASS" "$out/lidar_${t%.sh}.log"; then
        grep -E "^(PASS|FAIL)" "$out/lidar_${t%.sh}.log"
    else
        status=1
        grep -E "^(PASS|FAIL)|ERROR" "$out/lidar_${t%.sh}.log"
        echo "    (full log: $out/lidar_${t%.sh}.log)"
    fi
done
[ $status -eq 0 ] && echo "=== ALL TESTS PASS" || echo "=== SOME TESTS FAILED"
exit $status
