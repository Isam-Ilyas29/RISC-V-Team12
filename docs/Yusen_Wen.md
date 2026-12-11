# Personal Statement: Contributions to RISC-V Processor Project

**Yusen Wen** (GitHub: `NXGYun`), Team 12


## Table of Contents
- [1. Overview](#1-overview)
- [2. Single-Cycle Processor](#2-single-cycle-processor)
  - [2.1 Program Counter](#21-program-counter)
  - [2.2 Debugging the First Integration](#22-debugging-the-first-integration)
- [3. Completing the RV32I Instruction Set](#3-completing-the-rv32i-instruction-set)
  - [3.1 LUI and AUIPC](#31-lui-and-auipc)
  - [3.2 ALU Decoding](#32-alu-decoding)
- [4. Pipelining: Hazard Unit](#4-pipelining-hazard-unit)
  - [4.1 Forwarding](#41-forwarding)
  - [4.2 Stalling and Flushing](#42-stalling-and-flushing)
  - [4.3 Testing](#43-testing)
- [5. Running the CPU on an FPGA](#5-running-the-cpu-on-an-fpga)
  - [5.1 Data Memory in Block RAM](#51-data-memory-in-block-ram)
  - [5.2 Board Wrapper](#52-board-wrapper)
  - [5.3 Benchmark Program](#53-benchmark-program)
  - [5.4 Results](#54-results)
- [6. Cache Integration and Branch Prediction](#6-cache-integration-and-branch-prediction)
  - [6.1 Fixing Cached Loads in the Pipeline](#61-fixing-cached-loads-in-the-pipeline)
  - [6.2 Static Branch Prediction](#62-static-branch-prediction)
  - [6.3 Data Cache for the Superscalar](#63-data-cache-for-the-superscalar)
- [7. Final CPU: Five-Stage Dual-Issue Superscalar](#7-final-cpu-five-stage-dual-issue-superscalar)
  - [7.1 Fetching Two Instructions](#71-fetching-two-instructions)
  - [7.2 Pairing Rules](#72-pairing-rules)
  - [7.3 Forwarding Across Two Lanes](#73-forwarding-across-two-lanes)
  - [7.4 Stalling on a Cache Miss](#74-stalling-on-a-cache-miss)
  - [7.5 Testing](#75-testing)
- [8. Supporting the Application Demos](#8-supporting-the-application-demos)
- [9. Mistakes Made](#9-mistakes-made)
- [10. Reflections](#10-reflections)
- [11. Key Commits](#11-key-commits)


---

## 1. Overview

My work on this project started with the program counter of the single-cycle CPU and ended with the final top module, a five-stage CPU that can issue two instructions per cycle. In between, I designed the hazard unit for the pipeline, brought the CPU up on a PYNQ-Z1 FPGA board, and wrote the benchmark we used to compare our designs.

| Area | My contribution |
|---|---|
| Single-cycle | PC register and next-PC logic, integration fixes, `LUI` and `AUIPC`, ALU decoding fixes |
| Pipeline | Hazard unit (forwarding, stalling, flushing) and its testbench |
| FPGA | Block RAM data memory, PYNQ-Z1 wrapper, Vivado scripts, on-board timer |
| Superscalar | Static branch prediction, data cache integration, final five-stage dual-issue CPU |
| Verification | Benchmark with a Python reference model, self-checking programs, test runner fixes |
| Documentation | [FPGA Summary](FPGA%20Summary.md), single-cycle block diagram, five-stage superscalar block diagram |

Much of my later work built on modules written by my teammates. Arjun wrote the data cache, Phalgun wrote the two-stage superscalar and the gesture accelerators, and Isam wrote the pipeline registers, the pipelined datapath and the instruction cache. I say where I built on their work in the sections below.

---

## 2. Single-Cycle Processor

### 2.1 Program Counter

I wrote the first version of the program counter as two modules. `pc_reg.sv` holds the current PC, and `pc_top.sv` contains the two adders and the multiplexer that choose the next one:

```systemverilog
assign inc_PC    = PC + 32'd4;
assign branch_PC = PC + ImmOp;

mux #(.DATA_WIDTH(WIDTH)) pc_mux (
    .in0(inc_PC),
    .in1(branch_PC),
    .sel(PCsrc),
    .out(next_PC)
);
```

Keeping the register separate from the next-PC logic meant that only `pc_top.sv` had to change when jumps were added. The `branch_PC` adder was also useful later, because it already computed the value that `AUIPC` needs.

### 2.2 Debugging the First Integration

When we put our modules together, the design did not compile. I went through the RTL and fixed missing commas and semicolons in port lists and declarations. I also renamed the ALU wrapper from `top` to `alu_top`, because it had the same name as the CPU's top module.

I found a functional problem in the register file too: `x0` was an ordinary register that could be overwritten. RISC-V requires it to always read as zero, so I protected both the write and the reads:

```systemverilog
always_ff @(posedge clk)
    if (WE3 && AD3 != 0)
        reg_array[AD3] <= WD3;

assign RD1 = (AD1 == 0) ? '0 : reg_array[AD1];
assign RD2 = (AD2 == 0) ? '0 : reg_array[AD2];
```

Later I drew the single-cycle CPU as a block diagram in Issie:

![Single-cycle block diagram](RV32I%20CPU%20Single%20Cycle%20Block%20Diagram/TOP/main.png)

---

## 3. Completing the RV32I Instruction Set

We split the remaining instructions between us. I took the U-type instructions and combined them with the ALU decoding that Arjun had started on another branch.

### 3.1 LUI and AUIPC

Both instructions use an immediate format that the sign-extension unit did not support, so I widened `imm_src` from 2 to 3 bits and added the U-type case:

```systemverilog
3'b100: imm_op = {imm[31:12], 12'b0};
```

Neither instruction needs the ALU. `LUI` writes the immediate itself, and `AUIPC` writes `PC + immediate`, which the branch adder already produced. I widened `result_src` to 3 bits and added both values to the writeback multiplexer, which avoided adding a second multiplexer in front of the ALU:

| `result_src` | Value written to `rd` | Used by |
|---|---|---|
| `000` | ALU result | Arithmetic and logic |
| `001` | Memory data | Loads |
| `010` | `PC + 4` | `JAL`, `JALR` |
| `011` | Immediate | `LUI` |
| `100` | `PC + immediate` | `AUIPC` |

The control unit was refactored several times after this, but these five encodings are still used in the final CPU.

### 3.2 ALU Decoding

While merging the ALU decoding into my branch, I fixed two bugs:

- **Assignment instead of comparison:** some conditions used `=` where `==` was intended.
- **`ADDI` decoded as `SUB`:** `ADD` and `SUB` are told apart by `funct7`, but in an I-type instruction those bits belong to the immediate. An `ADDI` with the wrong immediate could therefore subtract. I restricted `SUB` to R-type instructions:

```systemverilog
alu_ctrl = (opcode == ALU_R && funct7 == 7'h20) ? SUB : ADD;
```

The second bug only appears for particular immediates, so a simple `ADDI` test would not have found it.

---

## 4. Pipelining: Hazard Unit

I designed `hazard_unit.sv` for the five-stage pipeline. It is purely combinational: it compares the register numbers held in each stage and decides when to forward, stall or flush. Isam then connected it to the pipeline registers and datapath.

### 4.1 Forwarding

An instruction in Execute may need a result that has not been written back yet. The unit checks the Memory stage first and then the Writeback stage:

```systemverilog
if      (Rs1E != 0 && Rs1E == RdM && RegWriteM) ForwardAE = 2'b10;
else if (Rs1E != 0 && Rs1E == RdW && RegWriteW) ForwardAE = 2'b01;
else                                            ForwardAE = 2'b00;
```

Two details matter here:

- **Priority:** if both stages write the same register, the instruction in Memory is the newer one, so its value must win.
- **`x0`:** an instruction may name `x0` as its destination, but that value must never be forwarded.

### 4.2 Stalling and Flushing

Forwarding cannot solve a load followed immediately by an instruction that uses the loaded value, because the data does not exist yet. The unit holds Fetch and Decode for one cycle and puts a bubble into Execute:

```systemverilog
assign lwStall = (ResultSrcE == 3'b001) && (RdE != 0) &&
                 ((RdE == Rs1D) || (RdE == Rs2D));

assign StallF = lwStall;
assign StallD = lwStall;
assign FlushD = PCSrcE;
assign FlushE = lwStall | PCSrcE;
```

`FlushE` has two causes. A load-use stall needs a bubble in Execute, and a taken branch has to remove the two instructions fetched behind it.

### 4.3 Testing

I wrote a 16-case GoogleTest testbench with the module. As well as the normal cases, it checks the ones that are easy to get wrong:

- Memory has priority over Writeback when both match
- Each operand can choose a different source
- A matching register number is ignored if the instruction does not write (stores and branches)
- `x0` is never forwarded and never causes a stall
- An ALU dependency does not stall

Because the unit was tested on its own before the pipeline existed, the forwarding and stall logic itself did not have to be rewritten when it was connected.

---

## 5. Running the CPU on an FPGA

For the full documentation of this section, see the [FPGA Summary](FPGA%20Summary.md), which I wrote.

A design that works in Verilator does not always work on a board. I took our CPU to the PYNQ-Z1, which meant changing the memory, writing a wrapper for the board, and building a way to measure performance.

### 5.1 Data Memory in Block RAM

Our data memory was 128 KiB with an asynchronous read. Block RAM on the FPGA only supports clocked reads, so this design could not be mapped to it. I rewrote `data_mem.sv` as four byte-wide banks with registered outputs.

Splitting the memory into banks raised a problem with misaligned accesses. A word at address 6 uses bytes 6 and 7 from one row and bytes 8 and 9 from the next. I gave each bank its own row address, so that banks below the starting offset read the next row:

```systemverilog
assign row0 = row + ROW_WIDTH'(offset > 2'd0);
assign row1 = row + ROW_WIDTH'(offset > 2'd1);
assign row2 = row + ROW_WIDTH'(offset > 2'd2);
assign row3 = row;
```

A misaligned word therefore still takes a single access. I added a test that writes and reads words across a row boundary to check this.

### 5.2 Board Wrapper

I wrote `pynq_top.sv` to connect the CPU to the board. It includes:

- An MMCM that generates the CPU clock, set by one divider value
- A slow-clock mode on a switch, so that a program can be followed on the LEDs
- Synchronisers and debouncing for every button and switch
- A reset that is held until the CPU has seen several clock edges
- A timer that starts on the trigger button and stops when the program finishes

The timer counts CPU cycles, and microseconds from a separate 100 MHz clock. The flags that cross between the two clock domains go through two-stage synchronisers. The results are read in Vivado through a VIO core. I also wrote Tcl scripts that build the project from the command line and switch between programs.

### 5.3 Benchmark Program

To compare our designs fairly, I wrote [`benchmark.S`](../tb/asm/benchmark.S), which uses all 37 RV32I instructions. Each pass fills arrays with pseudo-random numbers, sorts them, checks the order, calculates a checksum, multiplies in software and runs a jump table. It repeats this 2,257 times, which is about 100 million instructions.

The benchmark also checks correctness. I wrote a separate [Python model](../tb/reference/benchmark_model.py) that calculates the expected result of a pass. The CPU compares every pass with that value and finishes with `a0 = 0xFFFF`, or with `0x555x` if a stage failed. I also broke the benchmark on purpose to confirm that it reports errors: a wrong checksum gave `0x5556` and a failed sort gave `0x5552`.

### 5.4 Results

To find each maximum clock frequency, the clock divider was lowered until Vivado reported that the design no longer met timing.

| | Single-cycle | Pipelined | Superscalar | Superscalar with cache |
|---|---|---|---|---|
| Max clock | 25.0 MHz | 66.7 MHz | 55.6 MHz | 43.5 MHz |
| Benchmark cycles | 99,978,338 | 146,251,353 | 82,612,979 | 99,520,167 |
| Instructions per cycle | 1.00 | 0.68 | 1.21 | 1.00 |
| Benchmark time | 4.00 s | 2.194 s | **1.652 s** (at 50 MHz) | 2.29 s* |

\* Calculated from the simulated cycle count and the clock frequency. The other times were measured on the board.

The pipelined CPU had the fastest clock but was not the fastest design, because stalls and flushes cost it 46% more cycles than the single-cycle CPU. The best result came from the superscalar, at 2.42 times the speed of the single-cycle CPU. Execution time depends on both the cycle count and the clock, and improving one often makes the other worse.

---

## 6. Cache Integration and Branch Prediction

### 6.1 Fixing Cached Loads in the Pipeline

After Arjun's L1 and L2 caches were connected to the pipelined CPU, loads did not work correctly. I found three related problems and fixed them in `top.sv`:

| Problem | Fix |
|---|---|
| The L1 access signal used `mem_write` and `result_src`, names left over from the single-cycle CPU | Use the Memory-stage signals `mem_write_m` and `result_src_m` |
| Data memory was read on the rising edge, so on a miss the data arrived a cycle after the cache needed it | Read on the falling edge, so the data is ready within the Memory stage |
| The cache output was not held in the Memory to Writeback register | Register it with the rest of the stage |

The first problem was easy to miss. The names looked correct, but they were not connected to anything in the pipelined version.

### 6.2 Static Branch Prediction

Every taken branch cost the superscalar a cycle, and loops take a branch on almost every trip. I added static prediction, which depends only on the instruction:

| Instruction | Prediction | Reason |
|---|---|---|
| `JAL` | Taken | Always jumps |
| Backward branch | Taken | Usually the end of a loop |
| Forward branch | Not taken | Usually skips a short section |
| `JALR` | Not predicted | The target depends on a register |

The direction of a branch is the sign bit of its immediate, so the prediction needs almost no hardware:

```systemverilog
assign op.predict_taken = op.pc_ctrl == 1 && (!op.branch || op.immediate[31]);
```

The execute lane now has to redirect when the prediction was *wrong*, instead of whenever a branch is taken. If a branch was predicted taken and was not, it returns to `PC + 4`:

```systemverilog
assign goes_to_target  = op.pc_ctrl == 1 && (!op.branch || taken);
assign result.redirect = op.pc_ctrl == 2 || goes_to_target != op.predict_taken;
```

On the benchmark, this reduced the cycle count from 109.8 million to 95.0 million, a reduction of 13.5%. I chose static prediction over a two-bit predictor because it needs no tables, and our benchmark is mostly made of loops.

### 6.3 Data Cache for the Superscalar

I connected the L1 and L2 caches to the two-stage superscalar. This needed two additions to `cache.sv`:

- **`rd_valid`** stops the cache from filling until the block RAM has returned its data. Without it, a miss would store the wrong word.
- **`flush`** empties the cache. The cache stores aligned words, so accesses that cross a word boundary go straight to memory. A store like this could leave old data in the cache, so it clears every valid bit.

Flushing the whole cache is a blunt solution, but these stores are rare and it is simple to show that it is correct.

The result was not what I first expected from a cache. It *added* 4.8% more cycles, because block RAM was already fast and misses now cost one extra cycle. The improvement came from the clock. Data memory no longer had to respond within half a cycle, so the maximum frequency rose from 34.5 MHz to 43.5 MHz, and the benchmark took 17% less time overall.

---

## 7. Final CPU: Five-Stage Dual-Issue Superscalar

By this point we had a pipelined CPU with a fast clock and a superscalar with a low cycle count, each with its own top module. I combined them into one CPU in [`top.sv`](../rtl/top.sv), with branch prediction, forwarding, Isam's instruction cache and the L1 and L2 data caches. I reused Phalgun's decode and execute lane modules, and wrote three new ones:

| Module | Purpose |
|---|---|
| `hazard_unit_dual.sv` | Pairing rules, load-use stall and forwarding for two lanes |
| `reg_file_dual.sv` | Four read ports, two write ports and a writeback bypass |
| `branch_predict.sv` | Static prediction in the Fetch stage |

I drew the block diagram below to show the complete CPU. Lane 0 runs along the top of the Execute stage and lane 1 runs below it. The green lines are forwarding, writeback and PC redirects, and the orange lines are the stall, flush and hazard signals that connect every stage to `hazard_unit_dual`.

![Five-stage dual-issue CPU](RV32I%20CPU%20Pipelined%20Superscalar%20Block%20Diagram/pipelined_superscalar_cpu.png)

### 7.1 Fetching Two Instructions

I added a second output to the instruction cache, so that it supplies two instructions per cycle when both are in the same cache line. The second instruction is not used if the first is a branch predicted taken.

When the two instructions in Decode cannot run together, only the first one leaves. The second moves into the first slot and one new instruction is fetched behind it:

```systemverilog
if (split_d) begin
    // second did not issue: move it to the first slot and refill behind it
    pc0_d    <= pc1_d;
    instr0_d <= instr1_d;
    valid0_d <= 1'b1;
    pc1_d    <= pc_f;
    instr1_d <= word0_f;
    valid1_d <= !icache_stall;
end
```

This means the CPU can still try to pair two instructions in the next cycle, instead of losing the fetch slot.

### 7.2 Pairing Rules

Lane 0 can execute any instruction and lane 1 only has an ALU. The second instruction issues with the first only if all of these are true:

```systemverilog
assign issue0 = valid0_d && !load_use;
assign issue1 = issue0 && valid1_d && second_d.is_alu &&
                !reads_first_result && !same_destination && !second_waits;
```

- It is an ALU instruction
- It does not read the result of the first instruction
- It does not write the same register as the first instruction
- It does not need a load that is still in Execute

The previous cached version only paired two ALU instructions. Here the first instruction can also be a load, store, branch or jump. If a branch in lane 0 was predicted wrongly, the instruction paired with it in lane 1 is younger, so it is cancelled as well.

### 7.3 Forwarding Across Two Lanes

The original hazard unit had two operands and two possible sources. The dual-issue version has four operands, and each can come from either lane in either Memory or Writeback:

```systemverilog
if (rs_e[i] == 0)                      forward_e[i] = REG;
else if (write1_m && rd1_m == rs_e[i]) forward_e[i] = M1;
else if (write0_m && rd0_m == rs_e[i]) forward_e[i] = M0;
else if (write1_w && rd1_w == rs_e[i]) forward_e[i] = W1;
else if (write0_w && rd0_w == rs_e[i]) forward_e[i] = W0;
else                                   forward_e[i] = REG;
```

The rule is the same as in my first hazard unit: the newest value wins. Preventing a pair from writing the same register also keeps this simple, because two lanes in the same stage can never both match.

### 7.4 Stalling on a Cache Miss

A load that misses in both data caches waits one cycle for block RAM, and every stage holds during that time. This has to include Writeback. An instruction in Execute may be using a value forwarded from Writeback, and if Writeback moved on during the stall, that value would be gone before Execute could use it.

An instruction cache miss is handled differently. It only sends empty slots into Decode, so the instructions already in the pipeline can keep going.

### 7.5 Testing

I wrote the superscalar testbench and the assembly programs it runs, apart from the F1 and PDF programs:

| Test | What it checks |
|---|---|
| `Rv32iSelfCheck` | Known results for the RV32I instructions |
| `DualIssueHazards` | Pairing rules, load-use, cancelled pairs, misaligned accesses |
| `BranchPrediction` | A 100-trip loop must finish within 205 cycles |
| `Cache` | Hits, misses, evictions and accesses across two words |
| `F1Lights`, `PdfProgram` | The reference programs give the right output |
| `BenchmarkAllInstructions` | Three passes of the benchmark, reporting instructions per cycle |
| `ResetRestarts` | A reset in the middle of a program starts it again |

The assembly programs are self-checking. Each check has a number, and a failure puts that number in `a0`, so I could see which case had failed before opening a waveform. The branch prediction test has a cycle limit because a CPU with broken prediction would still give the correct result, only more slowly.

All 13 testbenches pass on the final CPU. On the short benchmark it takes 134,090 cycles for three passes, at 0.99 instructions per cycle. That is about 31% fewer cycles per pass than the single-issue pipeline. This CPU has only been tested in simulation, and I have not yet measured its maximum clock frequency on the FPGA.

---

## 8. Supporting the Application Demos

My teammates built two applications around the CPU, and I worked on connecting them to it.

**Gesture recognition (Phalgun, DE10 board):** I merged this branch into `main`. Its program was stored in a separate ROM module with its own generator script. I changed it to load through the same `instr_mem` as our other programs and removed the duplicate files. I later moved the demo onto the final CPU.

**LiDAR SLAM (Arjun, `LIDAR` branch):** I integrated the SLAM accelerator and HDMI output with the pipelined CPU. The I/O port was driven by signal names that did not exist in the pipelined design, so I connected it to the Memory stage. I also kept I/O accesses out of the cache. This is essential, because a cached status register would keep returning its old value. Vivado ran out of memory while initialising the 128 KiB data memory, so I wrote a Tcl script that splits the data file into one file per byte lane before synthesis.

---

## 9. Mistakes Made

**Reading memory on the falling edge:** When I first moved the superscalar to the FPGA, I read data memory on the falling edge so that a load could finish in one cycle. It worked in simulation, but it left only half a cycle to read the registers and calculate the address. With branch prediction added, that version reached only 34.5 MHz. I had solved a functional problem without thinking about its effect on timing. Using a rising-edge memory with the cache in front of it fixed this.

**Trusting a test runner that hid failures:** Our `doit.sh` script kept the previous test executable when a new build failed, and then ran it again. Several testbenches no longer compiled against the pipelined CPU, but the script did not count them as failures. I fixed it to delete the old executable first and count a failed build as a failure, and then repaired the control unit, PC and PDF tests. Since then I have tried to make sure that a test can fail before I trust it.

**Tests tied to exact timing:** Some of our CPU tests checked values at exact cycle numbers. They passed on the single-cycle CPU and broke on the pipeline, even though the pipeline was correct. I rewrote them to check the order of results instead, which is why the same tests can run on the final CPU.

**Committing too much at once:** My main FPGA commit changed 28 files, including the memory, the superscalar, the board wrapper and the tests. A change that size is hard to review, and it would have been hard to undo just one part of it. Smaller commits would have been better.

---

## 10. Reflections

### What I'm Taking Away

The main thing I learned is to judge a design by its total execution time. Before building on the FPGA, I thought of a better CPU as one that needs fewer cycles. The results showed that this is only half of the answer: the pipeline used the most cycles and still beat the single-cycle CPU, and the cache added cycles but made the program faster. I could only see this because we had a benchmark and real timing reports.

I also learned how much simulation does not show. Verilator accepted an asynchronous 128 KiB memory and a half-cycle path without complaint, but neither is practical on an FPGA. I now think about which hardware a piece of SystemVerilog will become while I am writing it.

### Collaboration

A large part of my work was joining modules written by different people. Most of the bugs I fixed were at the boundaries between modules, such as a signal from the wrong stage, a name that no longer existed, or data arriving one cycle late. The modules themselves were usually correct. This taught me that the timing of an interface needs to be agreed as clearly as its signal names.

### Looking Forward

If I had more time, I would continue with:

- **FPGA timing of the final CPU:** this is the most important missing result. Its cycle count is similar to the earlier superscalar with cache, so whether it is faster depends on the clock frequency it reaches. I expect its five stages to help, but I have not measured it.
- **Larger cache lines:** the data caches hold one word per line, so they do not benefit from reading neighbouring addresses.
- **Dynamic branch prediction:** a two-bit predictor would help with branches that do not follow the backward-taken pattern, and a return address stack would help with `JALR`.
- **A more capable second lane:** lane 1 can only execute ALU instructions, which limits how often two instructions can be paired.

---

## 11. Key Commits

| Date | Commit | Description |
|---|---|---|
| 12 Nov | [`76a2d61`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/76a2d61), [`3a78367`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/3a78367) | PC register and next-PC logic |
| 19 Nov | [`ce56d91`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/ce56d91) | Syntax fixes and `x0` hardwired to zero |
| 22 Nov | [`79ae7b4`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/79ae7b4), [`794fbc5`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/794fbc5) | `LUI`, `AUIPC` and ALU decoding |
| 30 Nov | [`9c3193e`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/9c3193e) | Hazard unit and testbench |
| 10 Dec | [`6f889c2`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/6f889c2) | Superscalar on the PYNQ-Z1, block RAM, benchmark |
| 11 Dec | [`f3d4605`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/f3d4605) | Cached loads fixed in the pipelined CPU |
| 11 Dec | [`cda4e08`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/cda4e08) | Gesture program loaded through `instr_mem` |
| 11 Dec | [`2a4a6d3`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2a4a6d3) | Test runner and testbench fixes |
| 11 Dec | [`2cc0cab`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2cc0cab) | Branch prediction, superscalar data cache, FPGA summary |
| 11 Dec | [`36a0489`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/36a0489) | SLAM and HDMI on the pipelined CPU (`LIDAR` branch) |
| 11 Dec | [`354f34b`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/354f34b) | Final five-stage dual-issue CPU |

## 12. AI Usage Declaration

I have used Claude throughout the project mostly as a tool for learning and understanding how to implement new concepts, particularly for the stretch goals and further extensions. This was my first time working with an FPGA and Vivado, thus I have found it particularly useful to have Claude guide me through what exactly is needed to synthesize our RISC-V CPU designs in Vivado, such as with the FPGA wrapper and constraint files.

Additionally, I have used AI to handle menial tasks such as pushing large files to Github, drafting documentations and diagrams, and assist in handling merge conflicts with my project team members. For example, I gave Claude our single cycle CPU files and drafted the initial block diagrams, then drew them by hand in Issie. I also looked at previous teams and their documentations, and asked Claude to generate templates for how we should write our documentation.
