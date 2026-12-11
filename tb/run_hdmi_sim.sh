#!/bin/bash
# HDMI picture test: hdmi_video (timing, map copy, text, TMDS encoders) in xsim,
# decoded and checked by lidar/tools/hdmi_check.py, which also saves the frame
# as lidar/test_out/hdmi/hdmi_frame.png. The serialisers (Xilinx primitives)
# are only on the board.
#   bash lidar/tb/run_hdmi_sim.sh
set -eu
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="$root/lidar/test_out/hdmi"
mkdir -p "$out"
export LIBRARY_PATH=/usr/lib/x86_64-linux-gnu
source /tools/Xilinx/2026.1/Vivado/settings64.sh >/dev/null

rtl="$root/lidar/src"
cp "$rtl/font8x16.hex" "$out/"
cd "$out"
rm -f hdmi_trace.txt
xvlog -sv "$rtl/slam_pkg.sv" "$rtl/tmds_encoder.sv" "$rtl/hdmi_video.sv" \
    "$root/lidar/tb/tb_hdmi.sv" > xvlog.log || { grep ERROR xvlog.log; exit 1; }
xelab tb_hdmi -s tb_hdmi > xelab.log || { grep ERROR xelab.log; exit 1; }
xsim tb_hdmi -R -testplusarg "DIR=$out" > xsim.log
grep -E "recorded|ERROR|Fatal" xsim.log || true
python3 "$root/lidar/tools/hdmi_check.py" "$out"
