#!/bin/bash
# Assembles the CPU's SLAM program into lidar/src/slam_cpu.hex (the instruction
#   bash lidar/sw/build.sh
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
rtl="$here/../src"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

riscv64-unknown-elf-as -R -march=rv32i -mabi=ilp32 -o "$work/p.o" "$here/slam_loop.s"
riscv64-unknown-elf-ld -melf32lriscv -e 0xBFC00000 -Ttext 0xBFC00000 -o "$work/p.elf" "$work/p.o"
riscv64-unknown-elf-objcopy -O binary -j .text "$work/p.elf" "$work/p.bin"
riscv64-unknown-elf-objdump -d -M no-aliases "$work/p.elf" > "$here/slam_loop.dis"
od -v -An -t x1 "$work/p.bin" | awk '{$1=$1};1' > "$rtl/slam_cpu.hex"

bytes=$(stat -c %s "$work/p.bin")
if [ "$bytes" -gt 512 ]; then
    echo "slam_loop.s is $bytes bytes: more than the CPU's 512-byte instruction memory" >&2
    exit 1
fi
echo "slam_cpu.hex: $((bytes / 4)) instructions ($bytes of 512 bytes)"
