# RV32I CPU Project: Single-Cycle, Pipelined and Superscalar on the PYNQ-Z1

---

## 1. Setup

| Item | Details |
|---|---|
| Board | Digilent PYNQ-Z1 (Zynq `xc7z020clg400-1`) |
| Tools | Vivado 2026.2 (Windows), Verilator + GoogleTest (WSL), `riscv64-unknown-elf` toolchain |
| Single-cycle repo | `RISC-V-Team12-feat-rv32i-single-cycle` (WSL copy + OneDrive copy used by Vivado) |
| Pipelined repo | `OneDrive/Documents/IAC/RISC-V-Team12-feat-rv32i-pipelined` |
| Superscalar repo | `OneDrive/Documents/IAC/RISC-V-Team12-feat-rv32i-pipelined-superscalar` |
| Vivado projects | `C:\Users\yusen\RISCV32I CPU-SINGLE CYCLE`, `...\RISCV32I CPU-PIPELINED`, `...\RISCV32I CPU-PIPELINED+SUPERSCALAR` |

Memory map used by all three CPUs:
- Instructions: 4 KiB at `0xBFC00000`
- Data: 128 KiB at `0x00000000` (PDF samples load at `0x10000`)
- Trigger button: read-only at `0x20000`

---

## 2. Single-Cycle CPU

### 2.1 Verification and clean-up
- Removed the unused `hazard_unit.sv` and its testbench. The single-cycle design has no pipeline, so the hazard unit was never connected.
- Confirmed that **all 37 RV32I base instructions** are implemented: LUI, AUIPC, JAL, JALR, the 6 branches, the 5 loads, the 3 stores, the 9 immediate ALU ops and the 10 register ALU ops. I checked this with self-checking test programs, which end with `a0 = 0x600D` on success and `0xBAD000xx` on failure.

### 2.2 Bugs fixed
| Problem | Fix |
|---|---|
| Instruction memory was only 512 bytes, too small for larger programs | Increased to 4 KiB (`ADDRESS_WIDTH = 12`), with an `INIT_FILE` parameter |
| `branch_ctrl` in `control_unit.sv` had no default, so it created a latch | Added the default `branch_ctrl = BEQ` |

### 2.3 Data memory reworked for block RAM
The original data memory used an asynchronous read, which can't map to FPGA block RAM. I rewrote `data_mem.sv` as follows:
- **Four byte-wide banks**, each with its own row address, so misaligned word and halfword accesses still complete in one access.
- Reads and writes happen on the **falling edge**. The address is ready by mid-cycle, and the data is back before the next rising edge.
- The init file is loaded into a byte array and then split across the banks, keeping every loop under Vivado's 65,536-iteration limit.
- Uses 32 block RAMs (128 KiB).
- Added a misaligned-access test to `data_mem_tb.cpp` and updated the existing tests for falling-edge timing.

---

## 3. FPGA Port (PYNQ-Z1)

### 3.1 New files (`fpga/`)
| File | Purpose |
|---|---|
| `pynq_top.sv` | Board wrapper: clocks, buttons, LEDs, execution timer, VIO |
| `pynq_z1.xdc` | Pin and clock constraints |
| `add_to_project.tcl` | Adds everything to an open Vivado project; `use_program <name>` picks the program |
| `build.tcl` | Batch build from the command line |
| `vio_timer.tcl` | Creates the VIO core that shows the timer |
| `programs/` | `f1.hex`, `pdf.hex` + `pdf_data.hex`, `benchmark.hex` |

### 3.2 Wrapper features
- **Clocks:** 125 MHz `sysclk` → MMCM (VCO 1000 MHz).
  - CLKOUT0 = CPU clock (`1000 / CLKOUT0_DIVIDE_F`).
  - CLKOUT1 = fixed 100 MHz timer clock.
  - A BUFGCE gates the CPU clock for slow mode.
