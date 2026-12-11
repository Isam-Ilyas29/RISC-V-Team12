#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
bash build_program.sh
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
cp test_cpu.cpp "$build/"
verilator --cc --exe --build --top-module superscalar -Wno-fatal \
    --Mdir "$build/obj" -I../../rtl -GGESTURE_IO=1 -GRAM_BITS=9 '-GRAM_INIT=""' '-GINSTR_INIT_FILE="gesture.hex"' \
    ../../rtl/superscalar.sv "$build/test_cpu.cpp"
"$build/obj/Vsuperscalar"
python3 test_filter.py "$build/obj/Vsuperscalar"
if [[ ${1:-} == --python ]]; then python3 test_model.py "$build/obj/Vsuperscalar"; fi
