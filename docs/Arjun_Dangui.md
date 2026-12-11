## Table of Contents

- [1. Overview](#1-overview)
- [2. Lab 4: ALU, Register File and Top](#2-lab-4-alu-register-file-and-top)
  - [2.1 ALU and Register File](#21-alu-and-register-file)
  - [2.2 Full Lab 4 Top](#22-full-lab-4-top)
- [3. Full Single-Cycle CPU: I-type and R-type](#3-full-single-cycle-cpu-i-type-and-r-type)
  - [3.1 ALU](#31-alu)
  - [3.2 Control Unit](#32-control-unit)
- [4. Data Cache with L2](#4-data-cache-with-l2)
  - [4.1 First Version](#41-first-version)
  - [4.2 PLRU and Overlap with Phalgun](#42-plru-and-overlap-with-phalgun)
  - [4.3 L2](#43-l2)
- [5. PYNQ-Z1 FPGA and the F1 Test](#5-pynq-z1-fpga-and-the-f1-test)
- [6. LiDAR, IMU and SLAM](#6-lidar-imu-and-slam)
  - [6.1 Topology](#61-topology)
  - [6.2 LiDAR](#62-lidar)
  - [6.3 IMU](#63-imu)
  - [6.4 SLAM Core and HDMI](#64-slam-core-and-hdmi)
- [7. Mistakes Made](#7-mistakes-made)
- [8. Reflections](#8-reflections)
- [9. AI Usage Declaration](#9-ai-usage-declaration)
- [10. References](#10-references)

---

## 1. Overview

I wrote the Lab 4 ALU, register file and a full Lab 4 top, then the 10-operation ALU and the R-type and I-type decode for the full RV32I single-cycle CPU. I then wrote the data cache with its L2 level, ran the CPU on the PYNQ-Z1 with the F1 program, and built the LiDAR and IMU front end for our SLAM extension. Several of my commits needed fixes from teammates before they compiled; these are listed in [Mistakes Made](#7-mistakes-made).

| Area | What I did | Main commits |
|---|---|---|
| Lab 4 | ALU, register file and `alu_top` wrapper; first full Lab 4 `top.sv` (on the `Lab4` branch) | [`d28140e`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/d28140ee21c4ff2adec98bbffee32e7fa468898d), [`143e1d5`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/143e1d5fb8be5dd0ba6d686b503faffe2764f8ad), [`3908977`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/39089774b32855e51a3ffd7246dc30465fa8d4cf) |
| Single-cycle CPU | 4-bit, 10-operation ALU; control-unit decode for R-type and I-type ALU instructions | [`c516490`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c5164900723ce0808f263863ebd533b5b81b0a3e), [`64bc404`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/64bc40475b498c5bd3887d812ccfbc8bbfde929d), [`962ffae`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/962ffaeb1557525b7a032c9b140701423f059ec4) (PR #2 merge) |
| Data cache | 4-way write-through cache, L1 and L2 chaining, top-level wiring (PLRU is Phalgun's) | [`0c277a8`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0c277a897642c32238bb388c538881ae65bea898), [`dd629a4`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/dd629a4441e391174ad290c63d3d3a1d0bdbf01f), [`239a6af`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/239a6af3cb532240ead21b01036ed9a703220bdf), [`809b085`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/809b085c48e0fbaf7d7edab7d3a5c2982d7d3b27), [`2453738`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/245373836658fb71121cdb1bb4f53e75a9aac3f9) |
| PYNQ-Z1 | Single-cycle CPU running the F1 program on the board (video). Claude wrote the board wrapper and `.xdc`; neither was committed. | [`398979b`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/398979b5471a9659c2cce294b6dd71638b4d7f49) |
| LiDAR, IMU, SLAM | LD19 framer, MPU6050 I2C front end, gyro yaw (mine); SLAM core with heavy AI help; HDMI written by Claude Code (`LIDAR` branch) | [`0b4ae4e`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0b4ae4edb1a05d9b5b3efb2ad93794b99783a7df), [`4619fd1`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4619fd167840c1e48b55bd78474ff1f31f1cda4f), [`01fed10`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/01fed10c1568f5ee2c0ef97be3155f67ddf4efc5) |

---

## 2. Lab 4: ALU, Register File and Top

### 2.1 ALU and Register File

In [`d28140e`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/d28140ee21c4ff2adec98bbffee32e7fa468898d) I added three new files:

- `rtl/alu.sv`: an adder for `addi` and an `eq` flag for `bne`.
- `rtl/alu_reg_file.sv`: a 32 × 32 register file. Writes happen on the clock edge, the two reads are combinational, and there is a dedicated `a0` (x10) output.
- `rtl/alu_top.sv`: connects an ALUSrc mux (RD2 or ImmOp), the register file and the ALU.

I added the missing `endmodule` four minutes later in [`143e1d5`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/143e1d5fb8be5dd0ba6d686b503faffe2764f8ad). See [alu.sv L15–21](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/d28140ee21c4ff2adec98bbffee32e7fa468898d/rtl/alu.sv#L15-L21):

```systemverilog
always_comb begin
    if (alu_ctrl == 1'b0)
        //addi
        alu_out = alu1 + alu2;
    //bne
    eq = (alu1 == alu2);
end
```

Design decisions:

- I added a dedicated `a0` output ([alu_reg_file.sv L19–27](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/d28140ee21c4ff2adec98bbffee32e7fa468898d/rtl/alu_reg_file.sv#L19-L27)) so a testbench could watch the program result without an extra read port.
- The ALU computes the `eq` flag, so the control unit can resolve `bne` from it.
- ALUSrc reuses the starter `mux` module rather than inline logic.

Yusen fixed the syntax, renamed the wrapper to `alu_top` and made x0 read as zero ([`ce56d91`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/ce56d91eee23bf40ab6222ab96076135422cb91a)). After that, `alu_top` stayed on `main` until Isam's refactor. Phalgun's `tb/lab4_cpu.sv` instantiated it, and Phalgun later extended it for branches, shifts and jumps ([`20e86bf`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/20e86bfb3da86e66b13b750aa2bf650f41a3c4e3)).

### 2.2 Full Lab 4 Top

In [`3908977`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/39089774b32855e51a3ffd7246dc30465fa8d4cf) I replaced the `Lab4` branch's placeholder `assign a0 = 32'd5` with a complete single-cycle top. It wires the following together:

- the PC adders, PC mux and `pc_reg`
- Isam's `instr_mem` and the instruction field slicing
- Isam's `control_unit`
- `sign_extend`, the register file and the ALU
- `data_mem` (reads only)
- a `result_src` write-back mux, which implemented the TODO Isam had left for `lw` in [`9a77799`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/9a77799fd6e880665246b9826c03c2b03989f016)

See [top.sv L100–112](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/39089774b32855e51a3ffd7246dc30465fa8d4cf/rtl/top.sv#L100-L112):

```systemverilog
assign opcode   = RD[6:0];
...
mux #(
) wd3_mux (
             .in0(alu_out),
             .in1(RD_in),
             .sel(result_src),
             .out(WD3)
);
```

Design decisions:

- I instantiated `reg_file`, `mux` and `alu` directly in this top instead of `alu_top`, because `alu_top` fed `alu_out` straight into WD3 and left no room for the result mux.
- Data memory `we` is tied to 0 because Lab 4 only needed `lw`. My commit message notes that this needs to change if a later top is based on it.

**Ownership.** This top exists only on `origin/Lab4` and was never merged. Main's working top is Phalgun's [`20e86bf`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/20e86bfb3da86e66b13b750aa2bf650f41a3c4e3), committed 29 minutes before mine, and Isam later rewrote it ([`cdd7211`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/cdd72119d6b0c567ae9b44dab73fa795b710b688)). Git has no record of my top being simulated.

---

## 3. Full Single-Cycle CPU: I-type and R-type

### 3.1 ALU

In [`c516490`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c5164900723ce0808f263863ebd533b5b81b0a3e) I replaced the 3-bit ALU, which supported only ADD, SLL, SRL and SRA. The new ALU has a 4-bit `alu_ctrl` and ten operations ([alu.sv L17–32](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/c5164900723ce0808f263863ebd533b5b81b0a3e/rtl/alu.sv#L17-L32)):

```systemverilog
4'b0000: alu_out = alu1 + alu2;                         //add
4'b0001: alu_out = alu1 - alu2;                         //sub
...
4'b0101: alu_out = $signed(alu1) < $signed(alu2);       //SLT
4'b0110: alu_out = $unsigned(alu1) < $unsigned(alu2);   //SLTU
...
4'b1001: alu_out = $signed(alu1) >>> shamt;             //SRA
```

The encoding is ADD=0, SUB=1, AND=2, OR=3, XOR=4, SLT=5, SLTU=6, SLL=7, SRL=8, SRA=9. The ALU on `main` still uses it after Isam's refactors. Phalgun aligned the control unit to these codes in [`72123a0`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/72123a0be681a55e31711d8c087e55a629923f59).

### 3.2 Control Unit

On branch `arjundangui-control-unit-full-alu-attempt-1`, merged as PR #2 ([`962ffae`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/962ffaeb1557525b7a032c9b140701423f059ec4)), I rewrote the ALU section of `control_unit.sv` in [`64bc404`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/64bc40475b498c5bd3887d812ccfbc8bbfde929d) ([L42–78](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/64bc40475b498c5bd3887d812ccfbc8bbfde929d/rtl/control_unit.sv#L42-L78)). It added:

- named localparams for every ALU code and opcode
- decode for ADD, SUB, SLT, SLTU, XOR, OR and AND
- decode for their immediate forms ADDI, SLTI, SLTIU, XORI, ORI and ANDI

Design decisions:

- I kept the shared R/I-type `case (funct3)` that Phalgun had set up in [`20e86bf`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/20e86bfb3da86e66b13b750aa2bf650f41a3c4e3) (`alu_src = opcode == 7'h13` selects the immediate) and filled in the remaining funct3 entries, so one table serves both formats.
- I used instruction bit 30 (`funct7 == 7'h20`) to select SUB, matching how Phalgun's code already selected SRA.
- For R-type, `reg_write` is gated on a valid `funct7`.

The shift decode was already there from Phalgun; I only realigned it. My commit message said "Needs testbench". Phalgun fixed my decode bugs on `main` in [`1fa4a04`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/1fa4a04999ebc8d1e1f003e1edef9b4589d42bc0), Yusen on his branch in [`79ae7b4`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/79ae7b44b8e1f05afd94e8dff287e3f13a1fc23d), and Isam fixed my `shamt` declaration initialiser in [`c58ee9d`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c58ee9d0dea52b9a1ecbf6babe2ec26a9f2c0947).

Later I widened the `result_src` constants to 3 bits ([`7ff1d8e`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/7ff1d8e4d3298feb1a54850ecafc264870610e8c)) and forced `-std=gnu++17` in `doit.sh` ([`3436ff9`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/3436ff96e1ef056bb936f271ae6b52b3b0723a88)) because my Verilator build failed without it.

---

## 4. Data Cache with L2

### 4.1 First Version

[`0c277a8`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0c277a897642c32238bb388c538881ae65bea898) is my first 4-way set-associative `rtl/cache.sv`, with per-way age counters for true LRU. It did not compile; I fixed it in [`dd629a4`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/dd629a4441e391174ad290c63d3d3a1d0bdbf01f).

Design decisions (my code in [dd629a4 L73–109](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/dd629a4441e391174ad290c63d3d3a1d0bdbf01f/rtl/cache.sv#L73-L109) and [L112–135](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/dd629a4441e391174ad290c63d3d3a1d0bdbf01f/rtl/cache.sv#L112-L135)):

- **Write-through, no write-allocate, no dirty bits.** Every store goes to the next level, so memory is always consistent and there is no eviction write-back. The cache fills only on a load miss. (Write-through was already in my first version, [0c277a8 L71–80](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/0c277a897642c32238bb388c538881ae65bea898/rtl/cache.sv#L71-L80), three days before Phalgun's PLRU model `8ed333f`; no-write-allocate came with my fix in `dd629a4`.)
- **One-word lines.** A load miss fetches the aligned word, and the cache does the byte and half-word extension itself, so it is a drop-in replacement for `data_mem`.

### 4.2 PLRU and Overlap with Phalgun

**PLRU is not mine.** In [`4157ddc`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4157ddc793bab525af59417f51f2946559eb9c4a) I merged Phalgun's tree-PLRU victim selection, `$fatal` parameter check and `mem_access` gating into my module structure. These come from his [`8ed333f`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/8ed333f2984943551cc332685f0f0c972740a0cb). I kept his `mem_access` gating, so the cache only changes state on real loads and stores and never on the memory-mapped trigger. `git blame` on `main` shows my name on those lines only because I pasted them in.

Phalgun's [`8ed333f`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/8ed333f2984943551cc332685f0f0c972740a0cb) was a complete cache that kept my port list and write-through stores and added the PLRU; it reached `main` first. My L2 commit [`239a6af`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/239a6af3cb532240ead21b01036ed9a703220bdf) is built directly on it. The write-through and word-aligned-load choices first appear in my [`0c277a8`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0c277a897642c32238bb388c538881ae65bea898) (26 Nov).

### 4.3 L2

I added a `D_access` output so the same module can drive the next level ([cache.sv L52–55](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/239a6af3cb532240ead21b01036ed9a703220bdf/rtl/cache.sv#L52-L55)):

```systemverilog
assign tag      = a[ADDR_WIDTH-1 : BYTE_OFFSET + SET_LENGTH];
assign index    = a[BYTE_OFFSET + SET_LENGTH-1 : BYTE_OFFSET];
assign b_offset = a[BYTE_OFFSET-1 : 0];
assign D_access = mem_access && (we || !hit);
```

In the single-cycle top I placed two instances in series in front of `data_mem` ([top.sv L119–149](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/809b085c48e0fbaf7d7edab7d3a5c2982d7d3b27/rtl/top.sv#L119-L149)). L1 has 4 sets × 4 ways, which is 16 words. L2 is `cache #(.SET_LENGTH(4), .TAG_LENGTH(26))`, which gives 16 sets × 4 ways, or 64 words. L2 reuses the L1 module with a wider index, so no separate L2 design was needed. The L2 change is in [`239a6af`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/239a6af3cb532240ead21b01036ed9a703220bdf) (cache.sv) and [`809b085`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/809b085c48e0fbaf7d7edab7d3a5c2982d7d3b27) (top.sv), which reached main, with identical copies [`ed3e519`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/ed3e519d766d825b61807ad4612938f6d86c278f)/[`e336769`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/e336769ad80ed207b51731f88cfa8ca50b3b5cb1) on the `cache` branch. Before that, [`be3008c`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/be3008cc9d6c546ca799341a2421f5e079262c4a) added the single L1 cache (`four_way_cache`) in front of `data_mem`, split out the `D_*` memory signals, and brought in Phalgun's trigger input at 0x20000 (from [`eb38394`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/eb38394cfc4ed907ad0ba3ff8a357551d6500d98)).

**Limits and integration.** There is no stall or valid handshake, and inclusion is not enforced. The design relies on the single-cycle CPU's combinational memory read. On 10 December I committed the L2 cache to `main` ([`596d4e9`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/596d4e923b5279db52415e0e66c7a07726292a51)) and wired L1 and L2 into the pipelined MEM stage ([`2453738`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/245373836658fb71121cdb1bb4f53e75a9aac3f9)). Yusen fixed that wiring in [`f3d4605`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/f3d460560a8403f49b2f8b8f23ab2f9ec9f2a10b), and later added `rd_valid`/`flush`, the superscalar integration and `tb/asm/cache.S` ([`2cc0cab`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2cc0cab82efab2b4ef5be87a4e60221c384895cb)). I did not write a dedicated testbench for the cache. Instead I ran it inside the CPU under existing testbenches written for other parts of the design, and they still passed with the cache in place. That was my indicator that it behaved as it should (the "confirmed to work with TB" in the `4157ddc` message), but it is not a direct test of hits, misses or evictions.

---

## 5. PYNQ-Z1 FPGA and the F1 Test

I put the single-cycle CPU on the PYNQ-Z1 and ran the F1 lights on it. The program was based on Phalgun's `tb/asm/f1.s` ([`eb38394`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/eb38394cfc4ed907ad0ba3ff8a357551d6500d98)); the `slam_top.sv` header later refers to this build as the "F1 reaction timer" on the LCD. I used Claude to learn the Vivado flow, and it wrote the board wrapper and `.xdc` for me. Neither, nor the program image, was committed, so git does not show who built this. The only records are:

- **The board video.** Its file name dates it to 6 December; I uploaded it on 11 December in [`398979b`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/398979b5471a9659c2cce294b6dd71638b4d7f49): [F1 lights on the PYNQ-Z1 (MP4)](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/398979b5471a9659c2cce294b6dd71638b4d7f49/tb/videos/VID-20261206-WA0026.mp4). The same commit adds `VID-20261211-WA0027.mp4`, which I do not cite here. The renamed copy `F1_Lights_FPGA.mp4` on `main` ([`eb75dda`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/eb75ddabf77c1101d1e76c8e60fc47f97bab1aed)) is a broken 2-byte file.
- **Yusen's FPGA Summary**, which says the F1 program was run on the board with the single-cycle CPU ([FPGA Summary.md L277](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2cc0cab82efab2b4ef5be87a4e60221c384895cb/docs/FPGA%20Summary.md#L277)).

**What carried over.** I reused the same LCD wiring for SLAM. The `slam_top.sv` header says "LCD -> Pmod JA (same wiring as the F1 reaction timer)" ([L13](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/4619fd167840c1e48b55bd78474ff1f31f1cda4f/rtl/slam_top.sv#L13)). The [`lcd_hd44780.sv`](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/4619fd167840c1e48b55bd78474ff1f31f1cda4f/rtl/lcd_hd44780.sv#L1-L25) driver is a 4-bit HD44780 state machine, with its timing set by a `CLK_HZ` parameter (default 125 MHz; `slam_top` runs it at 25 MHz), that keeps refreshing two 16-character lines. The [`slam_top.xdc`](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/01fed10c1568f5ee2c0ef97be3155f67ddf4efc5/fpga/slam_top.xdc#L19-L24) pin plan (the `.xdc` was written by Claude) puts the LCD on JA pins 1–4 and 7–8. Claude wrote the LCD driver; both files first appear in my 11 December SLAM uploads.

**Ownership.** The team's committed FPGA flow is Yusen's, in [`6f889c2`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/6f889c20f9c8116e6c88d585f233c36e73f491cd) and `docs/FPGA Summary.md`. It covers `pynq_top.sv`, `pynq_z1.xdc`, his own `fpga/programs/f1.hex`, the Tcl build scripts, block-RAM `data_mem`, the VIO timer and the benchmark. My only commits in that tree are folder moves ([`32b8399`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/32b83999617385f8861796a2e0d43fec4a62cfe6)). Phalgun uploaded the VBuddy F1 video ([`407b67f`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/407b67fde9f2f18782142810234341de85573590)); my rename ([`09fa76c`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/09fa76c2ecf5df6fb94563412fc54f32bee933f8)) left a 2-byte stub.

---

## 6. LiDAR, IMU and SLAM

All of this is on the unmerged `LIDAR` branch, committed on 11 December. I developed it in a separate `lidar/` folder outside the repo, so it arrived in large uploads, and git cannot show how it developed:

- [`0b4ae4e`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0b4ae4edb1a05d9b5b3efb2ad93794b99783a7df): "Add files via upload", 34 files and 3,576 lines.
- [`4619fd1`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4619fd167840c1e48b55bd78474ff1f31f1cda4f): moved the files into `rtl/`, added a memory-mapped I/O window to `top.sv`, and overwrote `rtl/data_mem.sv` with my uploaded copy (dropping Yusen's `FALLING_EDGE` read) and removed `rd_next` from `instr_mem.sv`.
- [`01fed10`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/01fed10c1568f5ee2c0ef97be3155f67ddf4efc5): Python models, xsim scripts, XDC and hex tables.
- [`f5bf3ab`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/f5bf3ab70a794cd370cfc5006f53daf2702d9028), [`0aa6f39`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0aa6f39fbde13e0b933622bbc74bd10c74dd1be3), [`c743e13`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c743e13cb579137af9d71dc4ce2877bde0941b28): HDMI testbench, font generator and HDMI checker uploads, plus XDC changes for HDMI.
- [`cc98d48`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/cc98d4874114e94737e781ed042f34adbca0cb07): a second bulk upload.

Demo videos (Phalgun's upload, [`f594c8f`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/f594c8f7a2588199baa77655fd4fa695b8f2d3c1)): [IMU test](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/f594c8f7a2588199baa77655fd4fa695b8f2d3c1/tb/videos/LIDART2.mp4), [LiDAR](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/f594c8f7a2588199baa77655fd4fa695b8f2d3c1/tb/videos/LIDART3.mp4), [SLAM](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/f594c8f7a2588199baa77655fd4fa695b8f2d3c1/tb/videos/LIDART5.mp4). I renamed them and deleted one ([`9f0e560`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/9f0e5604b56a72387651b985f885d7e7688c1e80)); the renamed files on `LIDAR` are 2-byte stubs, so only these originals play.

### 6.1 Topology

I designed the overall topology together with AI. The LiDAR and IMU feed `scan_builder`, which deskews each point with the gyro yaw at that instant. The per-scan SLAM loop runs as a program on our RISC-V CPU. That program drives `slam_accel` through registers in the 0x0002_0100–0x015C I/O window, and the accelerator does the scoring and map updates. Everything runs from one 25 MHz clock derived by an MMCM.

### 6.2 LiDAR

`ld19_framer.sv` (my design) parses 47-byte LD19 packets at 230,400 baud, checks CRC-8 (polynomial 0x4D) and interpolates point angles. On a CRC failure it replays the buffer from byte 1, so a real header inside a corrupted packet is not lost ([L95–110](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/4619fd167840c1e48b55bd78474ff1f31f1cda4f/rtl/ld19_framer.sv#L95-L110)):

```systemverilog
end else begin
    crc_err_pulse <= 1'b1;
    crc_err_count <= crc_err_count + 1'b1;
    replay_index  <= 6'd1;
    state         <= HUNT_HEADER;
end
```

`scan_nearest` and the LCD pages show the nearest distance and angle, the SLAM pose and the IMU yaw.

### 6.3 IMU

My design:

- `i2c_master.sv` is an open-drain master that supports clock stretching.
- `imu_sequencer.sv` runs a small table of transactions against an MPU6050 at 400 kHz: a WHO_AM_I check, four init writes, then 14-byte burst reads at 200 Hz. On a NACK it sends STOP and retries from the power-up wait.
- `gyro_yaw.sv` averages 2^8 samples to find the gyro bias, then integrates into a 32-bit binary angle, so wrap-around costs nothing ([L36–52](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/4619fd167840c1e48b55bd78474ff1f31f1cda4f/rtl/gyro_yaw.sv#L36-L52)).

### 6.4 SLAM Core and HDMI

The SLAM core was heavily AI-assisted. `slam_accel` holds a 256 × 256 grid of 32 mm cells ([slam_pkg.sv L4–7](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/4619fd167840c1e48b55bd78474ff1f31f1cda4f/rtl/slam_pkg.sv#L4-L7)) in a 64 KB BRAM. It does correlative scan matching over a ±3-cell, ±3-step window and updates the map with Bresenham ray tracing. If the average match score is below 140, the gyro-only pose is kept. Other parts:

- the CPU program, committed only as the assembled `rtl/slam_cpu.hex`
- Python golden models, written by Claude: `ld19_model.py` (with fault injection), `imu_model.py` and `slam_model.py`
- the xsim testbenches and run scripts in [`01fed10`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/01fed10c1568f5ee2c0ef97be3155f67ddf4efc5) (`tb_imu.sv`, `tb_slam_core.sv`, `tb_slam_top.sv`), also written by Claude

Claude Code wrote the HDMI output (640 × 480 map plus a text panel) at my request on 11 December, and removed the old USB-serial link; I committed it in [`2837135`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/283713550f37d08b4d5036843bbba06b45bbeebd).

**Ownership.** Yusen integrated SLAM and HDMI onto the pipelined CPU in [`36a0489`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/36a048916e2d9fea38385381368782cd06164045). That included fixing my `top.sv` I/O edit and the `PROGRAM_FILE` parameter name, restoring the `FALLING_EDGE` read in `data_mem`, keeping I/O out of the cache, and writing `use_slam.tcl`. No test logs are committed.

---

## 7. Mistakes Made

**Committing code that did not compile.** Several of my commits broke the build:

- `d28140e`: missing commas and semicolons, and the wrapper was called `top`, which clashed with the CPU top. Fixed by Yusen in `ce56d91`.
- `64bc404`: five conditions used `opcode=ALU_I` (assignment) instead of `==`, which broke the Verilator build on `main` after the 23 November PR merges. SUB was also selected on `funct7` without checking for R-type, so an ADDI whose immediate had bits [11:5] = 0x20 would subtract. Fixed by Phalgun and Yusen.
- `0c277a8`: the first cache. Arrays were sized `[SET_LENGTH-1:0]`, `time` was declared where `age` was meant, and some names were undeclared. Fixed by me in `dd629a4`.
- `4619fd1`: the I/O edit to `top.sv` and an overwritten `data_mem.sv`, fixed by Yusen in `36a0489`.

Three of these four were fixed by a teammate. Now I would run Verilator locally before every push and never write "needs testbench" in a commit headed for a PR.

**Writing for the wrong top.** I wired the cache into the pipelined top ([`2453738`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/245373836658fb71121cdb1bb4f53e75a9aac3f9)) and the SLAM I/O into `top.sv` using single-cycle signal names and the wrong read timing. I assumed I knew the code instead of reading the current file.

**Work living outside git.** My F1 board wrapper and XDC were never committed. The LiDAR/IMU/SLAM work arrived as bulk web uploads, with run scripts that still point to `lidar/...` paths and duplicate copies under `src/`, `tools/` and `tb/`. `slam_loop.s` is missing; only its hex is committed. Incremental commits would have made my own work verifiable.

**Repository housekeeping.**

- Renaming videos in the GitHub web UI left 2-byte stub files on `main` ([`eb75dda`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/eb75ddabf77c1101d1e76c8e60fc47f97bab1aed), [`09fa76c`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/09fa76c2ecf5df6fb94563412fc54f32bee933f8), [`cab04ce`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/cab04cec192edf84a7731997afe1d9c472622598)) and on `LIDAR` ([`7af2da1`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/7af2da182c000ea73ef040f687db2fa78e3ec22f), [`e528d3b`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/e528d3b33e4a8f9cc0a4e29204117ec2be8d9a35), [`d889c70`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/d889c70977e9f7d62fafd85b9a0da4e4258df3e0), [`88d6f02`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/88d6f0274c3dbe02d4c135292f63c1091ba6f491)); the playable originals are only in the upload commits.
- [`3436ff9`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/3436ff96e1ef056bb936f271ae6b52b3b0723a88) dropped `|| exit 1` from `doit.sh`, so a failed build no longer stops the script.
- [`4157ddc`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4157ddc793bab525af59417f51f2946559eb9c4a) left the unused `age` array in `cache.sv`.

**Duplicated effort.** My Lab 4 top was committed 29 minutes after Phalgun's and was never used. We should have agreed who owned `top.sv` first.

---

## 8. Reflections

**What I learned.**

- The ALU and decoder taught me how much of a CPU is bookkeeping between encodings. Agreeing one set of ALU codes (0–9) let Phalgun align the control unit to them in a single commit ([`72123a0`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/72123a0be681a55e31711d8c087e55a629923f59)).
- The cache taught me that policy choices drive the rest of the design. Choosing write-through made L2 almost free: it was the same module with a wider index. The same choice made the design depend on a combinational memory read, which is exactly what broke on the pipelined CPU.
- On the FPGA and SLAM work I learned to read timing and pin constraints, to design UART and I2C protocol state machines, and to check hardware against a Python golden model.

**What I'd do differently.**

1. Compile and test every change locally, and write a small testbench per module, especially for the cache, which I only checked indirectly through other testbenches.
2. Commit small and often from inside the repo, including board files, instead of uploading finished folders.
3. Read the target top-level before editing it, and agree ownership of shared files.

**With more time.**

- A handshake (stall/valid) in the cache so it works natively in the pipeline. Yusen later added `rd_valid`.
- Enforced L2 inclusion and write-back with dirty bits.
- Merging the `LIDAR` branch into `main`, with working scripts and committed test results.

---

## 9. AI Usage Declaration

I used primarily Claude and gemini- Claude for the most part and gemini when I ran out of tokens. I used Claude for a lot of the writeups where I instructed it what to say from my own understanding
and Claude would write it out, minimising time spent on such tasks. Alternatively I would write the skeleton of what I wanted to say and Claude would flesh it out. In addition, I designed the overall topology 
of the SLAM and LIDAR Extension together with Claude. I designed and made the LiDAR files (UART, LD19 framer, nearest-point readout) and the IMU files (I2C master, MPU6050 sequencer, gyro yaw) myself. 
The SLAM core was beyond my ability, and Claude did much of it: `scan_builder`, `slam_accel`, the scan matcher and map update, and the CPU SLAM program. Claude wrote the Python golden models (`ld19_model.py`,
`imu_model.py`, `slam_model.py`), the xsim testbenches and run scripts used to test the LiDAR, IMU and SLAM (`01fed10`), and the HD44780 LCD driver (`lcd_hd44780.sv`). However, everything prior to that point was done
myself, as I was able to use resources from the course such as slides, notes and textbooks to understand and complete those sections easily. I still understood what was going on in the other sections too, though I learned
from AI in those cases as I had no idea where to start. Questions were mainly asked about feasibility and design structure for the LIDAR and IMU specifically.

---

## 10. References

**Selected contributions in the Team 12 repository**

- [Lab 4 ALU, register file, `alu_top` (`d28140e`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/d28140ee21c4ff2adec98bbffee32e7fa468898d)
- [First full top on the `Lab4` branch (`3908977`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/39089774b32855e51a3ffd7246dc30465fa8d4cf)
- [4-bit, 10-operation ALU (`c516490`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c5164900723ce0808f263863ebd533b5b81b0a3e)
- [R-type and I-type control-unit decode (`64bc404`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/64bc40475b498c5bd3887d812ccfbc8bbfde929d)
- [First 4-way cache (`0c277a8`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0c277a897642c32238bb388c538881ae65bea898)
- [Compiling cache, no-write-allocate (`dd629a4`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/dd629a4441e391174ad290c63d3d3a1d0bdbf01f)
- [L2 access (`239a6af`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/239a6af3cb532240ead21b01036ed9a703220bdf)
- [L1/L2 in the single-cycle top (`809b085`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/809b085c48e0fbaf7d7edab7d3a5c2982d7d3b27)
- [Cache on `main` (`596d4e9`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/596d4e923b5279db52415e0e66c7a07726292a51)
- [F1 on the PYNQ-Z1 video (`398979b`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/398979b5471a9659c2cce294b6dd71638b4d7f49)
- [LiDAR/IMU/SLAM upload (`0b4ae4e`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0b4ae4edb1a05d9b5b3efb2ad93794b99783a7df)
- [RTL for LIDAR (`4619fd1`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4619fd167840c1e48b55bd78474ff1f31f1cda4f)
- [Testbenches and XDC (`01fed10`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/01fed10c1568f5ee2c0ef97be3155f67ddf4efc5)

**Teammates' commits in my areas**

- [Yusen: Lab 4 ALU fixes (`ce56d91`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/ce56d91eee23bf40ab6222ab96076135422cb91a)
- [Yusen: pipelined cache wiring fix (`f3d4605`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/f3d460560a8403f49b2f8b8f23ab2f9ec9f2a10b)
- [Yusen: SLAM and HDMI on the pipelined CPU (`36a0489`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/36a048916e2d9fea38385381368782cd06164045)
- [Yusen: PYNQ-Z1 FPGA flow (`6f889c2`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/6f889c20f9c8116e6c88d585f233c36e73f491cd)
- [Phalgun: PLRU cache model (`8ed333f`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/8ed333f2984943551cc332685f0f0c972740a0cb)
- [Phalgun: trigger mapping and `f1.s` (`eb38394`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/eb38394cfc4ed907ad0ba3ff8a357551d6500d98)
- [Phalgun: control-unit decode fixes (`1fa4a04`)](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/1fa4a04999ebc8d1e1f003e1edef9b4589d42bc0)

