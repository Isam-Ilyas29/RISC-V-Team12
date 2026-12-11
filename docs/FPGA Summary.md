# RV32I CPU on the PYNQ-Z1

## Table of Contents
- [1. Overview](#1-overview)
- [2. Implementation](#2-implementation)
- [3. Schematic](#3-schematic)
- [4. Testing & Verification](#4-testing--verification)

---

## 1. Overview

We built four versions of an RV32I CPU for the PYNQ-Z1 FPGA board and compared their speed using one benchmark program. All four support the 37 RV32I base instructions.

| CPU | Idea |
|---|---|
| Single-cycle | Every instruction finishes in one long clock cycle |
| Pipelined | Five stages work on different instructions at once, so the clock can be much faster |
| Superscalar | Two stages, and up to two instructions can run in the same cycle |
| Superscalar with cache | The superscalar with a two-level data cache added |

The time to run a program depends on both the clock speed and the number of cycles:

```
time = cycles / clock frequency
```

The pipeline improves the clock frequency but needs extra cycles for stalls and flushes. The superscalars use fewer cycles than the pipeline but have a slower clock.

| | Single-cycle | Pipelined | Superscalar | Superscalar with cache |
|---|---|---|---|---|
| Max clock | 25.0 MHz | 66.7 MHz | 55.6 MHz | 43.5 MHz |
| Benchmark cycles | 99,978,338 | 146,251,353 | 82,612,979 | 99,520,167 |
| Benchmark time | 4.00 s | 2.194 s | **1.652 s** (at 50 MHz) | 2.29 s* |

\* Calculated from the simulated cycle count and the clock speed. The other times were measured on the board.

The superscalar is the fastest, at **2.42 times** the speed of the single-cycle CPU. Section 4.4 has the full comparison.

---

## 2. Implementation

### 2.1 Memory Map

All four CPUs use the same memory map.

| Address | Use |
|---|---|
| `0xBFC00000` | Instruction memory, 4 KiB |
| `0x00000000` | Data memory, 128 KiB (PDF samples load at `0x10000`) |
| `0x00020000` | Trigger button, read only |

### 2.2 Single-Cycle CPU

The single-cycle CPU is the starting point for the others. We made these changes to get it working on the FPGA:

| Problem | Fix |
|---|---|
| Instruction memory was only 512 bytes | Increased to 4 KiB, with an `INIT_FILE` parameter to choose the program |
| `branch_ctrl` had no default value, which created a latch | Added a default in `control_unit.sv` |
| Data memory was read asynchronously, so it could not use block RAM | Rewrote `data_mem.sv` as four byte-wide banks |
| `hazard_unit.sv` was never connected | Removed it, as there is no pipeline |

The data memory works on the **falling edge** of the clock. The address is ready by the middle of the cycle and the data is back before the next rising edge, so a load still takes one cycle. Each bank has its own row address, so misaligned accesses also take one cycle.

### 2.3 Pipelined CPU

The pipelined CPU splits the work into five stages: fetch, decode, execute, memory and writeback. The hazard unit deals with instructions that depend on each other.

| Hazard | Solution | Cost |
|---|---|---|
| Result needed before it is written back | Forward it from the memory or writeback stage | None |
| Register read in the same cycle as it is written | Bypass from writeback to decode | None |
| Load followed by an instruction that uses the value | Stall fetch and decode | 1 cycle |
| Taken branch or jump | Flush the two instructions behind it | 2 cycles |

For the FPGA, the data memory works on the rising edge. Its output register takes the place of the memory to writeback pipeline register for load data.

### 2.4 Superscalar CPU

The superscalar fetches two instructions at a time and has two stages:

1. **Issue:** fetch two instructions, decode both and decide whether they can run together.
2. **Execute:** read the registers, use the ALU and data memory, then write back.

Lane 0 can run any instruction. Lane 1 only has an ALU. Two instructions run together if:
- the second is an ALU instruction
- the second does not read the result of the first
- they do not write to the same register
- the first is not a branch or jump that is predicted taken

Otherwise, the first instruction runs alone.

**Branch prediction** is static, so the guess depends only on the instruction:

| Instruction | Prediction | Cost if correct | Cost if wrong |
|---|---|---|---|
| `jal` | Taken | None | Never wrong |
| Backward branch | Taken, as it is usually a loop | None | 1 cycle |
| Forward branch | Not taken | None | 1 cycle |
| `jalr` | Not predicted | - | Always 1 cycle |

**Loads** use a rising edge data memory, so their data arrives one cycle later. If the next instruction needs the value, it is forwarded, so there is no stall.

| File | Purpose |
|---|---|
| `superscalar.sv` | Top module: fetch, pairing, registers and memory |
| `issue_types.svh` | Types shared between the modules |
| `issue_decode.sv` | Decodes one instruction and predicts branches |
| `issue_lane.sv` | Execute unit for lane 0, checks the prediction |

### 2.5 Superscalar with Cache

This is the superscalar from section 2.4 with a data cache added. It has the same two stages, lanes, files and branch prediction. Two details change:

| | Superscalar | Superscalar with cache |
|---|---|---|
| Pairing | Any instruction with an ALU instruction | Two ALU instructions only |
| Loads | Write back one cycle later | Finish in the same cycle if the word is cached, otherwise wait one cycle |

**Cache:** `cache.sv` is used twice, as L1 and L2. Both levels are four-way with 32-bit words, pseudo-LRU replacement and write-through.

| | Sets | Size |
|---|---|---|
| L1 | 4 | 64 bytes |
| L2 | 16 | 256 bytes |

| Access | What happens | Extra cycles |
|---|---|---|
| Load, hit in L1 or L2 | Data comes from the cache | None |
| Load, miss | The CPU waits for data memory and the word is saved in the cache | 1 |
| Store | Writes to data memory and updates the cached copy | None |
| Load or store across two words | Skips the cache. A store like this also empties the cache, so no old data is left | 1 for a load, none for a store |

With this way of handling loads, the CPU would otherwise have to read data memory on the falling edge to finish a load in one cycle. That leaves only half a cycle to work out the address. With the cache, only misses wait for data memory, so it can use the rising edge and the clock can be faster.

The five-stage CPU on the main branch (`top.sv`) also uses `cache.sv`, but the pipelined results here were measured without it.

### 2.6 FPGA Wrapper

`pynq_top.sv` connects the CPU to the board.

| Part | Use |
|---|---|
| btn0 | Reset |
| btn1 | Trigger, starts the program |
| sw0 | Fast or slow clock |
| btn3, sw1 | Choose which 4 bits of `a0` are shown on the LEDs |
| LD4 | Red = reset, blue = timing, green = finished |
| LD5 | Green = fast clock, blue = slow clock |

The CPU clock comes from an MMCM and is set by one parameter in `pynq_top.sv`:

```
CPU clock = 1000 MHz / CLKOUT0_DIVIDE_F
```

A timer starts when the trigger is pressed and stops when the program finishes. It counts CPU cycles, and microseconds using a separate 100 MHz clock. On the superscalars it also counts instructions. The values are read in Vivado through a VIO core.

### 2.7 Benchmark Program

`tb/asm/benchmark.S` uses all 37 instructions. Each pass does the following:

1. Fill arrays with random numbers.
2. Sort them with an insertion sort.
3. Check that they are in order.
4. Calculate a checksum.
5. Multiply in software using function calls.
6. Use a jump table.

It runs 2,257 passes, which is about 100 million instructions. Every pass is checked against a value from a separate Python model. The program ends with `a0 = 0xFFFF` if every pass is correct, or `0x555x` if there is an error.

---

## 3. Schematic

In the CPU diagrams, solid arrows show instructions and data. Dotted arrows show control, forwarding and changes to the PC.

### 3.1 Single-Cycle CPU

```mermaid
flowchart TB
    PC[PC] --> IMEM[Instruction memory]
    IMEM -->|opcode, funct3, funct7| CU[Control unit]
    IMEM -->|rs1, rs2, rd| RF[Register file]
    IMEM -->|immediate bits| SE[Sign extend]
    RF -->|rs1 and rs2| ALU[ALU]
    SE -->|immediate| ALU
    RF -->|rs1 and rs2| BU[Branch unit]
    ALU -->|address| DMEM[Data memory]
    RF -->|store data| DMEM
    ALU -->|result| MUX[Result mux]
    DMEM -->|load data| MUX
    SE -->|immediate, for lui| MUX
    PC -->|PC + 4 or PC + immediate| MUX
    MUX -->|write back| RF
    BU -. branch taken .-> CU
    CU -. PC select .-> PC
    SE -. immediate, for branch and jal .-> PC
    ALU -. jalr target .-> PC
```

### 3.2 Pipelined CPU

The hazard unit compares register numbers to decide when to stall and forward.

```mermaid
flowchart LR
    F[Fetch] --> FD[[F/D]] --> D[Decode] --> DE[[D/E]] --> E[Execute] --> EM[[E/M]] --> M[Memory] --> MW[[M/W]] --> W[Writeback]
    M -. forward .-> E
    W -. forward .-> E
    W -. register write and bypass .-> D
    E -. branch or jump target .-> F
    E -. branch or jump taken .-> HU[Hazard unit]
    HU -. stall .-> F
    HU -. stall and flush .-> FD
    HU -. flush .-> DE
```

### 3.3 Superscalar CPU

```mermaid
flowchart TB
    subgraph ISSUE[Issue stage]
        PC[Fetch PC] --> IMEM[Instruction memory]
        IMEM -->|first| D0[Decode 0]
        IMEM -->|second| D1[Decode 1]
        D0 --> PAIR[Pairing check]
        D1 --> PAIR
    end
    D0 --> R0[[Lane 0 register]]
    D1 --> R1[[Lane 1 register]]
    PAIR -->|valid if paired| R1
    subgraph EXECUTE[Execute stage]
        READ[Register read] --> L0[Lane 0: ALU and branch unit]
        READ --> L1[Lane 1: ALU]
        L0 -->|load or store| DMEM[Data memory]
        L0 -->|result| WB[Register write]
        L1 -->|result| WB
        DMEM -->|load data, one cycle later| WB
    end
    R0 --> READ
    R1 --> READ
    DMEM -. forward load data .-> READ
    PAIR -. PC + 4 or 8 .-> PC
    D0 -. predicted target .-> PC
    L0 -. wrong prediction or jalr .-> PC
```

### 3.4 Superscalar with Cache

Loads and stores go through the two caches. A hit in either cache gives the data in the same cycle. If both miss, the whole CPU stalls for one cycle while data memory is read.

```mermaid
flowchart TB
    subgraph ISSUE[Issue stage]
        PC[Fetch PC] --> IMEM[Instruction memory]
        IMEM -->|first| D0[Decode 0]
        IMEM -->|second| D1[Decode 1]
        D0 --> PAIR[Pairing check]
        D1 --> PAIR
    end
    D0 --> R0[[Lane 0 register]]
    D1 --> R1[[Lane 1 register]]
    PAIR -->|valid if paired| R1
    subgraph EXECUTE[Execute stage]
        READ[Register read] --> L0[Lane 0: ALU and branch unit]
        READ --> L1[Lane 1: ALU]
        L0 -->|load or store| C1[L1 cache]
        C1 <-->|load miss or store| C2[L2 cache]
        C2 <-->|load miss or store| DMEM[Data memory]
        C1 -->|load data| WB[Register write]
        L0 -->|result| WB
        L1 -->|result| WB
    end
    R0 --> READ
    R1 --> READ
    PAIR -. PC + 4 or 8 .-> PC
    D0 -. predicted target .-> PC
    L0 -. wrong prediction or jalr .-> PC
    C2 -. stall one cycle on a miss .-> PC
```

### 3.5 Board

```mermaid
flowchart TB
    CLK[125 MHz clock] --> MMCM[MMCM]
    MMCM -->|CPU clock| GATE[Clock gate: fast or slow]
    GATE --> CPU[CPU]
    BTN[Buttons and switches] --> DB[Debounce]
    DB -->|sw0| GATE
    DB -->|btn0 reset, btn1 trigger| CPU
    DB -->|btn1 starts| T[Timer]
    CPU -->|a0, stops when finished| T
    MMCM -->|100 MHz| T
    CPU -->|a0| LED[LEDs]
    DB -->|btn3, sw1 choose bits| LED
    T -->|status| RGB[RGB LEDs]
    T --> VIO[VIO core] --> VIV[Vivado]
```

---

## 4. Testing & Verification

### 4.1 Testbenches

Each module has a GoogleTest testbench, run through Verilator with `bash tb/doit.sh`.

| CPU | Testbenches passed |
|---|---|
| Single-cycle | 13/13 |
| Pipelined | 15/15 |
| Superscalar | 16/16 |
| Superscalar with cache | 16/16 |

Some tests had to be changed for the pipeline. The CPU tests checked exact single-cycle timing, so they now check the order of the results instead. The control unit, PC and PDF tests used signals that no longer existed. `doit.sh` hid this by running the previous test again when a build failed, so it now reports a failed build as a failure. These fixes are on the main branch.

The superscalar with cache also has a branch prediction test. A loop of 100 trips has to finish within 205 cycles, and it takes 300 without prediction. A cache test checks hits, misses, evictions and accesses across two words. We also compared 400 random load and store programs with a separate software model, and all of them matched.

### 4.2 Program Tests

| Test | Result |
|---|---|
| Self-checking programs covering all 37 instructions | Pass on all four CPUs |
| Superscalar hazard test | Pass on both superscalars |
| F1 lights | Lights turn on in order, then turn off after a random delay |
| PDF program | Correct result, `0x3C03` |
| Benchmark | Ends with `0xFFFF` on all four CPUs |
| Benchmark broken on purpose | Fails correctly: `0x5556` for a wrong checksum, `0x5552` for a failed sort |

The F1 and PDF programs were also run on the board with the single-cycle CPU.

### 4.3 Maximum Clock Frequency

We lowered the clock divider until Vivado reported a negative worst slack (WNS), which means the design no longer meets timing.

**Single-cycle**

| Divider | Clock | WNS | Result |
|---|---|---|---|
| 100.0 | 10.0 MHz | +24.6 ns | Pass |
| 45.0 | 22.2 MHz | +2.431 ns | Pass |
| **40.0** | **25.0 MHz** | **+0.434 ns** | **Pass** |
| 39.0 | 25.6 MHz | −0.452 ns | Fail |
| 38.0 | 26.3 MHz | −0.245 ns | Fail |

The slowest path goes from instruction fetch to the data memory write enable. It has to fit in half a cycle because the memory uses the falling edge.

**Pipelined**

| Divider | Clock | WNS | Result |
|---|---|---|---|
| 20.0 | 50.0 MHz | +2.441 ns | Pass |
| 17.5 | 57.1 MHz | +1.235 ns | Pass |
| 16.0 | 62.5 MHz | +0.984 ns | Pass |
| **15.0** | **66.7 MHz** | **+0.340 ns** | **Pass** |

The slowest path goes from the data memory output, through forwarding and the branch comparison, to the flush signal. We stopped at 15.0, so the true limit may be slightly higher.

**Superscalar**

| Divider | Clock | WNS | Result |
|---|---|---|---|
| 20.0 | 50.0 MHz | +0.855 ns | Pass |
| 19.0 | 52.6 MHz | +0.866 ns | Pass |
| **18.0** | **55.6 MHz** | **+0.331 ns** | **Pass** |

We stopped at 18.0, so the true limit may be slightly higher.

**Superscalar with cache**

| Divider | Clock | WNS | Result |
|---|---|---|---|
| 20.0 | 50.0 MHz | −1.527 ns | Fail |
| 21.5 | 46.5 MHz | −1.150 ns | Fail |
| 22.0 | 45.5 MHz | −0.336 ns | Fail |
| 22.5 | 44.4 MHz | −0.564 ns | Fail |
| **23.0** | **43.5 MHz** | **+0.134 ns** | **Pass** |

In the 50 MHz build, the slowest path goes from the lane 0 registers, through the ALU and both cache lookups, and back to the registers. The slack does not improve evenly because Vivado places the design differently each time.

Before the cache was connected, the same CPU only reached 34.5 MHz (divider 29.0, WNS +0.131 ns).

### 4.4 Benchmark Results

| | Single-cycle | Pipelined | Superscalar | Superscalar with cache |
|---|---|---|---|---|
| Clock | 25.0 MHz | 66.7 MHz | 50 MHz | 43.5 MHz |
| Cycles | 99,978,338 | 146,251,353 | 82,612,979 | 99,520,167 |
| Instructions per cycle | 1.00 | 0.68 | 1.21 | 1.00 |
| Cycles with two instructions | - | - | 24.8% | 8.2% |
| Time | 4.00 s | 2.194 s | **1.652 s** | 2.29 s* |
| Speed-up | 1.00× | 1.82× | **2.42×** | 1.75× |

\* Calculated from the simulated cycle count and the clock speed. The other times were measured on the board. For the pipelined CPU and the superscalar, the cycle count matched the simulation to within 3 cycles. Those 3 come from the timer starting and stopping.

- **Pipelined:** it has the fastest clock, but stalls and flushes mean it needs 46% more cycles than the single-cycle CPU.
- **Superscalar:** this is the fastest. It needs 44% fewer cycles than the pipeline, because it can pair any instruction with an ALU instruction. It also met timing at 55.6 MHz, where we expect about 1.49 s.
- **Superscalar with cache:** it needs 32% fewer cycles than the pipeline, but its slower clock makes it about 4% slower overall. It is slower than the superscalar mainly because it only pairs ALU instructions. It runs two instructions in 8.2% of cycles instead of 24.8%.

The table below shows what each change did to the superscalar with cache. The cycles are from simulation and the times are calculated from them.

| Version | Cycles | Max clock | Time |
|---|---|---|---|
| No prediction, no cache | 109,827,883 | not built | - |
| With branch prediction | 94,981,340 | 34.5 MHz | 2.75 s |
| **With branch prediction and cache** | **99,520,167** | **43.5 MHz** | **2.29 s** |

Branch prediction removes 13.5% of the cycles. The cache adds 4.8% more cycles for misses, but the clock is 26% faster, so the program takes 17% less time.

---