- **Controls:** btn0 = reset, btn1 = trigger, sw0 = fast/slow clock. btn3 and sw1 select which nibble of `a0` is shown on the 4 LEDs.
- **RGB LEDs** (dimmed to 1/16 brightness):
  - LD4: red = reset, blue = timing, green = finished.
  - LD5: green = fast mode, blue = slow mode.
- **Execution timer:**
  - Starts on the trigger button.
  - Stops when `a0 = 0xFFFF` (finished) or `0x555x` (error).
  - Counts CPU cycles, and microseconds on the 100 MHz clock.
  - The values are read through a VIO core in the Hardware Manager. Set the radix to unsigned decimal to read them.
- **Clock-domain crossing:** the timer flags are synchronised to the 100 MHz clock through 2-flop synchronisers, and the two clocks are declared asynchronous in the XDC. This was needed after the 39.0 build showed 112 failing paths between the clocks.

### 3.3 Vivado steps
1. Create an RTL project for part `xc7z020clg400-1`.
2. In the Tcl console: `source C:/.../fpga/add_to_project.tcl`, then `use_program benchmark`.
3. Generate the bitstream and check WNS in **Report Timing Summary**.
4. Board jumpers: **JP4 = JTAG**, **JP5 = USB** power.
5. Program the device in the Hardware Manager. Use the `.bit` file from `<project>.runs/impl_1/`.
6. To change the clock, edit `CLKOUT0_DIVIDE_F` in `pynq_top.sv`, then run `reset_run synth_1` and rebuild.

### 3.4 Board checks
- The F1 lights program and the PDF program both work on the board.
- Board-level Verilator simulation of `pynq_top` confirmed the LEDs, reset, timer, and the PDF result `15363` (`0x3C03`).
- Fixed along the way: the first test ran at about 150 Hz because sw0 was in slow mode.

---

## 4. Benchmark Program (`tb/asm/benchmark.S`)

The benchmark is written to show the speed difference between the CPUs and uses **all 37 instructions** (checked with `objdump`).

- **Each pass:**
  1. Fill arrays with xorshift32 random numbers (SW/SH/SB).
  2. Insertion sort (LW/SW, BLT/BGE).
  3. Check that the result is sorted.
  4. Checksum (LB/LBU/LH/LHU, every ALU op).
  5. Software multiply called with JAL/JALR (BLTU/BGEU).
  6. Jump table using AUIPC + JALR.
- **2,257 passes**, which is **99,978,338 instructions** in total.
- Each pass is checked against `EXPECTED = 0x4252697d`, which comes from an independent Python model (`tb/reference/benchmark_model.py`).
- **Board behaviour:** it waits for the trigger, and `a0` shows the number of passes finished. It ends with `a0 = 0xFFFF`, or with `0x5550 | stage` on an error.
- **Tests:**
  - `benchmark_short.S` (3 passes) is used in the testbenches.
  - Deliberately broken versions correctly fail with `0x5556` (wrong checksum) and `0x5552` (unsorted).

---

## 5. Single-Cycle Maximum Clock

| Divider | Clock | WNS | Result |
|---|---|---|---|
| 100.0 | 10 MHz | +24.6 ns | pass |
| 45.0 | 22.2 MHz | +2.431 ns | pass |
| **40.0** | **25.0 MHz** | **+0.434 ns** | **pass (final)** |
| 39.0 | 25.6 MHz | −0.452 ns (plus failing paths between the clocks, since fixed) | fail |
| 38.0 | 26.3 MHz | −0.245 ns | fail (the board ran, but out of spec) |

The critical path is the instruction fetch → decode → registers → ALU → data memory write enable. It has to fit in **half** a cycle, because the memory works on the falling edge.

---

## 6. Pipelined CPU (5-stage)

