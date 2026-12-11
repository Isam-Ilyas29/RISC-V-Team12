#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
bash build_program.sh
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
cp test_cpu.cpp "$build/"
verilator --cc --exe --build --top-module top -Wno-fatal \
    --Mdir "$build/obj" -I../../rtl -GGESTURE_IO=1 -GRAM_BITS=9 '-GRAM_INIT=""' '-GINSTR_INIT_FILE="gesture.hex"' \
    ../../rtl/top.sv "$build/test_cpu.cpp"
"$build/obj/Vtop"
python3 test_filter.py "$build/obj/Vtop"
if [[ ${1:-} == --python ]]; then python3 test_model.py "$build/obj/Vtop"; fi
