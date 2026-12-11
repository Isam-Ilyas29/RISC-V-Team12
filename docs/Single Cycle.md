# Single-Cycle CPU

## Table of Contents
- [1. Overview](#1-overview)
- [2. Implementation](#2-implementation)
- [3. Schematic](#3-schematic)
- [4. Testing & Verification](#4-testing--verification)
- [5. References](#5-references)

---

## 1. Overview

Our single-cycle CPU runs all 37 RV32I base instructions [1], each in one clock cycle. Every instruction is fetched, decoded, executed, and its result written back before the next rising edge. It follows the single-cycle processor in Harris and Harris [2], extended to the full base instruction set, and is the starting point for our pipelined and superscalar CPUs.

| Port | Use |
|---|---|
| `clk`, `rst` | Clock and reset. Reset sets the PC to `0xBFC00000` |
| `trigger` | Button input, read by loading from `0x00020000` |
| `a0` | Register `x10`, shown on the LEDs or VBuddy |

| Address | Use |
|---|---|
| `0xBFC00000` | Instruction memory (512 bytes in simulation, 4 KiB on the board) |
| `0x00000000` | Data memory, 128 KiB (the PDF program's data loads at `0x10000`) |
| `0x00020000` | Trigger button, read only |

All code links point to commit [`3436ff9`](https://github.com/Isam-Ilyas29/RISC-V-Team12/tree/3436ff96e1ef056bb936f271ae6b52b3b0723a88), the final single-cycle version.

---

## 2. Implementation

### 2.1 Modules

| Module | File | Job |
|---|---|---|
| Program counter | `pc.sv` | Picks the next PC: PC + 4, PC + immediate, or the ALU result with bit 0 cleared |
| Instruction memory | `instr_mem.sv` | Byte-addressed ROM, returns the 32-bit instruction at the PC |
| Control unit | `control_unit.sv` | Turns the opcode, `funct3` and bit 30 into the control signals |
| Register file | `reg_file.sv` | 32 registers, two combinational reads, writes on the rising edge, `x0` always 0 |
| Sign extend | `sign_extend.sv` | Builds the I, B, S, J and U immediates |
| Branch unit | `branch_unit.sv` | Compares `rs1` and `rs2` for the six branch types |
| ALU | `alu.sv` | 10 operations, picked by `alu_ctrl` |
| Data memory | `data_mem.sv` | Loads and stores of bytes, half words and words |
| Top | `top.sv` | Connects everything and picks the value to write back |

### 2.2 Control signals

The control unit is one `always_comb` block. It sets every output to a safe default (no writes, PC + 4), then changes only what each opcode needs ([control_unit.sv](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/rtl/control_unit.sv#L64-L214)).

| Instruction | `reg_write` | `alu_src` | `mem_write` | `imm_src` | `result_src` | `pc_ctrl` |
|---|---|---|---|---|---|---|
| R-type ALU | 1 | 0 (register) | 0 | - | `000` ALU | `00` PC + 4 |
| I-type ALU | 1 | 1 (immediate) | 0 | `000` I | `000` ALU | `00` |
| Load | 1 | 1 | 0 | `000` I | `001` memory | `00` |
| Store | 0 | 1 | 1 | `010` S | - | `00` |
| Branch | 0 | 0 | 0 | `001` B | - | `01` PC + immediate, if taken |
| `jal` | 1 | - | 0 | `011` J | `010` PC + 4 | `01` |
| `jalr` | 1 | 1 | 0 | `000` I | `010` PC + 4 | `10` ALU result |
| `lui` | 1 | - | 0 | `100` U | `011` immediate | `00` |
| `auipc` | 1 | - | 0 | `100` U | `100` PC + immediate | `00` |

For loads, stores and branches, `funct3` passes straight through as `data_ctrl` or `branch_ctrl`. Bit 30 of the instruction picks SUB over ADD (register instructions only) and SRA over SRL. The two unused branch encodings (`funct3` = `010` and `011`) never change the PC.

### 2.3 Immediates

Each instruction format scatters its immediate across different bits. `sign_extend.sv` puts them back together and copies the sign bit (bit 31) into the upper bits ([sign_extend.sv](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/rtl/sign_extend.sv#L6-L16)):

```verilog
case (imm_src)
    // In order: I B S J U
    3'b000:  imm_op = {{20{imm[31]}}, imm[31:20]};
    3'b001:  imm_op = {{19{imm[31]}}, imm[31], imm[7], imm[30:25], imm[11:8], 1'b0};
    3'b010:  imm_op = {{20{imm[31]}}, imm[31:25], imm[11:7]};
    3'b011:  imm_op = {{11{imm[31]}}, imm[31], imm[19:12], imm[20], imm[30:21], 1'b0};
    3'b100:  imm_op = {imm[31:12], 12'b0};
    default: imm_op = '0;
endcase
```

Branch and jump offsets always end in a 0, because instructions sit on even addresses.

### 2.4 Loads and stores

RISC-V is byte addressable, so the data memory stores bytes and `data_ctrl` (the load or store's `funct3`) says how many to use:

| `data_ctrl` | Load | Store |
|---|---|---|
| `000` | `lb`: 1 byte, sign-extended | `sb`: 1 byte |
| `001` | `lh`: 2 bytes, sign-extended | `sh`: 2 bytes |
| `010` | `lw`: 4 bytes | `sw`: 4 bytes |
| `100` | `lbu`: 1 byte, zero-extended | - |
| `101` | `lhu`: 2 bytes, zero-extended | - |

Stores happen on the rising edge. In simulation, loads are combinational, so a load's data is ready in the same cycle.

### 2.5 Changes for the FPGA

We built the CPU in Vivado for the PYNQ-Z1 (XC7Z020) twice: once to measure its timing for the pipelining analysis, and once to run the benchmark on the board.

The first implementation failed timing badly and used half the chip's LUTs:

The memories read a word as four separately addressed bytes (`ram[a]`, `ram[a+1]`, `ram[a+2]`, `ram[a+3]`). FPGA RAMs have one or two ports, so Vivado couldn't use them and built the memory from flip-flops and huge mux trees instead. We rewrote the data memory as four byte lanes that share one word address and use byte enables for stores, and read the instruction memory one word at a time. The control unit also never set `branch_ctrl` outside branch instructions, so Vivado made it a 3-bit latch. A default value fixed that.

| | Before | After |
|---|---|---|
| LUTs | 25,877 | 1,718 |
| LUT as memory | 0 | 64 |
| Registers | 5,123 | 1,024 |
| Latches | 3 | 0 |
| WNS at 125 MHz | −12.606 ns | −7.823 ns |
| Maximum clock | 48.5 MHz | 63.2 MHz |

This build had a 512-byte data memory in LUT RAM, which is enough to measure timing. Its slowest path is in section 4.3.

**Board build.** The benchmark and PDF programs need the full 128 KiB, which only fits in block RAM. Block RAM reads on a clock edge, so a single-cycle CPU can't read it combinationally. The team's `data_mem.sv` splits the memory into four byte-wide banks and clocks them on the **falling edge** ([data_mem.sv](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/6f889c20f9c8116e6c88d585f233c36e73f491cd/rtl/data_mem.sv#L85-L99)). The address is ready by the middle of the cycle and the data is back before the next rising edge, so a load still takes one cycle. Each bank has its own row address, so misaligned loads and stores also take one cycle. This build also raised the instruction memory to 4 KiB with an `INIT_FILE` parameter.

---

## 3. Schematic

![Single-cycle block diagram](RV32I%20CPU%20Single%20Cycle%20Block%20Diagram/TOP/main.png)

*Figure 2. Block diagram of the single-cycle CPU.*

The critical path below is the slowest one in the timing analysis build (section 4.3). It runs through every block, from the PC to a register file write.

```mermaid
flowchart LR
    PC[PC] --> IMEM[Instruction memory]
    IMEM --> RF[Register file]
    IMEM --> CU[Control unit]
    IMEM --> SE[Sign extend]
    RF --> MUX[ALU input mux]
    SE --> MUX
    MUX --> ALU[ALU]
    RF --> BU[Branch unit]
    ALU --> DMEM[Data memory]
    DMEM --> RES[Result mux]
    ALU --> RES
    RES --> RF
    BU -. branch taken .-> CU
    CU -. PC select .-> PC

    classDef crit fill:#FAECE7,stroke:#D85A30,stroke-width:2px,color:#4A1B0C
    class PC,IMEM,RF,MUX,ALU,DMEM,RES crit
    linkStyle 0,1,4,6,8,9,11 stroke:#D85A30,stroke-width:3px
```

---

## 4. Testing & Verification

### 4.1 Module testbenches

Each module has a GoogleTest testbench, run through Verilator with `bash tb/doit.sh`. All 13 testbenches pass on the single-cycle CPU, and the nine module testbenches alone run 49 test cases. The control unit testbench checks every instruction type, including both outcomes of a branch with the same instruction ([control_unit_tb.cpp](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/control_unit_tb.cpp)).

### 4.2 Programs

| Test | Result |
|---|---|
| The five supplied programs | Pass |
| Self-checking programs covering all 37 instructions | Pass |
| F1 lights | Lights turn on in order, then off after a random delay, in simulation and on the board |
| PDF program | Correct result, `0x3C03`, in simulation and on the board |
| Benchmark | Ends with `a0 = 0xFFFF` after 99,978,338 instructions, in 4.00 s at 25.0 MHz on the board |

---

## 5. References

1. A. Waterman and K. Asanović (eds.), *The RISC-V Instruction Set Manual, Volume I: Unprivileged ISA*, RISC-V International. [Link](https://github.com/riscv/riscv-isa-manual)
2. S. L. Harris and D. Harris, *Digital Design and Computer Architecture: RISC-V Edition*, Morgan Kaufmann, 2021. Section 7.3 (single-cycle processor).