### 6.1 Verification
- **Pipeline:** forwarding from M and W, W→D bypass, load-use stall, and a 2-cycle flush on taken branches.
- **Tests:** 12/15 testbenches pass. The 3 that fail (`CpuRegression`, both `F1`) check **exact single-cycle timing**, not results, and you chose to leave them. `PipelineTestbench` 4/4 and the ISA self-check programs pass.

### 6.2 FPGA changes
- `instr_mem.sv`: replaced with the 4 KiB `INIT_FILE` version.
- `data_mem.sv`: the banked block-RAM version, on the **rising edge**. Its output register takes the place of the M→W pipeline register for load data.
- `top.sv`:
  - Added the `INSTR_INIT_FILE` and `DATA_INIT_FILE` parameters.
  - The trigger value still goes through the M→W register.
  - Load data comes straight from the memory output in W.
- The test results are identical before and after these changes.

### 6.3 Maximum clock
| Divider | Clock | WNS | Result |
|---|---|---|---|
| 20.0 | 50.0 MHz | +2.441 ns | pass |
| 17.5 | 57.1 MHz | +1.235 ns | pass |
| 16.0 | 62.5 MHz | +0.984 ns | pass |
| **15.0** | **66.7 MHz** | **+0.340 ns** | **pass (final)** |

The critical path is the data memory output → forwarding → branch compare → flush (13.8 ns).

### 6.4 Board result (15.0, 66.7 MHz)
| Probe | Value |
|---|---|
| cpu_cycles | 146,251,353 (simulation: 146,251,350; the 3 extra cycles come from the start/stop window) |
| elapsed_us | **2,193,770 µs (2.194 s)** |

---

## 7. Superscalar CPU (dual-issue, pipelined)

### 7.1 What was restored and written
- Restored `superscalar.sv` and `issue_types.svh`, which are identical to the team's GitHub branch.
- **New `issue_decode.sv`:** decodes one instruction using `control_unit` and `sign_extend`. Unused registers are set to x0, so the pairing checks don't see false dependencies.
- **New `issue_lane.sv`:** lane 0's execute unit. It handles every instruction type and produces the result, memory address, store data, branch target and redirect.
- **`instr_mem.sv`:** added `rd_next`, the word at `a + 4`, so two instructions are fetched per cycle.

### 7.2 Design
- **2 stages:**
  - Issue: fetch 2, decode 2, decide whether they pair.
  - Execute: read registers, ALU, memory, write back.
- **Lane 0** runs any instruction. **Lane 1** runs ALU instructions and LUI.

### 7.3 Changes needed to make it work well
| Change | Why | Cycles per pass | Instructions per cycle |
|---|---|---|---|
| Team's original rule (pair two ALU instructions only) + block-RAM load fix | Working baseline | 48,655 | 0.91 |
| Wider pairing: lane 0 can be any instruction, lane 1 must be ALU | Loads, stores and branches can now pair | 43,182 | 1.03 |
| **Static branch prediction** | Removes most branch bubbles (wasted cycles fell from 18% to 3%) | **36,605** | **1.21** |

- **Block-RAM load fix:** the memory returns load data one cycle late. The loaded value is written to its register the next cycle, and passed straight to any instruction that needs it in the meantime.
- **Lane 1 cancel:** if lane 0 turns out to be a taken branch or a jump, lane 1's instruction is cancelled.
- **Static prediction:**
  - The rule: `jal` and backward branches are guessed taken in the issue stage. Forward branches are guessed not taken, and `jalr` is never guessed.
  - **How it was implemented:**
    - A `predict_taken` bit in `issue_types.svh`.
    - The guess is made in `issue_decode.sv` (`pc_ctrl == PC_BRANCH && (!branch || immediate[31])`).
    - The issue stage jumps fetch to `pc + imm`.
    - `issue_lane.sv` checks the real outcome and redirects (to the target or to `pc + 4`) only on a wrong guess or a `jalr`.
    - A redirect discards the fetched instructions (1-cycle penalty) and cancels lane 1.

