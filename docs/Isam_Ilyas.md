# Personal Statement: Isam Ilyas

## Table of Contents

- [1. Overview](#1-overview)
- [2. Single-Cycle CPU](#2-single-cycle-cpu)
  - [2.1 Control Unit](#21-control-unit)
  - [2.2 Immediates and Instruction Memory](#22-immediates-and-instruction-memory)
  - [2.3 Loads, Stores and the Top Level](#23-loads-stores-and-the-top-level)
  - [2.4 Control Unit Testbench](#24-control-unit-testbench)
  - [2.5 Refactoring the Single-Cycle CPU](#25-refactoring-the-single-cycle-cpu)
- [3. Pipelined CPU](#3-pipelined-cpu)
  - [3.1 Pipeline Registers](#31-pipeline-registers)
  - [3.2 Pipelined Datapath](#32-pipelined-datapath)
  - [3.3 Pipeline Testbench](#33-pipeline-testbench)
- [4. Timing Analysis and Pipeline Depth](#4-timing-analysis-and-pipeline-depth)
  - [4.1 Getting the CPU into Vivado](#41-getting-the-cpu-into-vivado)
  - [4.2 Reading the Timing Report](#42-reading-the-timing-report)
  - [4.3 Choosing the Depth with Kunkel and Smith](#43-choosing-the-depth-with-kunkel-and-smith)
  - [4.4 Checking the Model Against the Board](#44-checking-the-model-against-the-board)
- [5. Instruction Cache](#5-instruction-cache)
  - [5.1 Why Set-Associative](#51-why-set-associative)
  - [5.2 Splitting the Address](#52-splitting-the-address)
  - [5.3 Hits and Misses](#53-hits-and-misses)
  - [5.4 Choosing What to Evict: Tree Pseudo-LRU](#54-choosing-what-to-evict-tree-pseudo-lru)
  - [5.5 Fitting It into the Pipeline](#55-fitting-it-into-the-pipeline)
  - [5.6 Testing the Cache](#56-testing-the-cache)
- [6. Running the Repository](#6-running-the-repository)
- [7. Mistakes Made](#7-mistakes-made)
- [8. Reflections](#8-reflections)
- [9. AI Usage Declaration](#9-ai-usage-declaration)
- [10. References](#10-references)

---

## 1. Overview

I set up our team's repository, wrote the control unit, sign extension, memories and top level of the single-cycle CPU, built the pipeline registers and the pipelined datapath, and added an instruction cache. The part I spent the most time on was working out how deep our pipeline should be. I measured our CPU's timing in Vivado and used it with the method from Kunkel and Smith's *Optimal Pipelining in Supercomputers* [1]. Then I checked the model against what we measured on the board.

| Area | What I did | Main commits |
|---|---|---|
| Single-cycle CPU | Control unit, sign extension, instruction memory, loads and stores, `lui` and `auipc`, the top-level datapath, the control unit testbench, refactor of complete CPU, [singe-cycle write-up](<Single Cycle.md>) | [`1008d86`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/1008d865b20f940ed9a95d4067699008d5b7bf78), [`6d59e89`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/6d59e89ea3c05674073ad5111c50f537ef46e096), [`10257aa`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/10257aad04b3ca8c10f4e8d7acfaa340e8c3e122), [`09ff7c7`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/09ff7c7f10241d3c42045da16c127da0cc50d9dd), [`cdd7211`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/cdd72119d6b0c567ae9b44dab73fa795b710b688) |
| Pipelined CPU | The four pipeline registers, the pipelined datapath, the pipeline testbench | [`1ebcaeb`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/1ebcaebde363fe8405bd060dc43c9f1232d23bbe), [`c1ef72b`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c1ef72b18b62da9efd726815a7bb64f965af5b8c), [`1a74d94`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/1a74d948aba98c65815457f2af91274382978623) |
| Timing analysis | Vivado bring-up of the single-cycle CPU, pipeline depth model, hazard counting, [pipelining write-up](Pipelining.md) | - |
| Instruction cache | N-way set-associative cache with tree pseudo-LRU, its testbench, stalls in the hazard unit | [`2881a80`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2881a80821dbe741ec3e9856f2a3a50bee5d86df) |
| Repository | Set-up, conventions, merging pull requests | [`4dadaaa`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4dadaaae71503996a8ca9a14f207f7d34a0b57c1), [`856099b`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/856099bfc8d2c94a7776529fa277bdc385ac5bb7) |

---

## 2. Single-Cycle CPU

My part of Lab 4 was task 3: the control unit, the sign extension unit and the instruction memory ([`1008d86`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/1008d865b20f940ed9a95d4067699008d5b7bf78)). When we moved on to the full RV32I instruction set, I kept growing the same modules.

### 2.1 Control Unit

The control unit is one `always_comb` block. It starts by setting every output to a safe value (no register write, no memory write, PC + 4), then each opcode only changes what it needs. This keeps each case short and means an instruction I haven't handled can't write anything by accident.

The PC has three sources, so I gave it a 2-bit `pc_ctrl`: `00` for PC + 4, `01` for PC + immediate (taken branches and `jal`), and `10` for the ALU result with bit 0 cleared (`jalr`). `funct3` has two values (`010` and `011`) that aren't real branches, so they never move the PC ([control_unit.sv L165–168](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/rtl/control_unit.sv#L165-L168)):

```verilog
BRANCH: begin
    imm_src = 3'b001;
    // 010 and 011 are undefined branches which is why we check against them
    if (branch_taken && funct3 != 3'b010 && funct3 != 3'b011) pc_ctrl = PC_BRANCH;
```

For `lui` and `auipc` I widened `result_src` to 3 bits, so the value written back can also be the immediate itself (`011`) or PC + immediate (`100`) ([`10257aa`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/10257aad04b3ca8c10f4e8d7acfaa340e8c3e122)).

### 2.2 Immediates and Instruction Memory

Each RISC-V format scatters its immediate across different bits, and B and J immediates don't even store bit 0, because instructions sit on even addresses. `sign_extend.sv` rebuilds all five formats from `instr[31:7]` and copies bit 31 into the upper bits ([sign_extend.sv](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/rtl/sign_extend.sv#L6-L16)).

The instruction memory is a byte array loaded from `program.hex`. It returns the four bytes at the PC as one little-endian word, and the PC starts at `0xBFC00000`, as in the brief's memory map.

### 2.3 Loads, Stores and the Top Level

I started with `lw` and `sw` for the Lab 4 extension ([`9a77799`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/9a77799fd6e880665246b9826c03c2b03989f016), [`dac4dfd`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/dac4dfd01b6849153e2ca9b226e5170715249231)), then added the byte and half-word versions ([`6d59e89`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/6d59e89ea3c05674073ad5111c50f537ef46e096)). The control unit passes `funct3` straight through as `data_ctrl`, so the memory knows how many bytes to use and whether to sign-extend.

Then I wrote the top-level module that wires the whole CPU together ([`cdd7211`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/cdd72119d6b0c567ae9b44dab73fa795b710b688)), as part of the rewrite in section 2.5.

### 2.4 Control Unit Testbench

I wrote the control unit testbench with nine cases, one per instruction group ([`09ff7c7`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/09ff7c7f10241d3c42045da16c127da0cc50d9dd)). For branches, I give the same instruction twice and only change `branch_taken`, so the test checks the PC select logic on its own, without depending on the register values ([control_unit_tb.cpp L85–100](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/09ff7c7f10241d3c42045da16c127da0cc50d9dd/tb/tests/control_unit_tb.cpp#L85-L100)):

```cpp
// beq x1, x2, 8 (taken)
top->branch_taken = 1;
loadInstr(0x00208463);
...
WAVE_EXPECT_EQ(top->pc_src, 1);

// beq x1, x2, 8 (not taken)
top->branch_taken = 0;
loadInstr(0x00208463);
WAVE_EXPECT_EQ(top->pc_src, 0);
```

### 2.5 Refactoring the Single-Cycle CPU

**What broke.** On 23 November I merged three pull requests into `main` within about twenty minutes: Yusen's U-type instructions and full ALU (#1), Arjun's control unit (#2) and my loads and stores (#3). All three had changed the control unit, and the merged version didn't compile. Verilator stopped on six errors, because some of the decoder conditions used `=` instead of `==` (for example `opcode=ALU_I`). Phalgun fixed those the same afternoon ([`1fa4a04`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/1fa4a04999ebc8d1e1f003e1edef9b4589d42bc0)).

That got it compiling again, but the CPU was now three people's code stitched together. Each branch named things differently, some opcodes and ALU codes were raw numbers while others had names, and the datapath was still split up the way Lab 4 had it. So over the next two days I rewrote the single-cycle CPU module by module.

| After the merge | After my rewrite |
|---|---|
| `alu_top.sv` held the register file, ALU, result mux and branch check | `reg_file.sv`, `alu.sv` and `branch_unit.sv` as separate modules, with the result mux in `top.sv` |
| `pc_top.sv` wrapped a separate `pc_reg.sv` | One `pc.sv` |
| Two signals, `pc_src` and `jalr`, steered the PC | One 2-bit `pc_ctrl` |
| The branch check used `funct3` inside `alu_top.sv` | The control unit sends `branch_ctrl` to the branch unit |
| A mix of raw numbers and names for opcodes and ALU codes | Named `localparam`s throughout |
| A top level made of smaller top levels | One flat `top.sv`, split into FETCH, DECODE, EXECUTE, MEMORY and WRITEBACK sections |

Merging the two PC signals into `pc_ctrl` meant `pc.sv` only has to pick one of three addresses ([pc.sv L13–31](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/cd467a7611457efc0358bee6327f02aab98a05a7/rtl/pc.sv#L13-L31)):

```verilog
assign pc_increment = pc + WIDTH'(4);
assign pc_branch = pc + immediate;
assign pc_jump = {alu_result[WIDTH-1:1], 1'b0};  // RISC-V enforces bit 0 to be 0
...
case (pc_ctrl)
    2'b00:   pc <= pc_increment;
    2'b01:   pc <= pc_branch;
    2'b10:   pc <= pc_jump;
    default: pc <= pc_increment;
endcase
```

I also deleted the testbenches for the modules that no longer existed (`alu_top`, `pc_reg` and `pc_top`) and rewrote the control unit testbench to match the new signals. In total the rewrite touched 16 files, adding 726 lines and removing 580 ([`0605076`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/06050766e0ac87384a077d3f35cf3d7c1bea622c), [`c23ece7`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c23ece74b757d4210d0e120c9ba2aaf69757e63b), [`8f24eaa`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/8f24eaa8b2aa0261e7a39c3aacd2f63e23a85b88), [`cdd7211`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/cdd72119d6b0c567ae9b44dab73fa795b710b688)).

**It broke again on the way.** I pushed each step straight to `main`, and not every step built:

- After [`c23ece7`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c23ece74b757d4210d0e120c9ba2aaf69757e63b), the branch unit no longer took `funct3`, but `alu_top.sv` still passed it in.
- In [`8f24eaa`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/8f24eaa8b2aa0261e7a39c3aacd2f63e23a85b88), I deleted the old modules before the new `top.sv` was ready, leaving a `// TODO: redo` placeholder.
- At one point I removed the `x0` check from the register file, so `x0` could be written. I reverted it twenty minutes later ([`06164eb`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/06164eb2f9dcabe77794d0026f6f672606950414)), because `x0` must always read 0.

So `main` didn't build for about a day and a half, until the new `top.sv` went in ([`cdd7211`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/cdd72119d6b0c567ae9b44dab73fa795b710b688)). Wiring it up also turned up the three bugs in section 7.

The result was worth it. Everyone built on the same structure from then on, and the pipelined datapath in section 3 started from this `top.sv`. If I did it again, I would do the rewrite on its own branch and merge it once it built. I would also merge pull requests one at a time and build after each one, so a broken merge shows up straight away instead of three at once.

---

## 3. Pipelined CPU

### 3.1 Pipeline Registers

I split the datapath with four registers: fetch/decode, decode/execute, execute/memory and memory/writeback ([`1ebcaeb`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/1ebcaebde363fe8405bd060dc43c9f1232d23bbe), [`1b5eda7`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/1b5eda7dbb0dfd3bf52147c826705452d3d593b6), [`5f15905`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/5f15905f6879c7c1de95d5eb53ec3350aa0cbef6), [`170d676`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/170d67635819726b1e9706a2f877dbf1f32cc12b)). Each one carries the control signals an instruction still needs further down the pipeline, along with its data. The F/D register has an enable for stalls and a clear for flushes. The D/E register has a clear, which turns the instruction entering execute into a bubble.

### 3.2 Pipelined Datapath

Then I rewrote `top.sv` around those registers ([`c1ef72b`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c1ef72b18b62da9efd726815a7bb64f965af5b8c), [`6c950ac`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/6c950ac90620d11cb0da647145d615d713c902e8)). Yusen wrote the hazard unit, and I added comments to it and connected it to the datapath ([`2f9a813`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2f9a813ce29aaa81f8fad42f6741a76bddcc1b35)).

Two details took some thought:

- **Bypass in decode.** Our register file writes on the rising edge, unlike the textbook one, which writes on the falling edge [2]. An instruction reading a register in decode would get the old value while writeback writes the new one, so decode picks `result_w` directly when the registers match.
- **Results from execute.** The results of `jal`, `jalr`, `lui` and `auipc` don't come from the ALU, so I pick them in execute (`ex_result_e`). That way they can be forwarded from the memory stage like any ALU result.

```verilog
assign rd1_d = (reg_write_w && rd_w != 0 && rd_w == rs1_d) ? result_w : rf_rd1_d;
assign rd2_d = (reg_write_w && rd_w != 0 && rd_w == rs2_d) ? result_w : rf_rd2_d;
```

*Decode bypass ([top.sv L104–105](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/6c950ac90620d11cb0da647145d615d713c902e8/rtl/top.sv#L104-L105)).*

Yusen later moved the data memory into block RAM for the FPGA, so that the RAM's own output register became the memory/writeback register. The [pipelining write-up](pipelining.md#where-the-memory-register-goes) explains why we went that way and what it costs.

### 3.3 Pipeline Testbench

I wrote four short programs, each aimed at one hazard: forwarding from the memory stage, a register written in writeback and read in decode on the same cycle, a load-use stall, and a taken branch that must flush the two instructions behind it ([`1a74d94`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/1a74d948aba98c65815457f2af91274382978623)). In the branch test, the two flushed instructions each add 100 to `a0`, so if either one slips through, the result is 102 or 202 instead of 2.

---

## 4. Timing Analysis and Pipeline Depth

Before pipelining, I wanted to know how many stages we should use, rather than just copying the textbook's five. Our textbook [3] pointed to Kunkel and Smith [1]. They simulated a CRAY-1S running the Livermore Loops and found that "eight to ten gate levels per pipeline segment" gave the best performance. Their method splits a stage's clock period into **propagation delay** (the useful work), **data skew** and **clock skew**. Only the first shrinks when you add stages. I applied the same idea with real numbers from our own CPU.

### 4.1 Getting the CPU into Vivado

This was my first time using Vivado. I wrote a small wrapper for the board (`sysclk` at 125 MHz, two buttons for reset and the trigger, and the low 4 bits of `a0` on the LEDs) and a constraints file. The first implementation was a shock:

![Design runs after the first implementation](media/single_cycle_first_run.png)

*Figure 1. Worst negative slack of −12.6 ns at 125 MHz and no block RAM (middle columns removed). Vivado cuts off the LUT count, which was 25,877.*

The memories I had written read a word as four separately addressed bytes. FPGA RAMs only have one or two ports, so Vivado built them out of flip-flops and huge multiplexer trees instead (section 7.1). The fix was to rewrite the data memory as four byte lanes that share one word address:

```verilog
assign word_data = {lane3[word], lane2[word], lane1[word], lane0[word]};
```

Stores use a byte enable, so `sb` writes one lane and `sh` writes two. The LUT count dropped from 25,877 to 1,718, Vivado mapped the memory into 64 LUT RAMs, and the worst slack improved to −7.823 ns. Over 200,000 random reads and writes in Verilator, the new memory matched the old one every time.

### 4.2 Reading the Timing Report

All of the 10 slowest paths start at the same bit of the PC and end in the register file:

![The 10 slowest paths](media/single_cycle_top10_paths.png)

*Figure 2. The 10 slowest setup paths. Each passes through 17 levels of logic, and three quarters of the delay is routing.*

Path 1 goes through every block in the CPU. I split its rows by the block they belong to, giving each wire to the block it feeds:

![Path 1 split into blocks](media/single_cycle_path1_blocks.png)

*Figure 3. Path 1, from `pc_reg[5]` to `reg_array_reg[7][10]`, split into blocks. The propagation delay is 15.127 ns.*

The other end of the path gives the overhead terms:

![Destination clock path](media/single_cycle_path1_clock.png)

*Figure 4. The destination clock path: clock pessimism, clock uncertainty and the setup time.*

| Term | Value | How it maps to the paper |
|---|---|---|
| Clock-to-Q | 0.518 ns | Latch overhead, which their Earle latches hid by building the latch into the logic |
| Setup | 0.081 ns | Latch overhead |
| Clock skew | 0.064 ns | Clock skew |
| Jitter | 0.035 ns | Counted with clock skew: the edge isn't exactly where it should be |
| Data skew | 0 ns | Turns into a hold check on an FPGA, which passes (+0.323 ns) |

So every stage costs 0.698 ns of overhead, and the single-cycle clock period is 15.127 + 0.698 = 15.825 ns. That matches Vivado's 15.823 ns, so the method works on our FPGA.

### 4.3 Choosing the Depth with Kunkel and Smith

I wrote a script that tries every way of cutting Path 1 into 1 to 15 stages. For each split it takes the slowest stage plus 0.698 ns as the clock period. Then it works out the CPI from how often a taken branch has to be flushed or an instruction has to wait for a result, and multiplies the two to get the time per instruction.

With typical hazard rates, anything from 4 to 10 stages came within 5% of the best. Four was the best, because in a five-stage design execute (5.5 ns) is still the slowest stage, so the extra stage only adds a cycle to every taken branch. We chose five anyway: it is the standard design, it is easier to debug one stage at a time, and it leaves room for branch prediction.

### 4.4 Checking the Model Against the Board

Yusen measured our pipelined CPU at 66.7 MHz with a CPI of 1.46 on the benchmark. My model had said 161 MHz with a CPI of 1.31, so both halves were off. I went back to find out why.

**The CPI.** My hazard rates were typical values, not our program's. I wrote a small instruction-set simulator that runs the benchmark and counts every hazard. It ran exactly 99,978,338 instructions, the same as the single-cycle CPU's cycle count on the board, which told me it was right. The benchmark turned out to have 18% taken branches and jumps and 10% load-use, against the 13% and 5% I had assumed. With those counts, the model gives:

`99,978,338 + 2 × 17,974,747 taken branches and jumps + 10,323,519 load-use stalls = 146,251,351 cycles`

The board measured **146,251,353**. The CPI side of the model was right all along. It just needed real inputs.

![Time per instruction against the number of stages](media/pipeline_depth.png)

*Figure 5. The depth sweep again, with the benchmark's hazard rates. Deep pipelines lose more, and only 4 to 7 stages stay within 5% of the best.*

**The clock.** The depth model only decides where the registers go, and it assumes every forwarded value starts at a register. In our design, a load's data leaves the RAM's output register, gets byte-selected, extended and muxed in writeback, then goes through forwarding into the branch compare, and a taken branch flushes two registers, all in one cycle. That is two stages' worth of work. The single-cycle CPU has no flush logic, so my first model didn't include it either. When I built that path from the same Path 1 pieces, plus the block RAM's clock-to-out from its datasheet [4], the model gave 12.1 ns (82 MHz). The board's 14.7 ns (68 MHz) is 21% slower, which I put down to the larger memory's longer wires and the flush's real fan-out.

![Built design against the future design](media/pipeline_built_vs_future.png)

*Figure 6. Top: the slowest path in our design. Bottom: giving the RAM its address one stage earlier, so forwarding starts from a register again.*

The bottom design keeps the same stalls but shortens the path to about 8.2 ns in the model. If the model is as optimistic as it was for our design, that is still about 100 MHz, and the benchmark would drop from 2.194 s to about 1.4 s.

---

## 5. Instruction Cache

Arjun and Phalgun built the data cache, so I took the instruction cache ([`2881a80`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2881a80821dbe741ec3e9856f2a3a50bee5d86df)). I had never written a cache before, so I kept it read-only and made its size a set of parameters, like the data cache.

### 5.1 Why Set-Associative

A direct-mapped cache has exactly one place for each line. Two pieces of code that map to the same place, such as a loop and a function it calls, keep evicting each other, and every call becomes a miss. A set-associative cache gives each set several ways, so both can stay in the cache at once.

I made the number of ways a parameter (`WAYS`, 4 by default). With `WAYS = 1` the replacement tree has no nodes and the victim is always way 0, so the same code also builds a direct-mapped cache. The instruction memory is never written, so the cache needs no write policy and no dirty bits. A line is either valid or it isn't.

### 5.2 Splitting the Address

With the default parameters, the cache splits the 32-bit PC like this:

| Bits | Field | Use |
|---|---|---|
| 31–6 | Tag (26 bits) | Checks that the line in the cache is the one we want |
| 5–4 | Set (2 bits) | Picks one of the 4 sets |
| 3–2 | Word (2 bits) | Picks one of the 4 instructions in the line |
| 1–0 | Byte (2 bits) | Always `00`, because instructions are word-aligned |

So it holds 4 sets × 4 ways × 4 instructions = 64 instructions (256 bytes). Each way stores one line as a packed struct ([instruction_cache.sv L32–38](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2881a80821dbe741ec3e9856f2a3a50bee5d86df/rtl/instruction_cache.sv#L32-L38)):

```verilog
typedef struct packed {
    logic valid;
    logic [TAG_LENGTH-1 : 0] tag;
    logic [BLOCK_SIZE-1 : 0][DATA_WIDTH-1 : 0] data;
} cache_line;

cache_line cache[SETS_NUM][WAYS];  // A set of ways
```

All the field widths come from the parameters, so changing `SET_LENGTH` or `BLOCK_OFFSET_LENGTH` resizes everything else.

### 5.3 Hits and Misses

**Hit.** Every way in the set compares its tag with the address at the same time. The `for` loop unrolls into `WAYS` comparators, not a sequence of checks. If one matches and is valid, `out` takes the right word from that way in the same cycle, so a hit costs nothing.

**Miss.** The cache raises `stall` and fetches the whole line:

| Cycle | What happens | `stall` |
|---|---|---|
| 1 | No tag matches. The cache sends the start address of the line (`a`) to the instruction memory | 1 |
| 2 | `memory_ready` is high. The whole line is written into the victim way, and the replacement tree is updated | 1 |
| 3 | The fetch now hits, and `out` is the instruction | 0 |

I added a `rd_block` output to the instruction memory that returns all four words of a line at once, so a fill is one write instead of four. The next three instructions in the line are then already in the cache, which is where most of the hits come from in straight-line code.

### 5.4 Choosing What to Evict: Tree Pseudo-LRU

When a set is full, the cache has to pick a way to throw out. The best choice is the least recently used (LRU) way, but true LRU has to remember the full order of the ways. There are 4! = 24 possible orders for 4 ways, which needs at least 5 bits per set, and 8! = 40,320 orders for 8 ways, which needs 16. Updating that order on every access is also awkward in hardware.

A tree pseudo-LRU needs only `WAYS − 1` bits per set (3 for 4 ways, 7 for 8). Each bit sits at a node of a binary tree and points towards the half that was used less recently: 0 for left, 1 for right. It doesn't always pick the true LRU way, but it never picks the most recently used one, and updating it only touches the bits on one path.

I stored the tree as an array, `plru[set]`. Node 1 is the root, node `n` has children `2n` and `2n + 1`, and the leaves `WAYS` to `2·WAYS − 1` are the ways. `tree[0]` is never used. The figure uses 8 ways to show a deeper tree, but the same code works for any power of two.

![Tree pseudo-LRU: finding the victim, then updating after a hit](media/icache_plru.png)

*Figure 7. Top: following the bits from the root (1 → 3 → 6 → 13) picks way 5. Bottom: after way 5 is used, every bit on its path flips to point away from it, so the next victim is way 1, on the other side of the tree.*

**Finding the victim** walks down from the root, taking the left child on a 0 and the right child on a 1, until it reaches a leaf. Subtracting `WAYS` turns the leaf number into a way number.

**Updating** walks back up from the way that was just used. At each step, `node[0]` says whether we came from a left child (0) or a right child (1), and the parent bit is set to the opposite, so it points away from the way we just used ([instruction_cache.sv L66–87](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2881a80821dbe741ec3e9856f2a3a50bee5d86df/rtl/instruction_cache.sv#L66-L87)):

```verilog
// Find victim algorithm
function automatic logic [WAY_BITS-1:0] plru_get_victim(input logic [WAYS-1:0] tree);
    int node = 1;  // Root

    while (node < WAYS) begin
        node = 2 * node + tree[node];  // bit 0 -> left (2n), bit 1 -> right (2n+1)
    end

    return node - WAYS;  // turn the leaf number into a way number
endfunction

// Update algorithm
function automatic logic [WAYS-1:0] plru_update(input logic [WAYS-1:0] tree, input logic [WAY_BITS-1:0] way);
    int node = WAYS + way;

    while (node > 1) begin
        tree[node/2] = ~node[0];  // Inverse of its parent
        node = node / 2;
    end

    return tree;
endfunction
```

Both loops have a fixed number of steps (`log2(WAYS)`), so synthesis unrolls them into plain logic. Two more details:

- **Empty ways first.** Before the tree is used, the cache checks the valid bits and fills the lowest-numbered empty way. The tree only decides once the set is full.
- **Every hit updates the tree,** not just fills. A loop that keeps running keeps pointing the tree away from its own line, so it doesn't get evicted.

### 5.5 Fitting It into the Pipeline

The cache sits between the PC and the F/D register: `pc_f` goes in as the address and `instr_f` comes out. While it is fetching a line, the hazard unit holds the PC and sends a bubble into decode, so no stale instruction goes down the pipeline ([hazard_unit.sv L39–45](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2881a80821dbe741ec3e9856f2a3a50bee5d86df/rtl/hazard_unit.sv#L39-L45)):

```verilog
assign StallF  = lwStall | (ICacheStall & ~PCSrcE);
assign FlushD  = PCSrcE | (ICacheStall & ~lwStall);
```

The two extra conditions handle collisions with other hazards:

- **A taken branch wins over a miss.** If a branch in execute is redirecting the PC (`PCSrcE`), the PC has to move to the target even while the cache is missing. Otherwise the CPU would keep fetching down the wrong path.
- **A load-use stall wins over the bubble.** If decode is already being held for a load (`lwStall`), clearing it would throw away the instruction that is waiting.

### 5.6 Testing the Cache

The testbench fakes the instruction memory: each word it returns is its own address. That makes every check simple, because a correct fetch always gives `out` equal to the address ([instruction_cache_tb.cpp](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2881a80821dbe741ec3e9856f2a3a50bee5d86df/tb/tests/instruction_cache_tb.cpp)).

| Test | What it checks |
|---|---|
| `MissThenHit` | The first fetch stalls for two cycles, then hits with the right instruction |
| `WholeLine` | One miss brings in all four instructions of the line, so the next three fetches hit |
| `FourWays` | Four lines that map to the same set all fit, one in each way |
| `PlruEvicts` | A fifth line in that set evicts the least recently used line, and the most recent one stays |

The cache is part of the final combined CPU on `main`.

---

## 6. Running the Repository

I created our repository from the Lab 4 starter files ([`4dadaaa`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4dadaaae71503996a8ca9a14f207f7d34a0b57c1)) and merged our pull requests (#1, #2, #3, #9 and #10). We agreed to use conventional commit messages (`feat:`, `fix:`, `refactor:`) and tracked our tasks on Trello. Some of our files had Windows line endings, so they showed up as changed when nothing had. I added a `.gitattributes` file and normalised everything to LF ([`856099b`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/856099bfc8d2c94a7776529fa277bdc385ac5bb7)).

---

## 7. Mistakes Made

### 7.1 Writing Memories the FPGA Couldn't Build

Our memories passed every simulation, so I assumed they were fine. They read a word as `ram[a+3]`, `ram[a+2]`, `ram[a+1]` and `ram[a]`, which is four separate read ports, each with its own adder. Verilator doesn't care, but an FPGA RAM has at most two ports. Vivado built 4,096 flip-flops and a multiplexer tree for every port instead, which used half the chip's LUTs (Figure 1). Now, when I write a memory, I check it matches what the FPGA's RAM can actually do: one address per port, a whole word at a time.

### 7.2 Trusting My First Model's Inputs

My first depth model said 161 MHz, and I trusted that number more than I should have. It had two weak points, and I had listed both as caveats without checking either. The hazard rates were typical values rather than our program's, and the model only knew about the logic in the single-cycle CPU, so it missed the flush path a pipeline adds. Measuring the hazards fixed the CPI exactly, and modelling our real memory stage brought the clock to within 21% (section 4.4). Next time I'll measure the inputs first and model the design we actually build.

---

## 8. Reflections

I'm happy with what we built. We ended up with four working CPUs on a real board, and I understand much better why each one runs at the speed it does.

The thing that surprised me most was the timing report. I expected the logic to be the slow part, but three quarters of Path 1 was routing. That changed how I think about FPGA design: a shorter path on paper doesn't help much if its wires have to cross the chip.

Kunkel and Smith's paper was written for 1980s supercomputers, and I wasn't sure it would apply to an FPGA. The split into propagation delay, data skew and clock skew still worked, as long as I took the numbers from our own timing report rather than from gate counts. What made the analysis trustworthy in the end was checking it against the board. The cycle count matching to within 2 cycles out of 146 million was the most satisfying result of the project for me.

If I did it again, I would build the hazard counter first, before choosing the depth, and model the pipeline from its RTL rather than from the single-cycle CPU. The next step I'd like to try is the design in Figure 6: giving the RAM its address one stage earlier, then rebuilding in Vivado to see whether the clock really reaches about 100 MHz.

---

## 9. AI Usage Declaration

I used Claude (Anthropic) throughout the project as a tutor and to speed up repetitive work.

- **Learning.** I used it to understand Vivado, timing reports, block RAM, read Zynq-7000 SoC Data Sheet, and to work out why our measured clock was slower than my model. It suggested representing PLRU with an array instead of my initial idea of a recursive struct.
- **Code.** It coded the `analysis/` files for me which were used in finding the optimum pipeline depth. It wrote the constraints file for when I was synthesising on Vivado. It suggested good testbench practises to follow when writing my testbenches, speeding up that process for me. It helped me interpret GTKWave at moments I was stuck.
- **Writing.** It helped draft and edit this statement and the team's pipelining and single-cycle write-ups, and prepared the figures.

---

## 10. References

**Selected contributions in the Team 12 repository**

- [Control unit, sign extension and instruction memory (`1008d86`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/1008d865b20f940ed9a95d4067699008d5b7bf78)
- [Loads, stores and the control unit testbench (`6d59e89`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/6d59e89ea3c05674073ad5111c50f537ef46e096)
- [`lui` and `auipc` (`10257aa`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/10257aad04b3ca8c10f4e8d7acfaa340e8c3e122)
- [Control unit testbench (`09ff7c7`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/09ff7c7f10241d3c42045da16c127da0cc50d9dd)
- [Fixes: register file parameter, `jal` target, ALU shift amount (`c58ee9d`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c58ee9d0dea52b9a1ecbf6babe2ec26a9f2c0947)
- [Single-cycle top level (`cdd7211`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/cdd72119d6b0c567ae9b44dab73fa795b710b688)
- [Pipelined datapath (`c1ef72b`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c1ef72b18b62da9efd726815a7bb64f965af5b8c) and [pipeline testbench (`1a74d94`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/1a74d948aba98c65815457f2af91274382978623)
- [Instruction cache (`2881a80`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2881a80821dbe741ec3e9856f2a3a50bee5d86df)

**Technical references**

1. S. R. Kunkel and J. E. Smith, "Optimal Pipelining in Supercomputers," *Proc. 13th Annual International Symposium on Computer Architecture (ISCA)*, Tokyo, June 1986, pp. 404–411. [doi:10.1145/17356.17403](https://doi.org/10.1145/17356.17403) ([PDF](https://people.engr.tamu.edu/djimenez/taco/utsa-www/cs5513-fall07/reader/kunkel-optimal.pdf))
2. S. L. Harris and D. Harris, *Digital Design and Computer Architecture: RISC-V Edition*, Morgan Kaufmann, 2021. Sections 3.5 (timing of sequential logic) and 7.5 (pipelined processor).
3. J. L. Hennessy and D. A. Patterson, *Computer Architecture: A Quantitative Approach*, Morgan Kaufmann.
4. AMD, *Zynq-7000 SoC Data Sheet: DC and AC Switching Characteristics* (DS187), v1.21, Table 65. [Link](https://docs.amd.com/v/u/en-US/ds187-XC7Z010-XC7Z020-Data-Sheet)