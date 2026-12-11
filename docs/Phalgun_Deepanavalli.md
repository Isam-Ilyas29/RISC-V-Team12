# Personal statement — Phalgun Deevanapalli

## Table of Contents

- [1. Overview](#1-overview)
- [2. Single-Cycle Processor](#2-single-cycle-processor)
  - [2.1 Conditional Branches](#21-conditional-branches)
  - [2.2 Control Path and PC Selection](#22-control-path-and-pc-selection)
  - [2.3 Register and Immediate Shifts](#23-register-and-immediate-shifts)
  - [2.4 JAL, JALR and Writeback](#24-jal-jalr-and-writeback)
- [3. Module Testbenches and GTKWave](#3-module-testbenches-and-gtkwave)
  - [3.1 Verilator and GoogleTest](#31-verilator-and-googletest)
  - [3.2 Tracing an Assertion in GTKWave](#32-tracing-an-assertion-in-gtkwave)
  - [3.3 Byte and Halfword Transfers](#33-byte-and-halfword-transfers)
  - [3.4 Module Coverage](#34-module-coverage)
- [4. F1 Starting Lights and Vbuddy](#4-f1-starting-lights-and-vbuddy)
  - [4.1 Trigger and Light Sequence](#41-trigger-and-light-sequence)
  - [4.2 Pseudo-Random Final Delay](#42-pseudo-random-final-delay)
  - [4.3 Reset, Retriggering and Reaction Time](#43-reset-retriggering-and-reaction-time)
- [5. Compulsory Program Verification](#5-compulsory-program-verification)
  - [5.1 The Five Supplied Assembly Programs](#51-the-five-supplied-assembly-programs)
  - [5.2 Gaussian Reference Display](#52-gaussian-reference-display)
  - [5.3 Results and Reproduction](#53-results-and-reproduction)
- [6. Cache Implementation](#6-cache-implementation)
  - [6.1 Address Breakdown and Cache Hits](#61-address-breakdown-and-cache-hits)
  - [6.2 Tree Pseudo-LRU](#62-tree-pseudo-lru)
  - [6.3 Write-Through Stores and Partial Writes](#63-write-through-stores-and-partial-writes)
- [7. In-Order Superscalar Processor](#7-in-order-superscalar-processor)
  - [7.1 Fetch and Dual-Issue Logic](#71-fetch-and-dual-issue-logic)
  - [7.2 Register Dependencies](#72-register-dependencies)
  - [7.3 Execution, Writeback and Redirection](#73-execution-writeback-and-redirection)
- [8. Gesture Recognition on the DE10-Lite](#8-gesture-recognition-on-the-de10-lite)
  - [8.1 System Schematic](#81-system-schematic)
  - [8.2 Webcam Input and Hand Coverage](#82-webcam-input-and-hand-coverage)
  - [8.3 USB-Blaster, JTAG and the Mailbox](#83-usb-blaster-jtag-and-the-mailbox)
  - [8.4 Conv3x3 and the Edge Map](#84-conv3x3-and-the-edge-map)
  - [8.5 Centroids and the Classification Score](#85-centroids-and-the-classification-score)
  - [8.6 Dot4 and the Firmware Scoring Loop](#86-dot4-and-the-firmware-scoring-loop)
  - [8.7 Python Golden Model and Hardware Verification](#87-python-golden-model-and-hardware-verification)
  - [8.8 Live Gesture Classification on the DE10-Lite](#88-live-gesture-classification-on-the-de10-lite)
- [9. Mistakes Made](#9-mistakes-made)
  - [9.1 Leaving a0 Tied to 5](#91-leaving-a0-tied-to-5)
  - [9.2 Selecting the Wrong Shift Operation](#92-selecting-the-wrong-shift-operation)
  - [9.3 Why the ALU Test Missed a Decoder Fault](#93-why-the-alu-test-missed-a-decoder-fault)
  - [9.4 Running the Testbenches in WSL](#94-running-the-testbenches-in-wsl)
  - [9.5 Integrating the Second Execution Lane](#95-integrating-the-second-execution-lane)
  - [9.6 Checking Predictions Against the Recorded Gesture](#96-checking-predictions-against-the-recorded-gesture)
- [10. Reflections](#10-reflections)
- [11. AI Usage Declaration](#11-ai-usage-declaration)
- [12. References](#12-references)

---

## 1. Overview

Building a fully pipelined RISC-V processor has allowed me to further pursue my interests in both RTL & chip design as well as computer vision and graphical processing through extensive research. My statement presents the work I have completed as well as the strategies required to find resolutions to issues presented by verilog throughout this project. My work mostly consisted of PLRU cache implementation, superscalar execution, building efficient testbenches for the CPU & checking using software such as GKTWave, building a hardware accelerator on the DE10-Lite FPGA which interacted with the CPU, culminating in a hand-gesture classifier - using a small python model I built - which I used to provide a tangible outcome for my work throughout this project. 

---

## 2. Single-Cycle Processor

My work on the single-cycle RISC-V CPU initially consisted of implementing the branch, shift and jump instructions, which I subsequently made use of in testing the processor. The F1 timings refer to this particular implementation, whilst the gesture classifier runs on the in-order superscalar CPU discussed in Sections 7 & 8.

### 2.1 Conditional Branches

Of the 6 conditional branches, namely BEQ, BNE, BLT, BGE, BLTU & BGEU, each required a single comparison between the values stored in the 2 source registers, the result of which was then used by the control unit to determine whether to branch.

```systemverilog
BEQ: branch_taken = rs1_data == rs2_data;
BNE: branch_taken = rs1_data != rs2_data;
BLT: branch_taken = $signed(rs1_data) < $signed(rs2_data);
BGE: branch_taken = $signed(rs1_data) >= $signed(rs2_data);
BLTU: branch_taken = rs1_data < rs2_data;
BGEU: branch_taken = rs1_data >= rs2_data;
default: branch_taken = 1'b0;
```

To clarify the difference between the signed and unsigned comparisons, consider 2 registers containing `0xFFFFFFFF` and `0x00000001` respectively. Using BLT, the contents of the 1st register are interpreted as −1, hence we branch, whilst using BLTU the same 32 bits represent 4,294,967,295 and we proceed to PC + 4 ([branch_unit.sv L18–25](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/rtl/branch_unit.sv#L18-L25)).

In order to check which of the 2 instructions the CPU subsequently fetched, I included an addition to `a0` between the branch instruction and its destination, so that even if both paths eventually arrived at the same point in the program, the value stored in `a0` would differ ([Branch implementation and tests](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/25121d86d74395972d2d2ec6d1d939092240dbd2), [Assembly cases](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/25121d86d74395972d2d2ec6d1d939092240dbd2/tb/asm/branches.S#L1-L43)).

### 2.2 Control Path and PC Selection

It should be noted that `branch_taken` refers to the outcome of the comparison, whilst `pc_ctrl` determines which address is loaded into the PC on the rising edge. This is particularly relevant to the 2 reserved values of `funct3`, i.e. `010` & `011`, as the decoder defaults to the BEQ comparison and would consequently allow a branch for 2 equal operands had these cases not been excluded ([control_unit.sv L165–187](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/rtl/control_unit.sv#L165-L187), [top.sv L79–91](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/rtl/top.sv#L79-L91)).

| `pc_ctrl` | Address selected | When I expect it |
|---|---|---|
| `00` | PC + 4 | An ordinary instruction or an untaken branch. |
| `01` | PC + immediate | A taken conditional branch or JAL. |
| `10` | ALU result with bit 0 cleared | JALR, which uses a register as its base address. |

The offset is relative to the address of the branch instruction itself and is made up of bits from several parts of the instruction. For example, bit 7 of the instruction forms bit 11 of the offset, with a 0 appended as the least significant bit ([sign_extend.sv L7–14](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/rtl/sign_extend.sv#L7-L14), [pc.sv L13–31](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/rtl/pc.sv#L13-L31)).

Both outcomes can be seen in the last 2 iterations of the counter program below. Throughout the writeup I have referred to the times displayed by GTKWave to locate the respective instructions, counting the rising edges of `clk` to establish the number of CPU cycles. The simulation timescale gives no indication of the maximum operating frequency of the FPGA.

![GTKWave showing the same BNE taken at 1548 ps and falling through at 1554 ps](personal_statement_assets/gtkwave/branch.png)

*Figure 1. The last 2 iterations of the counter loop in `1_addi_bne.s`. The cursor is on the comparison which terminates the loop.* [Waveform](personal_statement_assets/gtkwave/branch.fst) · [GTKWave layout](personal_statement_assets/gtkwave/branch.gtkw)

At 1548 ps the instruction being executed is `FE659CE3` (BNE) at `BFC00014`, where `rd1` and `rd2` contain FE and FF respectively. As the 2 values differ, `pc_ctrl = 01` and we branch backwards by 8 bytes to `BFC0000C`. On returning to the same instruction at 1554 ps, both registers now contain FF, hence `pc_ctrl = 00` and the subsequent instruction is fetched from `BFC00018`.

As might be expected, the counter reaches 255. However, as the contents of `a1` are copied into `a0` prior to incrementing `a1`, the last value copied across before leaving the loop is 254 ([1_addi_bne.s L10–17](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/asm/1_addi_bne.s#L10-L17)).

### 2.3 Register and Immediate Shifts

For the 3 shift operations, SLL, SRL & SRA, as well as their immediate equivalents SLLI, SRLI & SRAI, only the lower 5 bits of the second operand are required to represent a shift of 0 to 31 places inclusive. This led me to test register values of 32 and 33 in addition to 0, 1 and 31, as the former 2 should have exactly the same effect as shifting by 0 and 1 respectively.

```systemverilog
logic [4:0] shamt;  // Shift amount
assign shamt = alu2[4:0];
```

```systemverilog
SLL:     alu_out = alu1 << shamt;
SRL:     alu_out = alu1 >> shamt;
SRA:     alu_out = $signed(alu1) >>> shamt;
```

Shifting `0x80000000` right by one place gives `0x40000000` with SRL but `0xC0000000` with SRA. As the ALU inputs are unsigned, the `$signed` cast is what allows `>>>` to copy the sign bit into the vacant position ([Shift and jump implementation](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/20e86bfb3da86e66b13b750aa2bf650f41a3c4e3), [alu.sv L25–43](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/rtl/alu.sv#L25-L43), [cpu_regression_tb.cpp L159–215](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/cpu_regression_tb.cpp#L159-L215)).

### 2.4 JAL, JALR and Writeback

One particular case I found useful when testing JALR was `jalr t0, 0(t0)`, where `t0` is used as both the source and destination register. Assigning `t0` a value of 33 initially gives a jump address of 32 on clearing the least significant bit, whilst the subsequent value of `t0` should be the return address (PC + 4), which I copied into `a0` at the destination ([Jump program](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/20e86bfb3da86e66b13b750aa2bf650f41a3c4e3/tb/asm/jumps.S#L4-L21), [Expected register values](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/cpu_regression_tb.cpp#L218-L241)).

Although JAL calculates the destination relative to the PC and JALR uses the result of the ALU, both require `result_src = 3'b010` to write PC + 4 to the respective destination register. I made use of this when calling and returning from the delay subroutine in the F1 program ([control_unit.sv L188–200](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/rtl/control_unit.sv#L188-L200), [top.sv L118–129](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/rtl/top.sv#L118-L129), [cpu_regression_tb.cpp L218–241](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/cpu_regression_tb.cpp#L218-L241)).

![GTKWave showing three JAL calls to the same subroutine and three different return addresses](personal_statement_assets/gtkwave/jump.png)

*Figure 2. The 3 calls to `add_one` in `4_jal_ret.s`. Values are in hexadecimal.* [Waveform](personal_statement_assets/gtkwave/jump.fst) · [GTKWave layout](personal_statement_assets/gtkwave/jump.gtkw)

What I found particularly interesting here was that although `ret` is executed at exactly the same address (`BFC00018`) on 3 occasions, the contents of `rd1` are `BFC00008`, `BFC0000C` and `BFC00010` respectively. With `pc_ctrl = 10` on each occasion, we therefore return to 3 different points in the program, incrementing the initial value of 50 once per call and obtaining `0x35` (53) in `a0` ([4_jal_ret.s L4–16](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/asm/4_jal_ret.s#L4-L16)).

---

## 3. Module Testbenches and GTKWave

### 3.1 Verilator and GoogleTest

Testing consisted of verifying the individual CPU modules using Verilator in conjunction with GoogleTest, and subsequently running assembly programs on the CPU as a whole. Isam Ilyas wrote the control unit testbench, to which I made amendments to account for the revised `pc_ctrl` signal. I also incorporated the results of the individual checks into GTKWave so that I could refer back to the inputs responsible for a particular result ([Module testbenches](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/818513d04e2575e0385dba35290f41ca1d58a73d), [Isam’s control-unit work](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/09ff7c7f10241d3c42045da16c127da0cc50d9dd), [Combined CPU trace](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/d9ec3935d1ce6bf0f528a25a022c6ba24756c477)).

Having assembled the respective program using `setupTest()` and reset the processor using `initSimulation()`, I could follow the contents of `a0` (register x10) after each instruction using `step()`. This function also checks that the previous value of `a0` is retained prior to the rising edge, as a register updating too early could still give the correct result at the end of the cycle ([cpu_testbench.h L15–40](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/cpu_testbench.h#L15-L40), [cpu_testbench.h L71–85](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/cpu_testbench.h#L71-L85)).

Consider the addition of −1 and 1 in the ALU testbench below. Although we would expect an output of 0, the 2 operands are different, hence `eq` should also be 0. This allowed me to check whether `eq` was comparing the operands or simply detecting a zero result.

```cpp
load(0xffffffffu, 0x00000001u, ADD);
WAVE_EXPECT_EQ(top->alu_out, 0x00000000u);
WAVE_EXPECT_EQ(top->eq, 0u);
```

### 3.2 Tracing an Assertion in GTKWave

To establish which particular comparison had failed, each comparison made using `WAVE_EXPECT_EQ` or `WAVE_ASSERT_EQ` was assigned a `check_id`, with the respective simulation time, line of C++ and values being compared recorded in the `.checks.tsv` file. The same ID can be seen in GTKWave alongside `actual`, `expected` and `source_line` when `check_valid` goes high ([ALU example](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/alu_tb.cpp#L23-L45), [Waveform checks](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/base_testbench.h#L73-L120)).

Recording the time of each comparison allowed me to combine the results of the C++ testbench with the signals generated by Verilator using `merge_status.py`, so that a failed assertion could be traced back to the respective clock cycle. Once asserted, `test_failed` remains high irrespective of any subsequent successful comparisons ([base_testbench.h L75–107](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/base_testbench.h#L75-L107), [merge_status.py L16–38](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/merge_status.py#L16-L38), [doit.sh L88–95](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/doit.sh#L88-L95)).

When referring to the traces below, the first indication of a failed comparison would be `check_valid = 1` in conjunction with `check_pass = 0`. It should be noted that `test_pass` only goes high on completion of the test, hence its value during execution alone cannot be used to establish a failure.

The 5 traces include the recorded signals (`.fst`) and the corresponding GTKWave layouts (`.gtkw`). For example, I can reopen Figure 3 from the extracted folder in WSL using

```bash
cd personal_statement_assets/gtkwave
gtkwave byte-load.fst byte-load.gtkw
```

### 3.3 Byte and Halfword Transfers

The significance of using 100 and 200 in the supplied program becomes clearer when considering how each byte is extended to 32 bits. Whilst LB & LBU both return 100 for the 1st byte, the most significant bit of the 2nd byte (`0xC8`) is high, giving −56 for LB and 200 for LBU. An incorrect sign extension would therefore give 100 − 56 = 44 as opposed to the expected 300 ([Supplied byte program](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/asm/3_lbu_sb.s#L4-L13)).

In the module test I held the address and stored byte constant and changed only the load control.

```cpp
WAVE_EXPECT_EQ(read(1, 0b000), 0xffffff80u);
WAVE_EXPECT_EQ(read(1, 0b100), 0x80u);
```

Referring to the above example, the same byte (`0x80`) gives `0xFFFFFF80` (−128) and `0x00000080` (128) for LB and LBU respectively. Both cases could pass independently of the CPU as I was supplying `data_ctrl` directly, which explains why the missing connection between the control unit and data memory went undetected by the module test. Having connected the 2 and assigned a default value to avoid inferring a latch, I also checked the contents of the whole word following a byte and a halfword store, obtaining `0xFFFF80FF` and `0x800080FF` respectively from an initial value of `0xFFFFFFFF` ([Memory test](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/data_mem_tb.cpp#L85-L96), [Wiring fix](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/1fa4a04999ebc8d1e1f003e1edef9b4589d42bc0), [CPU regression](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/cpu_regression_tb.cpp#L260-L281)).

![GTKWave showing byte stores and unsigned loads from consecutive addresses followed by ADD](personal_statement_assets/gtkwave/byte-load.png)

*Figure 3. SB, LBU & ADD in `3_lbu_sb.s`. The marker is on the 2nd LBU.* [Waveform](personal_statement_assets/gtkwave/byte-load.fst) · [GTKWave layout](personal_statement_assets/gtkwave/byte-load.gtkw)

At 24 and 28 ps `mem_write` is high and the CPU stores `0x64` and `0xC8` at addresses `0x10000` and `0x10001` respectively. At 30 and 32 ps `data_ctrl = 100` (LBU). The 2 values can now be seen on `read_data`. At 34 ps the ALU output is `0x12C` (300), which appears in `a0` on the following rising edge. What I particularly like about this trace is that I can follow the same byte from `rd2` on the store, through `read_data` on the load and finally into the addition.

### 3.4 Module Coverage

A total of **49 GoogleTest cases were run across 9 modules, all of which passed**. To clarify what constitutes a case, the ADD test alone uses 5 pairs of operands, checking both `alu_out` and `eq` for each pair, i.e. 10 comparisons within a single test ([saved test results](personal_statement_assets/verification-results.txt), [alu_tb.cpp L23–45](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/alu_tb.cpp#L23-L45)).

The advantage of separating the testbenches in this manner was particularly apparent when testing the branch instructions, as an incorrect PC could have resulted from the comparison itself, the decoding of the immediate or the subsequent selection of the PC input. Each module in the table below links to its respective test cases ([testbenches](https://github.com/Isam-Ilyas29/RISC-V-Team12/tree/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests)).

| Module | Cases passed | What I checked |
|---|---:|---|
| [ALU](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/alu_tb.cpp#L24-L321) | 11/11 | ADD, SUB, AND, OR, XOR, SLT, SLTU, SLL, SRL, SRA and the unused ALU control codes. |
| [Branch unit](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/branch_unit_tb.cpp#L23-L193) | 7/7 | BEQ, BNE, BLT, BGE, BLTU, BGEU and the 2 reserved conditions. |
| [Control unit](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/control_unit_tb.cpp#L31-L335) | 9/9 | LUI, AUIPC, JAL, JALR, branches, loads, stores, immediate ALU and register ALU instructions. |
| [Data memory](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/data_mem_tb.cpp#L44-L125) | 6/6 | Preloaded data, write timing, independent addresses, byte loads, halfword loads and partial stores. |
| [Instruction memory](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/instr_mem_tb.cpp#L23-L52) | 2/2 | Fetching the counter program and checking byte order at different addresses. |
| [Multiplexer](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/mux_tb.cpp#L21-L60) | 3/3 | Switching between both inputs and changing the data with the select held low or high. |
| [Program counter](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/pc_tb.cpp#L32-L126) | 4/4 | Reset and increment, relative branches, register jumps and reset priority. |
| [Register file](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/reg_file_tb.cpp#L41-L133) | 2/2 | Both read ports, write enable, x0 and a0, followed by a separate check on the clock edge. |
| [Immediate decoder](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/sign_extend_tb.cpp#L21-L171) | 5/5 | The I, B, J, S and U formats, including the positions of split immediate fields. |

#### How I checked a branch from comparison to destination

**Branch unit.** Comparing 1 with 2 using BLT and subsequently interchanging the operands gives `branch_taken` values of 1 and 0 respectively. However, using `≤` in place of `<` would give exactly the same results, hence the inclusion of 2 equal operands, for which BLT should give 0 and BGE should give 1. Both reserved conditions were also checked with equal and unequal operands ([branch_unit_tb.cpp L75–110](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/branch_unit_tb.cpp#L75-L110), [branch_unit_tb.cpp L179–193](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/branch_unit_tb.cpp#L179-L193)).

**Control unit.** In Isam’s testbench the same instruction, `0x00208463` (`beq x1, x2, 8`), is supplied twice, changing only `branch_taken`. This allowed me to check the amended PC selection logic independently of the values in x1 & x2, with `pc_ctrl` taking the values `01` and `00` for a taken and untaken branch respectively ([control_unit_tb.cpp L81–95](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/control_unit_tb.cpp#L81-L95)).

**Immediate decoder.** Referring back to the positioning of bit 7 discussed in Section 2.2, the 2 inputs below differ only in this bit. As it corresponds to bit 11 of the branch offset, we would expect a difference of 2¹¹, i.e. 2,048 bytes, between the 2 decoded immediates.

```cpp
load(0x01578000u, 1);
WAVE_EXPECT_EQ(top->imm_op, 0x00000000u);

load(0x01578080u, 1);
WAVE_EXPECT_EQ(top->imm_op, 0x00000800u);
```

I also checked the B-type limits of −4,096 and +4,094 bytes. Both limits are even as bit 0 of the offset is always 0. For JAL the corresponding limits are −1,048,576 and +1,048,574 bytes ([sign_extend_tb.cpp L45–77](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/sign_extend_tb.cpp#L45-L77), [sign_extend_tb.cpp L81–113](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/sign_extend_tb.cpp#L81-L113)).

**Program counter.** Starting at `0xBFC00000`, offsets of +16, −8 and 0 on successive rising edges gave `0xBFC00010`, `0xBFC00008` and `0xBFC00008`. The last case distinguishes a taken branch with zero offset from an untaken branch, which would advance by 4 bytes. A separate check asserts reset with a register jump pending to establish which takes priority ([pc_tb.cpp L45–64](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/pc_tb.cpp#L45-L64), [pc_tb.cpp L115–126](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/pc_tb.cpp#L115-L126)).

#### How I checked the operands and result

**Register file.** Although only 2 cases are listed for the register file, the 1st includes x1, x2, x4, x8 and x16, each of which has a different one of the 5 address bits high. Assigning each register a distinct value allowed me to check the addressing of both read ports, as well as the highest address (x31), the output `a0` (x10) and whether an attempted write of 99 to x0 left both ports reading 0 when selecting x0 ([reg_file_tb.cpp L41–110](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/reg_file_tb.cpp#L41-L110)).

For the 2nd case, both read addresses and the write address were set to 10. Having written 7 to x10, I changed `wd3` to 99 whilst the clock was still high, expecting the initial value of 7 to be retained throughout the falling edge and `rd1`, `rd2` and `a0` to change to 99 on the subsequent rising edge ([reg_file_tb.cpp L113–133](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/reg_file_tb.cpp#L113-L133)).

**Multiplexer.** Consider 2 consecutive ADDI instructions with different immediates. Although `alu_src` remains high, the 2nd input to the ALU must change, which is why simply switching `sel` from 0 to 1 and back would be insufficient. The remaining 2 tests change the inputs to `0xAAAAAAAA` and `0x55555555` (where every bit differs), keeping `sel` low and high respectively ([mux_tb.cpp L21–60](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/mux_tb.cpp#L21-L60), [top.sv L93–103](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/rtl/top.sv#L93-L103)).

**ALU.** To check whether an unsupported control code could leave a previous result on the output, I first added `0x12345678` to itself. Changing only the control to each unused value from 10 to 15 should clear `0x2468ACF0` to 0 whilst leaving `eq` high, as the operands are still equal ([alu_tb.cpp L277–321](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/alu_tb.cpp#L277-L321)).

#### How I checked the 2 memories

**Instruction memory.** Fetching the counter program at byte addresses 24, 0, 20, 4, 16, 8 and 12 checks that the ROM follows the supplied address even when the reads are out of sequence. Address 20 gives `0xFE659CE3`, the BNE in Figure 1. To isolate byte order from instruction encoding, I then filled the ROM with consecutive byte values. Moving the address from 0 to 1 changed the word from `0x03020100` to `0x04030201` ([instr_mem_tb.cpp L22–52](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/instr_mem_tb.cpp#L22-L52)).

**Data memory.** Starting with `0x44332211`, an SB of `0xFFFFFFAA` at address 1 should leave `0x4433AA11` in memory. An SH of `0x1234BEEF` at address 2 should then give `0xBEEFAA11`. The non-zero upper bits in both operands make an accidental overwrite of the neighbouring bytes visible on the next word read ([data_mem_tb.cpp L113–125](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/data_mem_tb.cpp#L113-L125)).

The standalone memory has 9 address bits, so its last complete word starts at 508 and address 512 maps back to 0. The single-cycle CPU overrides this parameter with 17 address bits in `top.sv`, which means the standalone address checks only cover the smaller 512-byte configuration ([data_mem_tb.cpp L71–82](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/data_mem_tb.cpp#L71-L82), [top.sv L109–116](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/rtl/top.sv#L109-L116)).

The missing `data_ctrl` connection in Section 3.3 was the best example of the limit of these tests. I could supply `100` directly and the memory would perform LBU correctly. Only the CPU test checked whether that value actually reached the memory from the decoder. The 49 passes count test cases, not a percentage of RTL coverage.

---

## 4. F1 Starting Lights and Vbuddy

### 4.1 Trigger and Light Sequence

How would we establish whether the CPU had successfully executed the F1 program given that `a0` is 0 both before and after the sequence? A CPU which had never switched on a light would also give the correct final answer, leading me to use `nextLight()` to check each subsequent change in `a0`. For example, a change from 3 to 15 would indicate that 7 (3 lights on) had been missed.

The trigger is read using LBU at `0x20000`, a read-only address immediately above the 128 KiB data RAM. As the button may still be held down on resetting the processor, the program initially waits for its release before accepting a subsequent press.

Each additional LED sets one more bit in `a0`, giving `01, 03, 07, 0F, 1F, 3F, 7F, FF` in hexadecimal. Keeping the patterns explicit in the assembly made them easy to compare with the Vbuddy display, whilst the macro below handles the repeated setup for the delay subroutine ([f1.s L6–11](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/asm/f1.s#L6-L11), [f1.s L25–47](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/asm/f1.s#L25-L47)).

```asm
.macro light_then_wait mask
    li a0, \mask
    mv t0, s1
    jal ra, delay
.endm
```

Each time the macro is used, `jal ra, delay` stores the respective return address in `ra`, allowing a single `ret` to return to the correct point in the sequence irrespective of which light is on. The first 3 lights came on at cycles 221, 353 and 485 respectively, giving an interval of 132 cycles, of which 128 are accounted for by the 64 decrements and branches and the remaining 4 by setting up the counter, calling the subroutine, returning and loading the next pattern ([Delay routine](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/asm/f1.s#L38-L66), [Transition checks](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/top-f1_tb.cpp#L40-L72)).

### 4.2 Pseudo-Random Final Delay

In my opinion the final delay was particularly important as, had the lights gone off at the same interval as each subsequent light coming on, the driver could have anticipated the start by counting one further interval. I therefore made use of a 7-bit linear feedback shift register (LFSR) to vary the time for which all 8 lights remained on.

The LFSR works by XORing bits 6 & 5, the result of which becomes the new least significant bit on shifting the register one place to the left. An initial value of 1 was used as a value of 0 would give 0 on every subsequent XOR. As the LFSR advances whilst waiting for the trigger and once more at the start of the final hold, the delay depends on how long it takes to press the button, whilst still allowing me to calculate the expected delay for a given trigger cycle in simulation ([f1.s L13–22](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/asm/f1.s#L13-L22), [f1.s L49–66](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/asm/f1.s#L49-L66)).

| Run | LFSR value | Expected hold in cycles | Recorded transitions in cycles |
|---|---:|---:|---:|
| First start | 15 | 11 + 2 × (64 + 15) = 169 | 1314 − 1145 = 169 |
| Second start | 121 | 11 + 2 × (64 + 121) = 381 | 3157 − 2776 = 381 |

For an LFSR value of 15, the counter is loaded with 64 + 15 = 79. Each iteration consists of an ADDI and a BNE, i.e. 158 cycles in total. The remaining 11 cycles consist of 7 instructions to advance the LFSR, the addition, JAL, RET and clearing `a0`. This gives 169 cycles, which agrees with the difference between cycles 1314 and 1145 in `lights.csv` ([F1 assembly](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/asm/f1.s#L6-L66), [F1 checks and Vbuddy](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/top-f1_tb.cpp#L117-L202)).

### 4.3 Reset, Retriggering and Reaction Time

In `SequenceAndRetrigger`, the first press follows 200 idle cycles and remains high for 512 cycles after lights out. After a 16-cycle release, the second press lasts only until the first light comes on. To check the same behaviour across a reset, `ResetDuringSequence` resets the CPU with three lights on (`0x07`) and the button still held ([top-f1_tb.cpp L117–165](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/top-f1_tb.cpp#L117-L165)).

![Two F1 sequences with different holds at 255, and test_done and test_pass high at the final marker](personal_statement_assets/gtkwave/f1.png)

*Figure 4. The 2 starts in `SequenceAndRetrigger`. I have displayed `a0` in decimal so that all 8 values are legible.* [Waveform](personal_statement_assets/gtkwave/f1.fst) · [GTKWave layout](personal_statement_assets/gtkwave/f1.gtkw)

Referring to Figure 4, despite `trigger` remaining high after lights out in the 1st instance and going low almost immediately in the 2nd, both sequences reach 255 with the same 132-cycle spacing between lights. The difference can be seen in the widths of the 2 sections where `a0 = 255`, the 2nd final delay being over twice as long as the 1st.

The final hold ends where the reaction time begins. Whilst `lights.csv` gives the hold in CPU cycles, Vbuddy measures the time from lights out to the next press in milliseconds. Clearing any queued press before calling `vbdBar(0)` and `vbdInitWatch()` prevents an early press from counting as a reaction. The result returned by `vbdElapsed()` is then displayed on the screen ([Stopwatch and button handling](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/top-f1_tb.cpp#L165-L202)).

---

## 5. Compulsory Program Verification

### 5.1 The Five Supplied Assembly Programs

For each of the 5 supplied programs the value remaining in `a0` on completion could be compared directly with the expected result, allowing 10,000 cycles for each of the first 4 programs and 1,000,000 cycles for the 5th to account for the generation and subsequent summation of the histogram.

| Program | What the result tells me | Observed `a0` |
|---|---|---:|
| [ADDI and BNE](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/verify.cpp#L11-L17) | The last value copied out before the counter reaches 255 is 254. | 254 |
| [LI and ADD](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/verify.cpp#L20-L26) | The CPU constructs −9000 and 10000 and adds them correctly. | 1000 |
| [LBU and SB](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/verify.cpp#L29-L35) | Two adjacent bytes, 100 and 200, survive the stores and reload as unsigned values. | 300 |
| [JAL and RET](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/verify.cpp#L38-L44) | Three calls to the same subroutine increment 50 and return to three different addresses. | 53 |
| [Gaussian sum](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/verify.cpp#L47-L54) | The CPU adds the counts in bins 0 to 254. | 15,363 |

### 5.2 Gaussian Reference Display

However, obtaining a sum of 15,363 gives very little indication of the shape of the distribution, as transferring a sample from bin 7 to bin 8, for example, would leave the sum unchanged. The original reference program was therefore run separately, with `readBin()` recording the value loaded into `a0` by LBU at `0xBFC00060` and allowing a further 2 instructions (ADDI & BNE) before reading the subsequent bin.

Consider bins 5 to 8 inclusive. The respective counts are 2, 2, 1 and 0. All 255 counts agreed with the expected values and I used `display.csv` to plot the distribution below.

![GTKWave showing four checks on the Gaussian display loop with actual and expected counts of 2, 2, 1 and 0](personal_statement_assets/gtkwave/gaussian.png)

*Figure 5. The output from the reference program for bins 5 to 8 inclusive.* [Waveform](personal_statement_assets/gtkwave/gaussian.fst) · [GTKWave layout](personal_statement_assets/gtkwave/gaussian.gtkw)

What I found particularly interesting when comparing this with the F1 test was that had I used `nextLight()` here, I would have missed bin 6 altogether, as both bins 5 and 6 contain 2 samples. This can be seen in Figure 5 where `check_id` increments from 6 to 7 whilst `a0` remains at 2, with the cursor placed at check 8 (bin 7 as we start at bin 0).

![Gaussian histogram from the single-cycle simulation showing the count in each bin from 0 to 254](personal_statement_assets/gaussian.png)

*Figure 6. Values read from `a0` during the reference program’s display loop. Each bar represents one byte value.*

One disadvantage of my approach is the dependence on `0xBFC00060`. Even adding an instruction before the loop could shift the address, hence I would have to refer back to the disassembly if the reference program changed. I included a timeout in `waitForDisplay()` in case the CPU never reached the display loop ([top-pdf_tb.cpp L11–42](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/top-pdf_tb.cpp#L11-L42), [top-pdf_tb.cpp L55–72](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/top-pdf_tb.cpp#L55-L72)).

### 5.3 Results and Reproduction

The run on 10 December 2026 recorded eight passing automated cases on the single-cycle branch at `3436ff9`. These comprised the five supplied programs, the Gaussian display and two F1 cases. I kept the interactive Vbuddy demonstration separate because it needs a person to press the switch. [Testbench integration](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/eb38394cfc4ed907ad0ba3ff8a357551d6500d98) · [Five program checks](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/verify.cpp#L8-L54) · [Gaussian display](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/top-pdf_tb.cpp#L11-L72)

I used the following command from the repository root in WSL to run the eight automated cases together. I saved the traces I wanted to keep first because `doit.sh` clears the previous output directory. [doit.sh L35–36](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/doit.sh#L35-L36)

```bash
bash tb/doit.sh tests/top-f1_tb.cpp tests/verify.cpp tests/top-pdf_tb.cpp
```

---

## 6. Cache Implementation

### 6.1 Address Breakdown and Cache Hits

My contribution to the cache consisted of implementing a 4-way tree pseudo-LRU (PLRU) replacement policy, which determines which of the 4 ways to replace on a load miss once all the ways in a given set are valid. This requires 3 bits per set, one to select either pair of ways and a further bit per pair to select the respective way within it.

For the default parameters I used 28 bits for the tag, 2 for the set and 2 for the byte offset. This gives 4 sets of 4 words each, i.e. 4 × 4 × 4 = 64 bytes of data excluding the tags and control bits. Consider addresses `0x00` and `0x10`. They map to the same set but have different tags, hence can occupy 2 different ways of the set. Both the valid bit and the tag are checked to establish a hit ([cache.sv L1–7](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/8ed333f2984943551cc332685f0f0c972740a0cb/rtl/cache.sv#L1-L7), [cache.sv L23–35](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/8ed333f2984943551cc332685f0f0c972740a0cb/rtl/cache.sv#L23-L35), [cache.sv L56–78](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/8ed333f2984943551cc332685f0f0c972740a0cb/rtl/cache.sv#L56-L78)).

### 6.2 Tree Pseudo-LRU

Consider an access to way 2, belonging to the pair consisting of ways 2 & 3. As this is now the most recently accessed way, the root points towards ways 0 & 1 and the right pair points towards way 3, leaving the selection within the left pair unchanged.

```systemverilog
if (mem_access && (hit || !we)) begin
    plru[index].root <= ~current_way[1];
    if (current_way[1])
        plru[index].right_pair <= ~current_way[0];
    else
        plru[index].left_pair <= ~current_way[0];
end
```

To clarify the difference between PLRU and exact LRU, consider the following order of accesses to a full set, namely `0, 1, 2, 3, 0`. As way 1 was accessed least recently, I would expect LRU to replace it. However, the last access to way 0 causes the root to point towards ways 2 & 3, of which way 2 was accessed least recently, hence my implementation replaces way 2. Only 2 bits need updating per access, although I would need to compare the number of misses for the same program before drawing any conclusions regarding performance ([Victim selection and updates](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/8ed333f2984943551cc332685f0f0c972740a0cb/rtl/cache.sv#L69-L126)).

### 6.3 Write-Through Stores and Partial Writes

The cache uses a write-through policy, whereby a store hit updates both the cached word and the respective location in memory, whilst a store miss writes directly to memory without allocating a line. I preferred this for the initial implementation as there was no need to keep track of dirty words on replacement, although it does mean that subsequent stores to the same cached word each require a memory write. Arjun Dangui subsequently extended the interface to request L2 accesses ([My PLRU model](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/8ed333f2984943551cc332685f0f0c972740a0cb), [Arjun’s L2 changes](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/239a6af3cb532240ead21b01036ed9a703220bdf)).

The distinction between a load miss and a store also affects the address sent to memory. A fill needs the entire aligned word, so the cache clears the two low address bits and retains the offset to select the requested byte or halfword. A store needs that offset at the memory interface itself, along with the original transfer width ([cache.sv L80–99](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/8ed333f2984943551cc332685f0f0c972740a0cb/rtl/cache.sv#L80-L99), [cache.sv L102–117](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/8ed333f2984943551cc332685f0f0c972740a0cb/rtl/cache.sv#L102-L117)).

---

## 7. In-Order Superscalar Processor

### 7.1 Fetch and Dual-Issue Logic

Superscalar allows one CPU to issue more than one instruction per clock cycle. To clarify the difference between pipelining and superscalar, the former allows different stages of the processor to work on different instructions simultaneously, whilst the latter allows more than one instruction to be issued together. This particular implementation makes use of both features by fetching the subsequent pair of instructions whilst the current pair executes.

The RISC-V core consists of 2 execution lanes with one PC and one register file, fetching 2 consecutive instruction words at PC & PC + 4 and decoding both. Lane 1 is designated to handle register and immediate integer ALU operations (opcodes `0x33` & `0x13` respectively), hence loads, stores, branches and jumps execute alone in lane 0. This allowed me to retain a single interface to data memory ([superscalar.sv L26–49](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/superscalar.sv#L26-L49), [issue_decode.sv L12–18](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/issue_decode.sv#L12-L18)).

```systemverilog
assign reads_first_result = first.rd != 0 &&
                            (first.rd == second.rs1 || first.rd == second.rs2);
assign same_destination = first.rd != 0 && first.rd == second.rd;
assign pair_allowed = first.is_alu && second.is_alu &&
                      !reads_first_result && !same_destination;
```

Consider the following four instructions after the initial pipeline fill.

| Cycle | Lane 0 | Lane 1 | Reason |
|---|---|---|---|
| 1 | `addi x5, x0, 3` | `addi x6, x0, 4` | Both read zero and write different registers. |
| 2 | `add x7, x5, x6` | Idle | The following SUB needs the new value of x7. |
| 3 | `sub x8, x7, x5` | Depends on the next instruction | SUB can now read 7 and 3, giving x8 = 4. |

This particular case illustrates in-order dual issue. As SUB requires the result of ADD, it cannot be issued alongside it, hence the fetch PC is incremented by 4 as opposed to 8, allowing SUB to be reconsidered in lane 0 on the subsequent cycle. In the case of a taken branch or jump, both valid bits are cleared and the sequential fetch is discarded, leaving an empty execution cycle whilst the target is fetched ([Superscalar implementation](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/e2e73f5cda920c818bd1568c34b0b40e5f92df08), [Pairing logic](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/superscalar.sv#L44-L49), [Writeback and redirect](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/superscalar.sv#L133-L155)).

### 7.2 Register Dependencies

One of the less obvious issues with comparing the register fields of 2 consecutive instructions arises when one of these instructions makes use of an immediate. For example, in `addi x6, x0, 5`, bits 24 to 20 contain 5, which, if interpreted as a source register, would imply a dependency on a preceding instruction writing to x5, despite the fact that we are simply adding 5 to the contents of x0.

```systemverilog
assign op.rs2 = reads_rs2 ? instr[24:20] : 0;
```

To prevent this false dependency, unused register fields are assigned a value of 0 as the issue logic already disregards writes to x0. Each decoder produces an `instruction_t` containing the respective PC, immediate, source & destination registers as well as the control signals, whilst `completion_t` groups the results generated by lane 0 ([Register-use decoding](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/issue_decode.sv#L14-L46), [Shared instruction and result types](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/issue_types.svh#L4-L19)).

The next example shows why the order matters when one instruction reads x5 and the other writes it.

| Older instruction | Younger instruction | Decision |
|---|---|---|
| `addi x5, x0, 9` | `add x7, x5, x6` | Split. The ADD needs the new value of x5, which is still being calculated. |
| `add x7, x5, x6` | `addi x5, x0, 9` | Pair. The ADD needs the old value of x5, which it can read before the clock edge. |

The register file allows 4 simultaneous reads and up to 2 writes on the rising edge, hence the younger instruction may write to a register that the older instruction reads, as the old value is still available prior to this edge. However, if both instructions were to write to the same non-zero register, the register file would receive conflicting writes, in which case the pair is split ([Operand reads](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/superscalar.sv#L44-L59), [Clocked writes](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/superscalar.sv#L129-L155)).

### 7.3 Execution, Writeback and Redirection

Keeping the branch comparator and address calculation in lane 0 allowed me to reuse the ALU result for both memory accesses and register jumps. The `completion_t` structure carries the target and redirect flag separately from the value written back to the register file ([issue_types.svh L5–17](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/issue_types.svh#L5-L17), [issue_lane.sv L20–37](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/issue_lane.sv#L20-L37)).

```systemverilog
assign result.address = alu_result;
assign result.store_data = src2;
assign result.target = op.pc_ctrl == 2 ? {alu_result[31:1], 1'b0} : op.pc + op.immediate;
assign result.redirect = op.pc_ctrl != 0 && (!op.branch || taken);
```

For JALR, the ALU has already added the base register and immediate, so the target logic only has to clear bit 0. For a PC-relative transfer it adds the immediate to the PC carried with the instruction. Using the current fetch PC here would be wrong because fetching may already have advanced by four or eight bytes. [superscalar.sv L133–155](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/superscalar.sv#L133-L155)

As the issue logic only considers 2 adjacent instructions, even if the 3rd instruction were completely independent of the preceding 2, it would still have to wait. In simulation, `issue_pc` & `issue_count` allow me to follow the PC of the older instruction and the number of valid lanes (0, 1 or 2) respectively. Both outputs are left unconnected in `gesture_board.sv`, hence the gesture ID returned by the DE10-Lite gives no indication of how frequently both lanes were used ([Issue signals](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/superscalar.sv#L129-L131), [Board connections](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/gesture_board.sv#L38-L53)).

---

## 8. Gesture Recognition on the DE10-Lite

### 8.1 System Schematic

Having developed the RISC-V CPU, I wanted to make use of it in conjunction with the MAX 10 FPGA fabric of the DE10-Lite to further pursue my interest in computer vision. The application I decided on was a hand gesture classifier, using the built-in webcam to capture 3 reference gestures, namely a fist, an open palm and a peace sign, with the RISC-V CPU ultimately deciding which of the 3 gestures was being held up.

![Python exchanges frames and predictions through the JTAG mailbox. Lane 0 accesses data RAM, Conv3x3 and Dot4 over the memory-mapped interface.](personal_statement_assets/gesture-datapath.svg)

*Figure 7. The DE10-Lite gesture classifier. Lane 0 issues the loads and stores that move values between the mailbox, data RAM and the two accelerators. Lane 1 can execute an independent integer operation.*

Both accelerators, namely Conv3x3 & Dot4, are dedicated hardware circuits implemented alongside the superscalar CPU, which runs the firmware, moves the data, controls the peripherals and selects the winning class. The CPU passes the output of Conv3x3 to Dot4 through data RAM, allowing the 36 generated edge values to be reused for each of the 3 gestures ([gesture_board.sv L38–53](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/gesture_board.sv#L38-L53), [superscalar.sv L79–126](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/superscalar.sv#L79-L126), [gesture.s L37–83](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/gesture.s#L37-L83)).

### 8.2 Webcam Input and Hand Coverage

To obtain the coverage values, Python takes the absolute difference between an empty background and each captured “frame” (new image to classify), dividing the resulting hand mask into an 8×8 grid and checking the coverage of each cell by the hand. Each cell occupies one byte, so if the first 4 cells measure 1, 2, 3 and 4 respectively, Python sends the word `0x04030201`, where cell 1 occupies the least significant byte. The subsequent word carries cells 5 to 8 inclusive and so on.

```python
def features(roi, background):
    difference = cv2.absdiff(roi, background)
    mask = (difference > 30).astype(np.float32)
    # Each cell measures how much of it the hand covers. Full coverage is 127.
    small = cv2.resize(mask, (8, 8), interpolation=cv2.INTER_AREA)
    return np.rint(small * 127).astype(np.int32).ravel()
```

To clarify what is being measured here, a pixel is assigned a value of 1 in the mask if it differs from the background by more than 30 greyscale levels. The coverage of each cell is then scaled from 0 to 127, where 0 corresponds to an empty cell and 127 to a fully covered cell. As we are measuring coverage, a dark hand against a light background could give exactly the same result as a light hand against a dark background, although a change in lighting could also be picked up as part of the hand ([webcam.py L15–20](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/webcam.py#L15-L20), [webcam.py L143–155](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/webcam.py#L143-L155)).

![The highlighted area of a synthetic peace sign contains 40 foreground pixels out of 64 and produces a coverage value of 79.](personal_statement_assets/gesture-coverage.svg)

*Figure 8. I used the synthetic peace sign from [test_model.py L7–28](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/test_model.py#L7-L28) so I could follow one prediction through the CPU. In the 2nd row, the 4th cell contains 5 columns of 8 foreground pixels. This gives 40 out of 64, hence Python assigns it a value of 79. I have counted rows and columns from 1 throughout the figures.*

### 8.3 USB-Blaster, JTAG and the Mailbox

The mailbox is a small set of intermediary hardware registers through which the host PC and the RISC-V CPU exchange one word at a time. Python passes a word to Quartus, which drives it into the FPGA over USB-Blaster/JTAG and toggles a sequence bit, allowing 2 identical words in succession to be recognised as separate transfers. For example, 8 consecutive fully covered cells would result in `0x7F7F7F7F` being sent twice ([DE10-Lite implementation](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c2e2ed8243009dd552c94b82ccd609d3bcaac2af), [JTAG transfer](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/bridge.tcl#L15-L33), [Board interface](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/gesture_board.sv#L26-L53)).

The RISC-V CPU runs at 6.25 MHz, obtained by dividing the 50 MHz clock on the DE10-Lite by 8. The firmware polls the pending flag at `0x20200`, reads the word at `0x20204` and subsequently uses a separate store instruction to copy it into data RAM, writing a reply at `0x20208` when the host may proceed. As the same store instruction can be used to write to RAM or to a peripheral, the RAM write enable is disabled on selecting a peripheral ([Clock and handshake](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/gesture_board.sv#L4-L49), [Address decoding](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/superscalar.sv#L79-L126), [Receive routine](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/gesture.s#L91-L98)).

At the start of each board session Python sends an `EDGE` command followed by the model (3 edge centroids and their respective biases). Each centroid consists of 36 weights occupying 9 words, with a further signed word per gesture for the bias, giving 3 × (9 + 1) = 30 words. The subsequent frames require 16 words each as 4 coverage values fit in one 32-bit word. Hence, including the `EDGE` command, for `y` predictions we require a payload of **31 + 16y words** from the host to the board.

The model occupies bytes 0–119 in data RAM, whilst the raw frame and edge map occupy bytes 256–319 and 320–355 respectively, allowing each subsequent frame to overwrite the previous one whilst leaving the model in place ([Model upload](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/webcam.py#L82-L91), [Firmware memory layout](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/gesture.s#L1-L46)).

```asm
receive:
    lw t0, 0(s1)
    beqz t0, receive
    lw a0, 4(s1)
    ret
```

The request/acknowledge handshake works by returning an acknowledgement on receipt of each of the first 15 words of a frame, where `s1` in the above subroutine holds the base address of the mailbox. Word 16 completes the grid, so its reply contains the winning ID, i.e. 0 for “fist”, 1 for “open palm” and 2 for “peace”. The Tcl script waits for the respective sequence bit to be returned before passing the reply back to Python ([bridge.tcl L19–31](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/bridge.tcl#L19-L31), [gesture.s L91–98](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/gesture.s#L91-L98)).

![The model takes 31 words including EDGE. Each subsequent frame takes 16 words. The third frame word contains 0x4F000000.](personal_statement_assets/gesture-mailbox.svg)

*Figure 9. The cell highlighted in Figure 8 is the 12th value sent. As 79 is `0x4F` in hexadecimal, it occupies the most significant byte of the 3rd word. The first 2 words are both zero, which is a useful example of why I needed the sequence bit.*

### 8.4 Conv3x3 and the Edge Map

Initially, Dot4 compared the 64 coverage values of the frame with the respective centroids, whilst Conv3x3 was used independently to provide a live edge display. Although the gaps between the fingers were visible on the display, switching it off would have made absolutely no difference to the winning ID as none of the edge values were used in calculating the scores.

This led me to integrate the 2 accelerators by amending the firmware to pass the 36 generated edge values to Dot4, retaining the original coverage model so that both methods of classification could subsequently be compared using the same recording.

```asm
lbu t2, 0(t0)
sw t2, 12(s9)
lw t3, 12(s9)
bgez t3, next_pixel
srli t3, t3, 2
sb t3, 0(t1)
```

Bit 31 of the result indicates when a complete 3×3 patch is available, which explains the use of `bgez` above, as a word with bit 31 set would be interpreted as a negative signed number. The largest positive filter response is 4 × 127 = 508, hence shifting right by 2 brings the result back into the range 0–127 inclusive. Storing the least significant byte using SB also removes the validity bit, which now occupies bit 29 ([Integration commit](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/efe7bf76b16f39071e1fd31d127eed8083e56125), [Filter and byte storage](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/gesture.s#L47-L62)).

Conv3x3 effectively answers the question “how much more of the right hand side of the patch is covered than the left?” Consider a patch consisting of 3 identical rows of `10, 10, 90`, where the difference across each row is 90 − 10 = 80. The Sobel X filter counts the middle row twice, giving a response of 80 + 160 + 80 = 320, which the firmware divides by 4, storing 80. If every cell had a coverage value of 90, all 3 differences would be 0, which explains why a uniformly covered patch gives no edge response.

Reversing the patch gives −320, which the hardware clips to 0. I would like to try taking the absolute value and retraining the centroids. This would retain the other side of each finger as well.

The CPU supplies the 8×8 grid one cell at a time, row by row, with the initial result available at cell 19 (8 cells from the 1st row, the same from the 2nd and 3 from the 3rd). As illustrated in Figure 1 of Shi, Wong & So (2019), on moving the 3×3 patch one column to the right, 2 of the 3 columns remain the same. By retaining the earlier values in row buffers and registers, the FPGA only requires the CPU to send each cell once. The patch fits in 6 positions across the image and 6 down, hence 36 edge values are generated ([Window storage and arithmetic](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/conv3x3.sv#L7-L57)).

![The highlighted 3 by 3 window gives a Sobel X response of 237, stored as 59 at row 1, column 2 of the edge map.](personal_statement_assets/gesture-convolution.svg)

*Figure 10. Moving the 3×3 window one place to the right gives the patch outlined above. The middle row contributes 2 × 79 and the bottom row contributes 79. The right shift discards the remainder when dividing 237 by 4, giving 59. This is the 2nd value I pass to Dot4.*

### 8.5 Centroids and the Classification Score

Python first filters each training frame and subsequently averages the edge strengths at each grid point for the respective gesture, providing 3 centroids (one per gesture). The order in which this is carried out is particularly important as, for example, 2 responses of +80 and −80 at the same position would average to 0, whilst clipping each response and dividing by 4 prior to averaging gives 20 and 0 respectively, resulting in a weight of 10.

![Three peace-sign training maps have values of 24, 48 and 59 at the highlighted position. The rounded average is 44.](personal_statement_assets/gesture-centroid.svg)

*Figure 11. I trained the model at offsets of −2, 0 and +2 pixels. The weight corresponding to the 2nd edge value is therefore 44. I repeated this for all 36 positions. Blank cells represent 0. The test frame in Figure 8 is shifted by +1 pixel and was kept separate from these 3 training examples.*

The 36 pairs used by Dot4 come from comparing 2 corresponding 6×6 grids, namely the edge map of the captured frame and the centroid for a given gesture. Each edge value is paired with the weight at the same coordinate, transferring 4 edge values & 4 weights at a time to Dot4. This gives 9 updates per centroid, i.e. 27 Dot4 updates for a complete prediction, as opposed to 48 for the original 8×8 coverage grid.

However, we cannot rely on the dot product alone to pick the winning ID. For example, if the edge value in a particular cell is 3 and the respective weights of 2 centroids are 3 and 6, the dot products for this single pair would be 9 and 18. Without a bias the 2nd centroid would therefore be preferred, despite the 1st being an exact match.

Python computes one bias per gesture, namely the negative sum of the squared weights of the respective centroid. Applying **2 × dot product + bias** to the above example gives 2 × 9 − 9 = 9 and 2 × 18 − 36 = 0, favouring the exact match. As the sum of the squared edge values of the frame is common to all 3 comparisons, the highest score corresponds to the closest centroid by squared distance (Mensink et al., 2013) ([Python training](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/webcam.py#L185-L195), [Firmware scoring loop](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/gesture.s#L63-L93)).

```python
def fit(samples):
    # Squared distance includes the same frame term for every class. Dropping it
    # leaves a score of twice the dot product minus the squared template length.
    centers = np.rint([np.mean(group, axis=0) for group in samples]).astype(np.int32)
    return centers, -(centers * centers).sum(axis=1)
```

To clarify the difference between a weight and a score, the weight at a given point is the average edge strength at that same point across the training images for a particular gesture. This remains constant throughout the board session, whilst the score is recalculated for each subsequent frame using all 36 pairs ([webcam.py L27–40](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/webcam.py#L27-L40), [webcam.py L185–195](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/webcam.py#L185-L195)).

### 8.6 Dot4 and the Firmware Scoring Loop

The first four pairs are enough to check the byte order by hand. In this example the least significant byte holds the first value in each group.

| CPU access | Effect inside Dot4 |
|---|---|
| Store zero at `0x20100` | Clear the running sum before starting a new gesture. |
| Store `0x04030201` at `0x20104` | Hold the four edge values 1, 2, 3 and 4. |
| Store `0x00020001` at `0x20108` | Multiply by weights 1, 0, 2 and 0. The sum increases by 1 × 1 + 2 × 0 + 3 × 2 + 4 × 0 = 7. |
| Load from `0x20100` | Read the accumulated dot product. The firmware does this after all nine groups. |

In Eyeriss, Chen et al. (2016) discuss how keeping partial sums close to the hardware carrying out the multiplications reduces data movement. In the case of Dot4, writing the 4 weights adds the 4 respective products to a single running sum on the rising edge, allowing the CPU to read this sum once all 9 groups are complete. In hindsight, `dot_product` would have been a more appropriate name for the output than `score`, as the CPU still has to double the result and apply the respective gesture’s bias once ([Dot4 implementation](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/rtl/dot4.sv#L12-L28), [Firmware loop](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/gesture.s#L63-L93)).

```asm
lw   t0, 0(s0)
slli t0, t0, 1
add  t0, t0, s7
bge  s5, t0, skip
```

It should be noted that all 3 scores can be negative. For example, given scores of −20, −5 and −10 for fist, open palm and peace respectively, we would expect open palm to win. Had the highest score been initialised to 0, none of the 3 scores would have exceeded it, leaving fist selected by default. I therefore initialised `s5` to `0x80000000` (the most negative signed 32-bit number), using BGE to retain the earlier gesture in the event of a tie, in accordance with Python’s `argmax`.

![The first Dot4 group contributes 3,076. Open palm has the highest raw dot product, but peace has the highest corrected score of 88,897.](personal_statement_assets/gesture-scoring.svg)

*Figure 12. The 59 from Figure 10 is multiplied by the 44 from Figure 11, contributing 2,596 to the 1st group. I found this frame particularly useful as the largest dot product would have given open palm. Applying the bias changes the winning ID to 2 (peace). The values shown are calculated using the [Python golden model](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/webcam.py#L105-L115) for this synthetic frame.*

### 8.7 Python Golden Model and Hardware Verification

The Python golden model gives an expected gesture ID for each webcam frame, allowing me to check the result returned by the RISC-V CPU. As the entire grid is available to Python, the difference between the left and right sides of each patch can be obtained by subtracting columns of the array directly, whilst the FPGA has to reconstruct each patch as the individual cells arrive. This allowed me to check the positioning of the rows in the buffers as well as the arithmetic itself.

| Check | What I did | What it could catch |
|---|---|---|
| Filter arithmetic | Compared all 64 replies for each of four kernels, including identity, Sobel X and extreme negative and positive weights. | A missing valid bit, incorrect signed multiplication or a negative result escaping the clamp. |
| Filter connected to Dot4 | Sent a left edge, a right edge, a blank frame and the left edge again. The expected IDs for these artificial templates were 1, 2, 0 and 1. | A shifted output column or a previous frame affecting the next prediction. |
| Complete classifier | Trained synthetic hands at horizontal offsets of −2, 0 and +2 pixels, then tested at +1. I used the sequence fist, palm, peace, palm, fist, peace in both modes. | A classifier that only reproduced its training inputs or failed to clear its accumulated state between frames. |

For each of the 4 filters, all 64 positions were checked, including the 28 positions at which the 3×3 patch was incomplete. This was particularly relevant for a uniformly covered patch as the lower bits of a valid response of 0 would be identical to those of an incomplete patch, the distinction being made by bit 31. All 256 comparisons agreed with the Python reference in simulation. The subsequent synthetic gesture test consists of 6 successive poses per classifier mode ([Filter and integration tests](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/test_filter.py#L5-L58), [Synthetic gesture tests](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/test_model.py#L10-L54)).

In the Python model, the following two lines select the feature vector and calculate the winning class. With 36 weights per class Python uses the filtered frame. With 64 it uses the original coverage grid. The matrix multiplication evaluates all three dot products, and `np.argmax` returns 0 for fist, 1 for open palm or 2 for peace. [webcam.py L105–115](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/webcam.py#L105-L115)

```python
vector = edges(pixels) if centers.shape[1] == 36 else pixels
label = int(np.argmax(2 * (centers @ vector) + bias))
```

To check the hardware, Python sends the original 64 coverage values to the board in 16 packed words, allowing Conv3x3 to calculate its own edge map and Dot4 to accumulate the products for each gesture. The CPU then applies the respective biases and returns the winning ID. Comparing this ID with the Python prediction establishes whether both implementations selected the same gesture, whilst comparing it with the gesture actually held up gives an indication of recognition accuracy ([Prediction and replay checks](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/webcam.py#L105-L128)).

In simulation, the C++ testbench holds `host_word` steady with `host_pending` high until the CPU replies or 10,000 cycles elapse. Each template in the four-frame test uses a different byte lane. Sending frames matching templates 2, 1, 0 and 2 respectively allows me to check whether the CPU returns the same ID for the first and last frames, having accumulated the products for 2 other gestures in the interim ([test_cpu.cpp L20–37](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/test_cpu.cpp#L20-L37), [test_cpu.cpp L71–83](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/test_cpu.cpp#L71-L83)).

To include the Python gesture cases as well as the filter and mailbox checks, I use the following command from the DE10 branch’s repository root. The script rebuilds the firmware and runs the simulated processor. Testing a physical board also requires programming it through Quartus. ![test.sh L1–13](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/test.sh#L1-L13)

```bash
bash fpga/gesture/test.sh --python
```

### 8.8 Live Gesture Classification on the DE10-Lite

Having captured the background with the green box empty, I held each of the 3 gestures within the box and used keys `1`, `2` & `3` to record examples of a fist, an open palm and a peace sign respectively. Each key press added a further example to the corresponding group, allowing me to vary the position of my hand between samples.

![Gesture classifier training window with a green capture box and all three sample counts at zero](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/main/docs/personal_statement_assets/IMG-20261211-WA0031.jpg)

*Figure 13. The training window before collecting the first sample. The 3 values in square brackets give the number of examples collected for each gesture.*

![Watch the live gesture demonstration on the DE10-Lite (MP4, 21 seconds)](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/main/tb/videos/VID-20261211-WA0027.mp4)

Having trained the model again, I compared the gesture I held up to the webcam with the prediction displayed on screen. Of the 20 poses I tried, **all 20 were identified correctly (100%)**. What I found particularly interesting was that, on passing the 11 frames recorded in the earlier session through the same retrained classifier, the board returned open palm on every occasion, giving 5/11. Whilst the classifier was consistent across the 20 poses I tried live, I would need to repeat the exercise under different conditions to establish how well it generalises between sessions.

---

## 9. Mistakes Made

### 9.1 Leaving a0 Tied to 5

When initially looking through the CPU tests I questioned why, at this stage of the project, there was anything wrong with leaving `a0` tied to 5. In hindsight, the most misleading result I could have obtained would have been a pass, had I chosen to test ADD by adding 2 and 3 and checking for 5 in `a0`.

With `assign a0 = 32'd5` in `top.sv`, the expected result was already present at the output before the first instruction had even been fetched. In connecting the datapath to the top-level module, I therefore brought out the existing `reg_array[10]` output of the register file. Referring back to the F1 program, the same output could now be used to establish both when each LED came on and how long all 8 remained on, as each change in the pattern corresponded to a write to x10 ([Original top.sv](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/25121d86d74395972d2d2ec6d1d939092240dbd2/rtl/top.sv#L1-L9), [Datapath connection](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/20e86bfb3da86e66b13b750aa2bf650f41a3c4e3/rtl/top.sv#L23-L29), [Register file](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/20e86bfb3da86e66b13b750aa2bf650f41a3c4e3/rtl/alu_reg_file.sv#L19-L27)).

### 9.2 Selecting the Wrong Shift Operation

Having implemented SLL, SRL & SRA, I had initially assigned the 3 operations control values of 2, 3 & 4 respectively. Whilst this worked with the original ALU, in the extended version these same values selected AND, OR & XOR respectively. For example, had I left the control unit unchanged, an instruction to shift 8 logically to the right by 1 would have given 8 OR 1 = 9, as opposed to 4.

What I had overlooked was that even after amending the values to 7, 8 & 9, only SLL could be represented using the 3 bits I had allowed for `alu_ctrl`. I therefore increased its width to 4 bits in the control unit, `top.sv` & `alu_top.sv`, whilst leaving `funct3` at 3 bits. One of the cases I added to the datapath testbench involved shifting −8 arithmetically to the right by 1 and checking for −4, i.e. `0xFFFFFFFC`, both at the output of the ALU and subsequently in `a0` ([Original shift codes](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/20e86bfb3da86e66b13b750aa2bf650f41a3c4e3/rtl/control_unit.sv#L1-L9), [ALU operations](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/72123a0be681a55e31711d8c087e55a629923f59/rtl/alu.sv#L17-L29), [Control signal amendments](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/72123a0be681a55e31711d8c087e55a629923f59), [Datapath test](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/72123a0be681a55e31711d8c087e55a629923f59/tb/tests/alu_top_tb.cpp#L68-L92)).

### 9.3 Why the ALU Test Missed a Decoder Fault

A similar issue arose when testing ADD & SUB, as I had connected `instruction[31:25]` to what was by then a 1-bit `funct7` input on the control unit. Of the 7 bits supplied, only bit 25 was retained, whereas it is bit 30 which distinguishes ADD from SUB and SRL from SRA.

Having amended the connection to `instruction[30]`, it initially seemed fairly intuitive to select SUB whenever this bit was high for `funct3 = 000`. However, considering the instruction `addi a0, a0, 1024`, the very same bit is high as it now forms part of the immediate. In the regression test, using 7 & 3 as the operands for ADD and SUB gave 10 and 4 respectively, following which the ADDI should give 4 + 1024 = 1028. Selecting SUB on the basis of bit 30 alone would have given −1020, hence the additional check for a register instruction in the decoder ([Decoder fix](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/1fa4a04999ebc8d1e1f003e1edef9b4589d42bc0), [Arithmetic regression](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/cpu_regression_tb.cpp#L9-L23)).

### 9.4 Running the Testbenches in WSL

In trying to keep `doit.sh` as close as possible to the file supplied with the project brief, I had initially assumed that changing the filenames to correspond to those of our modules would be sufficient. One detail I had overlooked was the space in the name of my own working directory, `RISC-V Processor`.

Enclosing the path in quotation marks allowed the shell to pass it as a single argument, although the same issue arose again when building the C++ simulation using the Makefile generated by Verilator. Having initially kept a separate `doit-wsl.sh`, I incorporated the changes into `doit.sh` by using `--Mdir` to build in a temporary directory and moving `obj_dir` back into `test_out` on completion. This allowed me to run the same testbenches from the original directory without having to maintain 2 versions of the script ([WSL changes](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/6f770a95283b9e85deadeb8527b08eb3e3b2041b), [Build directory](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/6f770a95283b9e85deadeb8527b08eb3e3b2041b/tb/doit.sh#L27-L39), [Verilator and Make](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/6f770a95283b9e85deadeb8527b08eb3e3b2041b/tb/doit.sh#L64-L96)).

### 9.5 Integrating the Second Execution Lane

Whilst amending the register reads in `superscalar.sv`, I had inadvertently left both versions of the 2nd execution lane in a working draft, one of which still made use of `read_reg()` whilst the other used `src1_1` & `src2_1`. In effect I had declared the register array twice, assigned `operand_b1` twice and instantiated 2 ALUs both called `execute1`. The version I committed makes use of 4 read ports on the same register file, with `alu_src` determining whether the 2nd operand supplied to `execute1` is `src2_1` or the immediate ([Register reads and lane 1](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/e2e73f5cda920c818bd1568c34b0b40e5f92df08/rtl/superscalar.sv#L41-L73)).

A further mistake I made was in assuming that pushing `superscalar.sv` was sufficient for the rest of the group to make use of it. The very first line included `issue_types.svh`, which I had omitted from the commit, and hence the definitions of both `instruction_t` & `completion_t` were missing. On checking what was actually on GitHub I added the header separately. Even with this amendment, the original instruction memory only supplied a single instruction, whereas the 2nd decoder required the instruction at PC + 4. The DE10-Lite implementation includes this additional output, `rd_next`, in conjunction with `issue_decode.sv` & `issue_lane.sv`. In hindsight, building the processor from a fresh checkout of the branch would have been a fairly straightforward way of picking up on all 3 missing files ([Initial commit](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/e2e73f5cda920c818bd1568c34b0b40e5f92df08), [Header added separately](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/cfe1e686a62fc266ed98ae422d8ba21eefaaf93b), [Original instruction memory](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/e2e73f5cda920c818bd1568c34b0b40e5f92df08/rtl/instr_mem.sv#L1-L6), [Dual fetch](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/c2e2ed8243009dd552c94b82ccd609d3bcaac2af/rtl/instr_mem.sv#L1-L24), [DE10-Lite integration](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c2e2ed8243009dd552c94b82ccd609d3bcaac2af)).

### 9.6 Checking Predictions Against the Recorded Gesture

One question I kept coming back to when looking at the edge display was how the values I could see on the screen were actually being used to determine the winning ID. On following the firmware from the receipt of the last word of the frame to the first multiplication in Dot4, it became apparent that I could have removed Conv3x3 altogether and obtained exactly the same predictions. The display was useful in checking the filter, although at this stage I had yet to make use of it in recognising a gesture ([Original classification routine](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/c2e2ed8243009dd552c94b82ccd609d3bcaac2af/fpga/gesture/gesture.s#L20-L54), [Separate filter routine](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/c2e2ed8243009dd552c94b82ccd609d3bcaac2af/fpga/gesture/gesture.s#L67-L87)).

What I found particularly misleading about an early run on the DE10-Lite was that the one peace sign I held up was identified correctly. Had I only checked this particular gesture I would have been quite pleased with the result, whereas on looking through the remaining 10 predictions, all 5 fists and all 5 open palms had also been classified as peace, giving an overall result of 1/11 ([Accelerator integration](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/gesture.s#L37-L83), [Recorded predictions](personal_statement_assets/verification-results.txt)).

Having subsequently passed the 36 edge values to Dot4 as described in Section 8.4, I compared the 2 models in Python using one training example per gesture and the same 11 labelled frames for testing. Although all 11 were now classified correctly, I do not think it would be fair to attribute this improvement to Conv3x3, as I had changed the training examples and obtained exactly the same result using the original coverage model. On subsequently sending these same frames to the DE10-Lite, I obtained 11/11 using the previous edge model and 5/11 after retraining it. As the firmware was the same in both instances, this made me question how representative my training examples were of the positions in which I held my hand across the 2 sessions ([Board log and Python replay](personal_statement_assets/verification-results.txt), [Python and FPGA comparison](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/efe7bf76b16f39071e1fd31d127eed8083e56125/fpga/gesture/webcam.py#L105-L128)).

---

## 10. Reflections

I am very happy with the progress achieved by the team in this project, and also satisfied with the contributions I have made, including the extension I undertook. Using knowledge from IAC & Software systems lectures and through comprehensive research, I tried to push my knowledge as far as possible, implementing things I felt were quite beyond my comfort zone. With a highly capable tool that is AI, I made sure to make complete use of it as a learning tool, interrogating it if I didn't understand why some code wasn't working, or to help me provide a skeleton for a module, for example. 

Of the programs used to verify the processor, I found the F1 starting lights particularly useful in understanding the relevance of the instructions I had implemented. Whilst testing JAL individually established whether PC + 4 was written to the destination register, it was only on calling the same delay subroutine after each of the first 7 light patterns that the significance of storing a different return address on each occasion became apparent to me. If I were to repeat the project, I would write a short assembly program in conjunction with each addition to the RTL.

With regards to the gesture classifier, the aspect I found most interesting was combining the two accelerators' functions with the CPU - after all, this project is related to the RISC-V CPU, so I made sure to make use of its processing ability while taking advantage of the parallelism offered by the FPGA. The integration of all the parts together into a tangible result was very satisfying, especially when it was successful. Given more time, I would be particularly interested in establishing exactly how dependent the model is on the positioning of the hand within the frame, and if there is another feature I can add to ensure immediate recognition instead of uncertainly labelling the gesture - using another accelerator to improve identification reliability. 

---

## 11. AI Usage Declaration

I made use of ChatGPT & Codex largely as a means of learning throughout the project, particularly when trying to understand how an instruction made its way through the processor and subsequently relating this to what I could see in GTKWave. One area in which I found this particularly useful was in getting the `doit.sh` file supplied with the project brief to run under WSL, whilst keeping the amendments to the original script to a minimum. This is one such case where I used the LLM as a handholding feature for trivial tasks such as pushing a large number of files or opening the gesture classifier without needing to waste time on WSL typing the command, especially when debugging and making rapid changes in code. 

Given I haven't used an FPGA before and had no prior knowledge, I used worked alongside codex so I could synthesise my logic onto the board, and connect it with the RISC-V CPU. Usage of the FPGA firmware and Quartus-lite required me to rely on ChatGPT to assist me while simultaneously learning from it. Other generated code includes parts of the Python "Golden Model" given the time constraints - I made sure to understand the overall function and general skeleton, but due to the time consuming nature of converting to a different syntax from C++ & SystemVerilog, I used Codex to fill in the gaps. 

With regards to the research I carried out for the gesture classifier, I used ChatGPT to help find relevant papers and explain how the methods discussed in them related to my own implementation while attempting to understand it myself. One question I had was why, having calculated a dot product for each of the 3 gestures, I could not simply take the largest of the 3 as the winning ID. Working through a numerical example in conjunction with the nearest-centroid method discussed by Mensink et al. (2013) helped me understand how a gesture with considerably stronger edges could give a larger dot product than an exact match, hence the inclusion of a separate bias for each gesture in the Python model. 

I also used ChatGPT to relate Figure 1 of Shi, Wong & So (2019) to the row buffers in Conv3x3. What I found particularly useful was following which 6 of the 9 cells were retained on moving the filter one place to the right, as this explained how the CPU could supply each cell once despite it being used in several calculations. Similarly, the discussion of partial sums in Eyeriss (Chen et al., 2016) helped explain the advantage of accumulating all 9 groups of 4 products within Dot4 before the CPU reads the result. New concepts such as a "Mailbox" were covered by Codex before I made my own version tailored to the CPU & FPGA. 

I also used these tools to help debug and test parts of the CPU, testbenches, F1 program and gesture classifier, allowing me to catch errors which I would be unable to due to heavy time constraints as well as to prepare the figures and draft and revise this statement to remove any typos or grammar mistakes. 

---

## 12. References

**Selected contributions in the Team 12 repository**

- [Conditional branches and assembly tests (`25121d8`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/25121d86d74395972d2d2ec6d1d939092240dbd2)
- [Shift and jump instructions (`20e86bf`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/20e86bfb3da86e66b13b750aa2bf650f41a3c4e3)
- [Decoder and memory wiring fixes (`1fa4a04`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/1fa4a04999ebc8d1e1f003e1edef9b4589d42bc0)
- [Module tests, F1 and reference programs (`eb38394`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/eb38394cfc4ed907ad0ba3ff8a357551d6500d98)
- [Four-way pseudo-LRU cache model (`8ed333f`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/8ed333f2984943551cc332685f0f0c972740a0cb)
- [In-order superscalar implementation (`e2e73f5`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/e2e73f5cda920c818bd1568c34b0b40e5f92df08)
- [DE10-Lite gesture classifier (`c2e2ed8`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c2e2ed8243009dd552c94b82ccd609d3bcaac2af)
- [Conv3x3 and Dot4 integration (`efe7bf7`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/efe7bf76b16f39071e1fd31d127eed8083e56125)

**Technical references**

- Smith and Sohi (1995). [The Microarchitecture of Superscalar Processors](https://doi.org/10.1109/5.476078). Instruction issue and dependencies.
- Piccardi (2004). [Background Subtraction Techniques: A Review](https://doi.org/10.1109/ICSMC.2004.1400815). Background subtraction.
- Mensink et al. (2013). [Distance-Based Image Classification: Generalizing to New Classes at Near-Zero Cost](https://inria.hal.science/hal-00817211/preview/mensink13pami.pdf). Nearest-centroid classification.
- Genc et al. (2021). [Gemmini: Enabling Systematic Deep-Learning Architecture Evaluation via Full-Stack Integration](https://people.eecs.berkeley.edu/~ysshao/assets/papers/genc2021-dac.pdf). Processor and accelerator integration.
- Chen et al. (2016). [Eyeriss: A Spatial Architecture for Energy-Efficient Dataflow for Convolutional Neural Networks](https://www.cs.cmu.edu/afs/cs/academic/class/15740-f19/www/papers/isca16-chen-eyeriss.pdf). Local accumulation and data movement.
- Shi, Wong and So (2019). [High-Throughput Line Buffer Microarchitecture for Arbitrary Sized Streaming Image Processing](https://doi.org/10.3390/jimaging5030034). Streaming windows and line buffers.

---