### 7.4 Tests
| Test | Result |
|---|---|
| RV32I self-check (all 37 instructions) | pass |
| Dual-issue hazard test (`superscalar_hazards.S`): load forwarding, pairing rules, younger write wins, branch guesses, cancelled lane 1, `jal`/`jalr`, misaligned memory | pass (also passes on the 5-stage CPU) |
| F1 lights | `1 3 7 f 1f 3f 7f ff 0` |
| Benchmark, deliberately broken versions | fail correctly (`0x5556`, `0x5552`) |
| `superscalar_tb.cpp` (GoogleTest) | 4/4 pass |
| Full suite | Same as before for the 5-stage CPU, plus the superscalar testbench passing |
| Full benchmark in simulation | 82,612,979 cycles, 99,978,336 instructions counted (the program has 99,978,338; the timer stops just before the last 2), IPC 1.21 |

### 7.5 FPGA
- The wrapper uses `superscalar`. A fourth VIO probe, **`instructions`**, counts the instructions completed, so the IPC can be measured on the board.
- `add_to_project.tcl` and `build.tcl` add `issue_types.svh` and the include path.
- **First run:** the timer never stopped because the bitstream still held `f1.hex`. `use_program benchmark` hadn't been applied before synthesis. Fixed by rerunning it and rebuilding.

| Divider | Clock | WNS | Result |
|---|---|---|---|
| 20.0 | 50.0 MHz | +0.855 ns | pass |
| 19.0 | 52.6 MHz | +0.866 ns | pass |
| **18.0** | **55.6 MHz** | **+0.331 ns** | **pass (fastest)** |

The critical path is a load → forwarding to the next instruction → address adder → data memory write enable (16.9 ns, 14 logic levels). The estimated maximum is about 56.6 MHz.

### 7.6 Board result (20.0, 50 MHz)
| Probe | Board | Simulation |
|---|---|---|
| cpu_cycles | **82,612,979** | 82,612,979 (identical) |
| instructions | **99,978,336** | 99,978,336 (identical) |
| elapsed_us | **1,652,259 µs (1.652 s)** | 1,652,260 (predicted) |
| Measured IPC | **1.210** | 1.210 |

At 18.0 (55.6 MHz) the expected time is **about 1.487 s** (`elapsed_us` ≈ 1,487,034). The cycle count doesn't change with the clock.

---

## 8. Final Results

Benchmark: all 37 instructions, 2,257 passes, 99,978,338 instructions.

| | Single-cycle | 5-stage pipeline | Dual-issue superscalar |
|---|---|---|---|
| Max clock (WNS ≥ 0) | 25.0 MHz | 66.7 MHz | 55.6 MHz |
| Cycles | 99,978,338 | 146,251,350 | **82,612,979** |
| Instructions per cycle | 1.00 | 0.68 | **1.21** |
| Time | ~4.00 s (expected) | **2.194 s (measured)** | **1.652 s measured at 50 MHz**; ~1.487 s expected at 55.6 MHz |
| Speed-up vs single-cycle | 1.00× | 1.82× | 2.42× (50 MHz) / ~2.69× (55.6 MHz) |
| Speed-up vs pipeline | – | 1.00× | 1.33× (50 MHz) / ~1.48× (55.6 MHz) |
| Critical path | fetch → memory write enable, in half a cycle | memory → forwarding → branch → flush | load → forwarding → address → memory write enable |

**Conclusions:**
- The **pipeline** has the fastest clock, but stalls and 2-cycle branch flushes cost it 46% more cycles. That leaves it 1.82× faster than the single-cycle CPU.
- The **superscalar** has a slower clock than the pipeline, because its execute stage does more per cycle. It makes up for that by completing two instructions in about a quarter of its cycles. With static branch prediction it loses only 3% of cycles to branches, so it is the fastest of the three.
- On both pipelined designs, the cycle counts measured on the board match the simulation exactly. That confirms the hardware runs the same program the same way.
