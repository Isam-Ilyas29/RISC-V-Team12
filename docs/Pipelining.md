# Pipelining

## Table of Contents
- [1. Overview](#1-overview)
- [2. Implementation](#2-implementation)
- [3. Schematic](#3-schematic)
- [4. Testing & Verification](#4-testing--verification)
- [5. Future Improvements](#5-future-improvements)
- [6. References](#6-references)

---

## 1. Overview

Pipelining increases the throughput of our RISC-V CPU. We split the single-cycle processor into five stages (fetch, decode, execute, memory and writeback), so up to five instructions can be in progress at once, each in a different stage. In an ideal pipeline this would make the clock five times faster. Each instruction still takes about as long to complete (latency doesn't improve), but one finishes every cycle, so throughput goes up.

In practice the speed-up is smaller: the clock can only run as fast as the slowest stage allows, every stage adds a fixed timing overhead, and hazards cause stalls.

On the PYNQ-Z1, our pipelined CPU runs at **66.7 MHz** and finishes the benchmark in **2.194 s**, **1.82 times** faster than the single-cycle CPU (4.00 s at 25.0 MHz).

### Where the overhead comes from

We followed Kunkel and Smith [1], a paper our textbook [3] points to. They split a stage's clock period into three parts:

- **Propagation delay:** the time data takes through the stage's logic and wires on its slowest path. This is the useful work, and the only part that shrinks as we add stages.
- **Clock skew:** the clock reaching different registers at slightly different times. Each stage loses this much every cycle.
- **Data skew:** the difference between a stage's fastest and slowest paths.

The paper works these out from gate delays and latch timing on 1980s hardware, using simulations of a CRAY-1S. Instead, we synthesised and implemented the single-cycle CPU in Vivado for our PYNQ-Z1 (XC7Z020, speed grade -1) and read each value from the timing report.

Two things differ from the paper:

- **Data skew adds nothing on the FPGA.** The paper's Earle latches stay open while the clock is high, so fast data could race through them. FPGA flip-flops only capture on the clock edge, so data skew becomes a separate hold check, which our design passes (worst hold slack +0.323 ns).
- **Flip-flops add their own delay.** The paper's Earle latches build the latch into the logic, so the latch itself adds no delay. Ours take 0.518 ns to output a new value (clock-to-Q) and need their input 0.081 ns before the clock edge (setup).

### How to calculate overhead

Each stage's clock period is its propagation delay plus a fixed overhead [2]:

`T_c = t_pd + t_pcq + t_setup + t_skew + t_jitter`

| Term | From the timing report | Value |
|---|---|---|
| Clock-to-Q (t_pcq) | `FDRE (Prop_fdre_C_Q)` | 0.518 ns |
| Setup (t_setup) | `FDRE (Setup_fdre_C_D)` | 0.081 ns |
| Clock skew (t_skew) | Clock Path Skew (DCD − SCD + CPR) | 0.064 ns |
| Clock jitter (t_jitter) | Clock Uncertainty | 0.035 ns |
| Data skew | Hold check (passes) | 0 ns |
| **Overhead per stage** | | **0.698 ns** |

The propagation delay comes from the slowest path in the single-cycle CPU, Path 1, which goes from the PC through every block to the register file. We split it into the blocks it passes through:

![Path 1 of the single-cycle timing report, split into blocks](media/single_cycle_path1_blocks.png)
*Figure 1. Path 1 of the single-cycle CPU (Vivado), from `pc_reg[5]` to `reg_array_reg[7][10]`. 75% of the delay is routing.*


| Block | Delay |
|---|---|
| Fetch | 1.565 ns |
| Register read | 2.309 ns |
| ALU input mux | 0.827 ns |
| ALU | 3.593 ns |
| Data memory | 3.755 ns |
| Write back | 3.078 ns |
| **Propagation delay (t_pd)** | **15.127 ns** |

Adding the 0.698 ns overhead gives 15.83 ns, which matches Vivado's result: 63 MHz. This build used a 512-byte LUT RAM, which is enough to measure timing. The board build needs 128 KiB of block RAM clocked on the falling edge, so it only reaches 25.0 MHz ([single-cycle doc](single_cycle.md#25-changes-for-the-fpga)).

![Destination clock path of Path 1](media/single_cycle_path1_clock.png)
*Figure 2. The other end of Path 1: clock pessimism, clock uncertainty (jitter) and the setup time.*

### How many stages did we choose?

Adding a stage only helps while the delay it removes from the slowest stage outweighs the extra 0.70 ns of overhead and the extra stalls. Deeper pipelines throw away more instructions on a taken branch, and stall longer when an instruction needs a result that isn't ready yet.

We modelled every way of splitting the measured path into 1 to 15 stages, multiplying each design's clock period by its average cycles per instruction (CPI). The CPI depends on how often the program hits each hazard. The paper measured this by simulating real programs (the Livermore Loops) [1], so we did the same with our benchmark (section 4.3):

| Stages | Clock | CPI | Time per instruction | Speed-up |
|---|---|---|---|---|
| 1 (single-cycle) | 63 MHz | 1.00 | 15.83 ns | 1.00× |
| 4 | 161 MHz | 1.28 | 7.96 ns | 1.99× |
| 5 (textbook split) | 161 MHz | 1.46 | 9.08 ns | 1.74× |
| 6 | 225 MHz | 1.82 | 8.11 ns | 1.95× |
| 8 | 233 MHz | 2.01 | 8.64 ns | 1.83× |
| 15 | 413 MHz | 4.83 | 11.70 ns | 1.35× |

![Time per instruction against the number of stages](media/pipeline_depth.png)
*Figure 3. Time per instruction for the best split at each depth. Typical hazard rates (13% taken branches, 5% load-use) made the curve flat from 4 to 10 stages. Our benchmark has more of both, so deep pipelines lose more.*


We kept five stages due to the timing and deadline scope of this project. It is also the standard design, easier to debug stage by stage, and a good base for adding branch prediction later.

#### Why does our data suggest 4 stages is the best?

Real CPUs often use 10 or more stages, because they can afford it. A branch predictor guesses most branches correctly, and out-of-order execution runs other instructions while one waits for a result. Our CPU has neither, so every extra stage adds stalls that cancel out the faster clock. At, for example, 13 stages, the 0.698 ns overhead is also over a quarter of every cycle. In a custom chip, a flip-flop costs a few gate delays, whilst, on our FPGA, the overhead is fixed by the fabric and the wires are slow.

#### Why didn't we model branch prediction?

We didn't model branch prediction because our CPU had neither at this stage and we wanted a quick turn around when gathering this data. Modelling a predictor also needs its accuracy which is unique to the specific predictor's design and program. Each program would provide different hazard errors.

### Where the memory register goes

In the textbook pipeline, data memory is read during the memory stage and the result is saved in the memory/writeback (M/W) register. That works in simulation, but not on our FPGA. Our memory map has 128 KiB of data memory (the PDF program's data starts at `0x10000`), which is too big for LUT RAM, so it has to go in block RAM. Block RAM can only be read on a clock edge, so we had two options:

1. Give the RAM its address a stage early, straight from the ALU, so the data comes out during the memory stage.
2. Give the RAM its address in the memory stage, and use the RAM's own output register as the M/W register.

We went with option 2 for three reasons:

- All of the RAM's inputs (address, store data, write enable and load type) come straight from the E/M register, so we don't add anything to the ALU's path.
- We can use the same `data_mem.sv` in both CPUs. The single-cycle CPU clocks it on the falling edge, and the pipeline clocks it on the rising edge.
- Loads still take one cycle, so the hazard unit stays the same.

The downside is that the byte select, sign extension and result mux end up after the register, in writeback. So in one cycle, a load result has to come out of the RAM, get formatted, be forwarded into the branch compare, and if the branch is taken, flush the two instructions behind it. We calculated this path using the same pieces of Path 1, plus the block RAM's clock-to-out of 2.46 ns. It came to **12.1 ns (82 MHz)**, which makes it the slowest path in the design.

---

## 2. Implementation

All code links point to commit [`6f889c2`](https://github.com/Isam-Ilyas29/RISC-V-Team12/tree/6f889c20f9c8116e6c88d585f233c36e73f491cd), the version measured on the board.

### 2.1 Pipeline registers

Four registers split the datapath. Each is an `always_ff` block that copies its inputs on the rising edge.

| Register | Carries | Control |
|---|---|---|
| [`fd_register.sv`](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/6f889c20f9c8116e6c88d585f233c36e73f491cd/rtl/fd_register.sv) | Instruction, PC, PC + 4 | `en = !stall_d`, `clr = flush_d` |
| [`de_register.sv`](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/6f889c20f9c8116e6c88d585f233c36e73f491cd/rtl/de_register.sv) | Control signals, both register values, PC, PC + 4, immediate, rs1, rs2, rd | `clr = flush_e` |
| [`em_register.sv`](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/6f889c20f9c8116e6c88d585f233c36e73f491cd/rtl/em_register.sv) | Write enables, result select, load/store type, execute result, store data, rd | None |
| [`mw_register.sv`](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/6f889c20f9c8116e6c88d585f233c36e73f491cd/rtl/mw_register.sv) | Register write enable, result select, execute result, trigger value, rd | None |

### 2.2 Execute

Branches and jumps are decided in execute. The branch unit compares the forwarded operands, and `pc_src_e` goes high for a taken branch, `jal` or `jalr` ([top.sv L161–182](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/6f889c20f9c8116e6c88d585f233c36e73f491cd/rtl/top.sv#L161-L182)). The results of `jal`, `jalr`, `lui` and `auipc` are also picked in execute (`ex_result_e`), so they can be forwarded from the memory stage like any ALU result.

### 2.3 Hazards

| Hazard | Type | Solution | Cost |
|---|---|---|---|
| An instruction needs a result that hasn't been written back yet | Data | Forward | None |
| An instruction needs the result of the load just before it | Data | Stall | 1 cycle |
| A branch or jump is taken | Control | Flush | 2 cycles |

```verilog
assign lwStall = (ResultSrcE == 3'b001) && (RdE != 0) && ((RdE == Rs1D) || (RdE == Rs2D));

assign StallF  = lwStall;
assign StallD  = lwStall;

// Flushing (control hazards)
// TODO: Branch prediction
assign FlushD  = PCSrcE;
assign FlushE  = lwStall | PCSrcE;
```

*From [hazard_unit.sv L36–44](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/6f889c20f9c8116e6c88d585f233c36e73f491cd/rtl/hazard_unit.sv#L36-L44).*

### 2.4 Files

| File | Purpose |
|---|---|
| `rtl/top.sv` | Pipelined datapath |
| `rtl/fd_register.sv`, `de_register.sv`, `em_register.sv`, `mw_register.sv` | Pipeline registers |
| `rtl/hazard_unit.sv` | Forwarding, stalls and flushes |
| `rtl/data_mem.sv` | Block RAM data memory, whose output register is the M/W register |
| `tb/tests/top-pipelining_tb.cpp` | Pipeline tests |
| `docs/analysis/pipeline_model.py` | Depth and clock model |
| `docs/analysis/hazard_count.c` | Counts the benchmark's hazards |

---

## 3. Schematic

Solid arrows show instructions and data. Dotted arrows show forwarding, the branch decision and flushes. The **critical** path is the slowest one: a load result leaves the RAM's output register, is formatted in writeback, forwarded into the branch unit, and a taken branch flushes the F/D and D/E registers, all in one cycle. The register write and bypass from writeback, the stalls and the PC redirect are left out to keep the diagram readable (section 2.3 lists them).

```mermaid
flowchart LR
    F["Fetch<br/>instruction memory"] --> FD[[F/D]] --> D["Decode<br/>register read"] --> DE[[D/E]] --> E["Execute<br/>forwarding muxes,<br/>branch unit, ALU"] --> EM[[E/M]] --> M["Memory<br/>RAM gets the address"] --> MW[["M/W = RAM<br/>output register"]] --> W["Writeback<br/>byte select, extend,<br/>result mux"]
    HU[Hazard unit]
    E -. taken .-> HU
    HU -. flush .-> FD
    HU -. flush .-> DE
    W -. forward .-> E
    M -. forward .-> E

    classDef crit fill:#FAECE7,stroke:#D85A30,stroke-width:2px,color:#4A1B0C
    class MW,W,E,HU,FD,DE crit
    linkStyle 7,8,9,10,11 stroke:#D85A30,stroke-width:3px
```

---

## 4. Testing & Verification

### 4.1 Testbenches

Each testbench uses GoogleTest through Verilator and runs with `bash tb/doit.sh`. All 15 pass on the pipelined CPU.

- **Pipeline tests** ([top-pipelining_tb.cpp](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/6f889c20f9c8116e6c88d585f233c36e73f491cd/tb/tests/top-pipelining_tb.cpp)): four short programs, each aimed at one hazard. They check forwarding from memory, a register written in writeback and read in decode on the same cycle, a load-use stall, and a taken branch flushing the two instructions behind it.
- **Hazard unit tests** ([hazard_unit_tb.cpp](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/6f889c20f9c8116e6c88d585f233c36e73f491cd/tb/tests/hazard_unit_tb.cpp)): forwarding priority, `x0`, load-use stalls on `rs1` and `rs2`, and flushes on taken and untaken branches.
- **CPU tests:** these checked exact single-cycle timing, so they now check the order of the results instead.

```cpp
// lw result used straight away (1 cycle stall)
TEST_F(PipelineTestbench, LoadUseStall) {
    loadProgram({
        0x00700293,  // addi t0, zero, 7
        0x00502023,  // sw   t0, 0(zero)
        0x00002303,  // lw   t1, 0(zero)
        0x00630533,  // add  a0, t1, t1
        0x0000006f,  // j    .
    });
    WAVE_EXPECT_EQ(top->a0, 14);
}
```

### 4.2 Programs

| Test | Result |
|---|---|
| Self-checking programs covering all 37 instructions | Pass |
| F1 lights | Lights turn on in order, then off after a random delay |
| PDF program | Correct result, `0x3C03` |
| Benchmark | Ends with `a0 = 0xFFFF` |

### 4.3 Cycle count: model against the board

The CPI depends on how often a program hits each hazard, so we measured this for our benchmark instead of relying on typical values. We wrote a small instruction-set simulator ([`hazard_count.c`](analysis/hazard_count.c)) that runs the benchmark one instruction at a time and checks whether each instruction needs a result from one of the two before it. It ran exactly 99,978,338 instructions, the same as the single-cycle CPU's cycle count on the board, so we knew it was running the program correctly.

| Hazard | Count | Per instruction | Typical value |
|---|---|---|---|
| Taken branch or jump | 17,974,747 | 18.0% | 13% |
| Load used by the next instruction | 10,036,880 | 10.0% | 5% |
| ALU result used by the next instruction | 16,862,050 | 16.9% | 30% |
| ALU result used two instructions later | 15,415,310 | 15.4% | 15% |
| Load used two instructions later | 9,183,733 | 9.2% | 3% |

Our benchmark has more branches and loads than a typical program, because it sorts arrays and calls functions inside loops.

In our pipeline, each taken branch or jump costs 2 cycles and each load-use costs 1. Our hazard unit also stalls 286,639 extra times. It compares the `rs1` and `rs2` fields even when an instruction doesn't use them (the `rs2` field of an `addi` is part of its immediate, for example). That gives 10,323,519 load-use stalls in total:

`cycles = 99,978,338 + 2 × 17,974,747 + 10,323,519 = 146,251,351`

The board measured **146,251,353** cycles. The 2 extra cycles come from the timer starting and stopping. With the measured hazard rates, our CPI model is exact: **CPI = 1.463**.

---

## 5. Future Improvements

### 5.1 Register load data after formatting

The fix is the other option from section 1: give the RAM its address one stage earlier, from the ALU at the end of execute. The RAM's data then comes out during the memory stage, gets byte-selected and extended there, and the M/W register saves the finished value. Forwarding starts from a register again, so no path crosses two stages.

![Built design against the future design](media/pipeline_built_vs_future.png)
*Figure 4. Top: what we built. Bottom: the RAM gets its address one stage earlier. Coral marks the slowest path.*

| | Built | Future |
|---|---|---|
| RAM gets its address | In memory, from the E/M register | At the end of execute, from the ALU |
| Byte select and extend | Writeback | Memory |
| Load-use stall | 1 cycle | 1 cycle |
| Taken branch or jump | 2 cycles | 2 cycles |
| Slowest path (model) | 12.1 ns | 8.2 ns |

---

## 6. References

1. S. R. Kunkel and J. E. Smith, "Optimal Pipelining in Supercomputers," *Proc. 13th Annual International Symposium on Computer Architecture (ISCA)*, Tokyo, June 1986, pp. 404–411. [doi:10.1145/17356.17403](https://doi.org/10.1145/17356.17403) ([PDF](https://people.engr.tamu.edu/djimenez/taco/utsa-www/cs5513-fall07/reader/kunkel-optimal.pdf))
2. S. L. Harris and D. Harris, *Digital Design and Computer Architecture: RISC-V Edition*, Morgan Kaufmann, 2021. Section 3.5 (timing of sequential logic) and section 7.5 (pipelined processor).
3. J. L. Hennessy and D. A. Patterson, *Computer Architecture: A Quantitative Approach*, Morgan Kaufmann. The textbook that pointed us to [1].
