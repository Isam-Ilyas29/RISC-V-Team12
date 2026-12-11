#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
riscv64-unknown-elf-as -march=rv32i -mabi=ilp32 gesture.s -o "$tmp/gesture.o"
riscv64-unknown-elf-ld -melf32lriscv -Ttext 0xbfc00000 -e _start "$tmp/gesture.o" -o "$tmp/gesture.elf"
riscv64-unknown-elf-objcopy -O binary -j .text "$tmp/gesture.elf" "$tmp/gesture.bin"
test "$(wc -c < "$tmp/gesture.bin")" -le 4096
od -An -v -t x1 "$tmp/gesture.bin" | tr -s ' ' '\n' | sed '/^$/d' > gesture.hex
