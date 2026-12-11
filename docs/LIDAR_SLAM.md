# LiDAR SLAM

## Table of Contents
- [1. Overview](#1-overview)
- [2. Implementation](#2-implementation)
- [3. Schematic](#3-schematic)
- [4. Testing & Verification](#4-testing--verification)
- [5. Future Improvements](#5-future-improvements)
- [6. Credits](#6-credits)
- [7. References](#7-references)

---

## 1. Overview

Our LiDAR extension turns the PYNQ-Z1 into a small 2D SLAM (simultaneous localisation and mapping) system. An LDROBOT LD19 LiDAR streams range packets over UART, an MPU-6050 IMU gives the gyro heading over I2C, and our own RISC-V CPU runs the SLAM loop. The CPU drives a scan-matching and mapping accelerator through memory-mapped registers. The result is a 256 x 256 occupancy map of 32 mm cells, a pose (x, y, heading) for every LiDAR revolution, and a live picture on an HDMI monitor and the LCD.

The design is built in three stages, each usable on its own:

| Stage | What it does | Main files |
|---|---|---|
| 1. LiDAR | Receives LD19 packets, checks the CRC, turns them into points, finds the nearest object per revolution | `ld19_pkg.sv`, `uart_rx.sv`, `sync_fifo.sv`, `ld19_framer.sv`, `scan_nearest.sv`, `lidar_pipeline.sv` |
| 2. IMU | Reads the gyro over I2C at 200 Hz and integrates it into a yaw angle | `imu_config_pkg.sv`, `i2c_master.sv`, `imu_sequencer.sv`, `gyro_yaw.sv` |
| 3. SLAM | Matches each scan against the map, corrects the pose, then updates the map | `slam_pkg.sv`, `scan_builder.sv`, `rotator.sv`, `slam_accel.sv`, `slam_system.sv`, `slam_cpu.hex` |

In simulation, on a synthetic 12-scan run through a room, the CPU and accelerator together reproduce the Python golden model exactly (**12 of 12 poses** and **all 65,536 map cells**). The final heading is **0.40 deg** from the true value, against **4.40 deg** from the gyro alone. The longest scan takes **118,868 cycles**, which is **4.75 ms at 25 MHz\***. These figures come from re-running the committed testbench (section 4.2); the repo itself holds no logs.

\* Calculated from the simulated cycle count, not measured on the board.

All of this work is on the `LIDAR` branch. None of the LiDAR/SLAM code is on `main`. The design files Vivado builds are in `rtl/`; section 2.8 explains the other folders.

![PYNQ-Z1 with the LD19, IMU, LCD and HDMI connected](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/8e36105900d89418e174731ea6e06585c02933e6/tb/reference/Screenshot%20From%202026-12-11%2020-40-35.png?raw=true)

---

## 2. Implementation

All code links point to commit [`7af2da1`](https://github.com/Isam-Ilyas29/RISC-V-Team12/tree/7af2da182c000ea73ef040f687db2fa78e3ec22f), the tip of `LIDAR`.

### 2.1 Hardware and wiring

The pin assignments are in [slam_top.xdc](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/fpga/slam_top.xdc).

| Signal | Pin | Use | Notes |
|---|---|---|---|
| `CLK125MHZ` | H16 | Board clock | Turned into 25 MHz (system and pixel clock) and 125 MHz (HDMI serialiser) by one MMCM |
| `lidar_rx` | W14 (JB pin 1) | LD19 TX | LVCMOS33, `PULLUP true` so the line idles high if the sensor is unplugged |
| `imu_scl` | T11 (JB pin 3) | IMU I2C clock | LVCMOS33, `PULLUP true`. The comment says the internal pull-ups are only a fallback for the IMU board's own |
| `imu_sda` | T10 (JB pin 4) | IMU I2C data | As above (open drain) |
| `lcd_rs`, `lcd_e` | Y18 (JA1), Y19 (JA2) | HD44780 LCD, same wiring as the F1 timer | |
| `lcd_d[0..3]` | Y16, Y17, U18, U19 (JA3, JA4, JA7, JA8) | LCD data | LCD D4 to D7 |
| HDMI clock | L16 / L17 | HDMI OUT, 640 x 480 | TMDS_33 |
| HDMI data 0, 1, 2 | K17 / K18, K19 / J19, J18 / H18 | HDMI OUT | TMDS_33. Lane 0 carries blue and the syncs |
| `btn[3:0]` | D19, D20, L20, L19 | BTN1 next LCD page, BTN2 restart SLAM, BTN3 reset everything | BTN0 unused |
| `led[3:0]` | R14, P14, N16, M14 | Status LEDs LD0 to LD3 (section 2.6) | |
| `led4_r/g/b`, `led5_r/g/b` | N15, G17, L15 / M15, L14, G14 | RGB LEDs LD4 and LD5 (section 2.6) | |

The XDC gives signal pins only. It does not describe the 5 V and ground wiring for the LD19 or the IMU supply.

### 2.2 Stage 1: LD19 LiDAR

The LD19 sends 47-byte packets continuously at 230,400 baud, 8N1 [4]. Each packet holds 12 points ([ld19_pkg.sv](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/ld19_pkg.sv)):

| Bytes | Field |
|---|---|
| 0 | Header `0x54` |
| 1 | Version and length `0x2C` |
| 2-3 | Rotation speed, deg/s |
| 4-5 | Start angle, 0.01 deg |
| 6-41 | 12 x {distance in mm (2 bytes), intensity (1 byte)} |
| 42-43 | End angle, 0.01 deg |
| 44-45 | Timestamp, ms (wraps at 30,000) |
| 46 | CRC-8 over bytes 0-45 |

The path is `uart_rx` -> `sync_fifo` -> `ld19_framer` -> point stream -> `scan_nearest` ([lidar_pipeline.sv](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/lidar_pipeline.sv)).

| Module | Job |
|---|---|
| `uart_rx` | Two-flop synchroniser, then a four-state FSM (IDLE, START, DATA, STOP). It samples in the middle of each bit using a counter of `CLKS_PER_BIT = (CLK_HZ + BAUD/2) / BAUD`. A start bit that is high again at its midpoint is treated as a glitch. A low stop bit raises `frame_err` |
| `sync_fifo` | 128-byte first-word-fall-through FIFO. The storage has no reset, so it maps to distributed RAM. A push while full is dropped and sets a sticky overflow flag |
| `ld19_framer` | Finds the header, checks the CRC, recovers from errors and spreads the 12 points between the start and end angles |
| `scan_nearest` | Detects the end of each revolution and reports the nearest usable point (distance >= 20 mm) |

The CRC is polynomial `0x4D`, initial value 0, no reflection. The code comment says this gives the same result as the vendor's lookup table [4]:

```verilog
function automatic logic [7:0] crc8_update(input logic [7:0] crc, input logic [7:0] data);
    logic [7:0] c;
    c = crc ^ data;
    for (int i = 0; i < 8; i++) c = c[7] ? ((c << 1) ^ 8'h4D) : (c << 1);
    return c;
endfunction
```

*From [ld19_pkg.sv L21–26](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/ld19_pkg.sv#L21-L26).*

The framer has five states: HUNT_HEADER, HUNT_VERLEN, COLLECT, PREPARE and EMIT ([ld19_framer.sv L79–131](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/ld19_framer.sv#L79-L131)). The interesting part is what happens on a bad CRC. A `0x54 0x2C` pair can appear inside a payload, so a false header is possible. If we simply went back to hunting from the next new byte, we could skip over a real header that was already inside the failed packet. Instead, the framer replays bytes 1 to 46 of the failed packet from its buffer through the header hunt before reading any new byte from the FIFO.

Once a packet passes, PREPARE computes `diff * 5958` (5958/65536 ≈ 1/11), where `diff` is the end angle minus the start angle (mod 36,000), and EMIT adds it to a running offset. Point k is at `start + (k * diff * 5958 >> 16)`, wrapped at 36,000, so no divider is needed. EMIT outputs one point per clock for 12 clocks.

`scan_nearest` decides that a revolution has ended when the angle jumps back by more than 180 deg (`pt_angle + 18000 < prev_angle`). It then publishes the nearest distance, its angle and the point count for that revolution ([scan_nearest.sv L26–61](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/scan_nearest.sv#L26-L61)).

A watchdog in `slam_top` sets `no_data` if no CRC-good packet arrives for `CLK_HZ` clocks (1 s). This lights LD5 red and puts "LD19: no data" / "Check RX wiring" on the LCD ([slam_top.sv L225–240](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/slam_top.sv#L225-L240)).


### 2.3 Stage 2: IMU

The IMU runs with no CPU involvement. The register map is kept in one package, so another I2C IMU needs only a change there ([imu_config_pkg.sv](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/imu_config_pkg.sv)). The values committed are for the MPU-6050 [5]:

| Parameter | Value |
|---|---|
| `I2C_ADDR` | `0x68` |
| `WHOAMI_REG` / `WHOAMI_VALUE` | `0x75` / `0x68` |
| Set-up writes (`INIT_REG` = `INIT_VAL`) | `0x6B` = `0x00`, `0x1A` = `0x03`, `0x1B` = `0x00` (gyro ±250 deg/s, 131 LSB per deg/s), `0x1C` = `0x00` |
| Burst read | 14 bytes from `0x3B`, big-endian, gyro z at offset 12 |
| `SAMPLE_HZ` | 200 |
| `YAW_K_Q16` | 29,842,555 = round(2^48 / (360 x 131 x 200)), i.e. 131 LSB per deg/s at 200 Hz |
| `CAL_SAMPLES_LOG2` | 8 (256 samples to measure the bias) |
| `I2C_HZ` | 400,000 |

| Module | Job |
|---|---|
| `i2c_master` | One command at a time: START, STOP, WRITE or READ. Each bit takes four quarters of `QUARTER = ceil(CLK_HZ / (4 x I2C_HZ))` clocks, so the bus never runs faster than 400 kHz. It only pulls lines low or releases them (open drain) |
| `imu_sequencer` | Waits 100 ms after power-up, checks WHOAMI, writes the four set-up registers, then burst-reads 14 bytes every 5 ms |
| `gyro_yaw` | Averages the first 256 gyro-z samples to get the bias, then integrates `(gz - bias) x YAW_K_Q16 >>> 16` into a 32-bit angle where 2^32 is 360 deg |
| `timebase` | Free-running microsecond counter (instantiated, output unused since the PC link was removed) |

The master supports clock stretching. After releasing SCL it holds its timer at 0 until the synchronised SCL really is high ([i2c_master.sv L61–64](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/i2c_master.sv#L61-L64)).

The sequencer treats each transaction as a short program looked up from (sequence, step). If a write is not acknowledged, it sets a sticky `nack_err`, sends STOP, and starts again from the power-up wait, so the retry repeats the WHOAMI check:

```verilog
WAIT_DONE: if (done) begin
    if (op == OP_WRITE && !got_ack) begin
        nack_err <= 1'b1;
        state    <= ABORT;
    end else begin
...
ABORT_WAIT: if (done) state <= POWER_WAIT;
```

*From [imu_sequencer.sv L188–208](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/imu_sequencer.sv#L188-L208).*

If a sample tick arrives while a burst is still running, the sequencer queues it once. Any further ticks increment `missed_count`.

`gyro_yaw` uses two register stages: the first forms `rate = gz - bias`, and the second adds the 50-bit product, shifted right by 16, to `yaw` ([gyro_yaw.sv L36–56](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/gyro_yaw.sv#L36-L56)). The top 16 bits of `yaw` are a binary angle (65,536 = 360 deg), the same unit the SLAM stage uses.


### 2.4 Stage 3: SLAM

#### How is the work split between the CPU and hardware?

Each scan needs 7 x 49 = 343 window scores over about 110 points each, plus a sine/cosine multiply per point. On an RV32I CPU with no multiplier, we chose to do these loops in hardware. The decisions around them are simple, so we split the work:

- **Hardware (`slam_accel`)** does the heavy loops: rotate points, score a 7 x 7 window of offsets, and trace rays into the map.
- **The CPU** runs the SLAM loop. It predicts the heading from the gyro, tries 7 headings, decides whether to trust the best match, updates the pose, starts the map update and publishes the result.

The CPU program is [slam_cpu.hex](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/slam_cpu.hex): 89 RV32I instructions with no multiply. It keeps everything in registers, so `slam_system` gives the CPU only 256 bytes of data RAM ([slam_system.sv L51–57](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/slam_system.sv#L51-L57)).

#### Parameters

All tunables are in [slam_pkg.sv L4–27](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/slam_pkg.sv#L4-L27). The Python model is written to read these values from `slam_pkg.sv` (through `sv_params.py`) rather than keep its own copy. As committed this only works in Arjun's local `lidar/` layout: `sv_params.py` is only in `fpga/` and looks in `src/`, which has no `slam_pkg.sv` (section 5).

| Parameter | Value | Meaning |
|---|---|---|
| `GRID_BITS` | 8 | 256 x 256 map, origin at the centre |
| `CELL_SHIFT` | 5 | 32 mm cells, about 8.2 m x 8.2 m |
| `CELL_UNKNOWN` | 128 | Starting value of every cell |
| `CELL_HIT` / `CELL_MISS` | 40 / 6 | Added to the cell a beam ends in / taken from each cell it passes through. Cells saturate at 0 and 255 |
| `MIN_RANGE_MM` / `MAX_RANGE_MM` | 50 / 6000 | Points outside this range are ignored |
| `SCAN_CAP_LOG2` | 10 | Up to 1024 points per revolution |
| `ANGLE_STEPS` / `ANGLE_STEP` | 3 / 182 | 7 headings, 182 binary-angle units (about 1 deg) apart |
| `XY_STEPS` | 3 | 7 x 7 = 49 offsets, +/-3 cells |
| `MATCH_SUB_LOG2` | 2 | Matching uses every 4th point |
| `MIN_AVG_SCORE` | 140 | A match is accepted only if its score averages at least this per point |

#### Scan builder and rotator

`scan_builder` stores one revolution of points in one of two 1024-entry banks while the other bank is being processed. Each point is stored as {bearing, distance}. The bearing is the LD19 angle converted to a binary angle and negated (the LD19 turns clockwise), plus the gyro yaw *at the moment the point arrived*:

```verilog
assign wrapped      = have_prev && (32'(pt_angle) + 32'd18000 < 32'(prev_angle));
assign angle_scaled = 33'(pt_angle) * 33'(DEG_TO_BAM16);
assign theta_s      = -angle_scaled[31:16];
assign beta         = theta_s + yaw[31:16];
```

*From [scan_builder.sv L37–40](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/scan_builder.sv#L37-L40).*

The minus sign converts the LD19's clockwise angle to the counter-clockwise convention used by the gyro and the map. Adding the per-point yaw, then subtracting the end-of-revolution yaw through HEADING, refers every point to the robot's heading at the end of the revolution. This removes the skew from turning only. Movement during the revolution is not compensated. If a revolution ends while the core is still busy, the bank is overwritten and `overruns` is incremented.

`rotator` converts (angle, length) to (x, y) using a 1024-entry Q14 sine table (`sincos_q14.hex`), reading cos as `sin[i + 256]`. It is fully registered with a latency of 3 cycles ([rotator.sv](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/rotator.sv)).

#### Accelerator registers

The CPU reaches the accelerator through its I/O window at `0x0002_0000`, using `lw` and `sw` only ([slam_accel.sv L28–48](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/slam_accel.sv#L28-L48)).

| Offset | Access | Register |
|---|---|---|
| `0x100` | R | STATUS: bit 0 scan pending, bit 1 busy |
| `0x104` / `0x108` | R | Points in the pending scan / gyro yaw when it ended |
| `0x10C`, `0x110`, `0x114`, `0x118` | R | Best score, its x and y offset in cells, points scored |
| `0x120` to `0x12C` | R | `ANGLE_STEP`, `ANGLE_STEPS`, `MIN_AVG_SCORE`, `CELL_SHIFT`, so the program needs no copy |
| `0x140`, `0x144` | R/W | Pose x, y in mm, used by both commands and published |
| `0x148`, `0x14C`, `0x150` | R/W | Pose heading, score and matched flag (published only) |
| `0x154` | R/W | HEADING: added to each stored bearing. The CPU writes θ − SCAN_YAW_END, so each point lands at θ + (yaw(t) − yaw_end) − LD19 angle ([slam_model.py L107–117](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/tools/slam_model.py#L107-L117)) |
| `0x158` | W | CMD: 1 = match, 2 = map. Accepted only when idle with a scan pending |
| `0x15C` | W | PUBLISH: pulses `pose_valid` and releases the scan bank |

#### What the accelerator does

After reset, the accelerator spends 65,536 cycles writing `CELL_UNKNOWN` to every cell of the map, a 64 KB block RAM.

**CMD_MATCH** takes every 4th stored point, skips any outside 50–6000 mm, rotates the rest by HEADING and works out their map cells for the current pose. It then scores all 49 offsets with a pipeline of three register stages (read point; add offset and check grid; read map) that feeds an accumulator.

```verilog
v0 <= 1'b0;
v1 <= v0 && in_grid(sc_x) && in_grid(sc_y);
score_addr <= {sc_y[GRID_BITS-1:0], sc_x[GRID_BITS-1:0]};
v2 <= v1;
if (v2) sum <= sum + 32'(m_rdata);
```

*From [slam_accel.sv L339–343](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/slam_accel.sv#L339-L343).*

The best offset is replaced only on a strictly greater sum, so on a tie the first offset in search order wins ([slam_accel.sv L421–437](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/slam_accel.sv#L421-L437)). The model copies this order exactly.

**CMD_MAP** rotates every in-range point and traces a Bresenham line [2] from the robot's cell to the point's cell. Each cell is read, modified and written over 3 cycles. Cells along the ray lose `CELL_MISS` and the end cell gains `CELL_HIT`, both saturating:

```verilog
MODIFY: begin
    if (at_end) begin
        cell_new <= (m_rdata < 8'(255 - CELL_HIT)) ? m_rdata + 8'(CELL_HIT) : 8'd255;
        state    <= HIT_WR;
    end else begin
        cell_new <= (m_rdata > 8'(CELL_MISS)) ? m_rdata - 8'(CELL_MISS) : 8'd0;
        state    <= MISS_WR;
    end
end
```

*From [slam_accel.sv L460–468](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/slam_accel.sv#L460-L468).*

Every map write is also sent out on `map_wr_en/addr/data`, so the HDMI display can keep its own copy.

#### The CPU program

The source `slam_loop.s` is not in the repo; only the assembled hex is. The `slam_accel.sv` header and the Python model describe the same loop, which runs once per scan:

1. Wait for STATUS bit 0. Read the scan's end yaw and predict the heading as the last heading plus the yaw change since the last scan.
2. For the first scan, skip matching: the pose is (0, 0, 0).
3. Otherwise, for each of the 7 candidate headings θ (prediction +/-3 steps), write HEADING = θ − yaw_end, write CMD = 1, poll until not busy, and keep the best score with its heading and offset. HEADING is the candidate heading minus the scan's end yaw because every bearing already includes the gyro yaw, which would otherwise be counted twice.
4. Accept the best match if the points scored are non-zero and `score >= points x MIN_AVG_SCORE`. The multiply is done with shifts and adds. If accepted, move the heading and add the offset (in cells, shifted by `CELL_SHIFT`) to x and y. If not, keep the gyro prediction.
5. Write HEADING = θ − yaw_end (θ is the new heading) and CMD = 2, and poll until the map update is done.
6. Write the pose, score and matched flag, then PUBLISH with the scan index.

The accept rule in the golden model ([slam_model.py L128–135](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/tools/slam_model.py#L128-L135)):

```python
score = best[0]
if m > 0 and score >= m * P["MIN_AVG_SCORE"]:
    matched = 1
    self.theta = (theta_pred + best[1] * P["ANGLE_STEP"]) & M16
    self.x = s32(self.x + (best[2] << P["CELL_SHIFT"]))
    self.y = s32(self.y + (best[3] << P["CELL_SHIFT"]))
else:
    self.theta = theta_pred
```


### 2.5 Running SLAM on the pipelined CPU

`slam_system` instantiates the team CPU, `top.sv`. On the `LIDAR` branch this is our five-stage pipelined CPU [3], not the dual-issue CPU on `main`. In [`4619fd1`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4619fd167840c1e48b55bd78474ff1f31f1cda4f) Arjun copied the I/O decode from his single-cycle `top.sv` ([`0b4ae4e`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0b4ae4edb1a05d9b5b3efb2ad93794b99783a7df)) into the pipelined `rtl/top.sv`, keeping the single-cycle signal names (`alu_result`, `rd2`, `mem_write`), so it did not build. Yusen fixed this in [`36a0489`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/36a048916e2d9fea38385381368782cd06164045) by decoding I/O in the Memory stage:

```verilog
assign trigger_address = ex_result_m == 32'h00020000;
assign io_address = ex_result_m[31:16] == 16'h0002 && !trigger_address;
assign read_data_m = trigger_address ? {{(DATA_WIDTH - 1) {1'b0}}, trigger} : io_rdata;
assign io_addr = ex_result_m[15:0];
assign io_wdata = write_data_m;
assign io_we = mem_write_m && !rst && io_address;
```

*From [top.sv L46–51](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/top.sv#L46-L51).*

I/O accesses must not go through the data cache, or a polled STATUS register would keep returning its first value. The cache's write enable and `mem_access` both exclude `io_address` ([L247](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/top.sv#L247), [L251](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/top.sv#L251)). In writeback, `trigger_address_w <= trigger_address || io_address` selects the I/O value instead of the cache output ([L279](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/top.sv#L279)).

[`36a0489`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/36a048916e2d9fea38385381368782cd06164045) also copied Arjun's HDMI versions of `slam_top.sv`, `slam_accel.sv` and `lidar_pipeline.sv`, and `font8x16.hex`, from `src/` ([`cc98d48`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/cc98d4874114e94737e781ed042f34adbca0cb07)) into `rtl/` unchanged, so `git blame` shows Yusen for those lines.


### 2.6 Outputs: HDMI, LCD and LEDs

**Clocking.** One MMCM runs its VCO at 1000 MHz (125 MHz x 8). Output 0 divides by 40 to give the 25 MHz system and pixel clock. Output 1 divides by 8 to give the 125 MHz clock for the HDMI serialisers ([slam_top.sv L69–92](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/slam_top.sv#L69-L92)). Reset is held until the MMCM locks. BTN1 is debounced for 10 ms.

**HDMI** ([hdmi_video.sv](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/hdmi_video.sv), [tmds_encoder.sv](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/tmds_encoder.sv), [hdmi_serdes.sv](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/hdmi_serdes.sv)):

| Part | Detail |
|---|---|
| Timing | 640 x 480, 800 x 525 total, both syncs active low; 25 MHz pixel clock gives 59.5 Hz |
| Map | Left 512 columns, 2 x 2 pixels per cell, map rows 8 to 247 shown. White free, grey unknown, black occupied |
| Map copy | Its own 4-bit copy of the map (top 4 bits of each write), so it never competes with the accelerator for the map RAM |
| Robot | Red square at the pose, with a yellow dot 10 px away showing the nearest of 8 headings |
| Text | Right 128 columns, 16 x 30 characters from an 8 x 16 font (`font8x16.hex`, 96 characters), showing all three LCD pages |
| Encoding | TMDS as in DVI 1.0 [1]: transition minimising, then DC balance. DVI signalling only (no HDMI data islands or audio) |
| Serialiser | Per lane, a master and slave OSERDESE2 in 10:1 DDR mode, then OBUFDS |

**LCD.** `lcd_hd44780` is a 4-bit, write-only driver that rewrites both lines in a loop. BTN1 cycles through three pages ([slam_top.sv L330–375](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/slam_top.sv#L330-L375)):

| Page | Line 1 | Line 2 |
|---|---|---|
| LiDAR | `Near:   452 mm` | `At:  91.3 deg` |
| SLAM | `X+0123 Y-0045 cm` | `Hdg 123.4 #0042M` (M = matched, - = gyro only) |
| IMU | `Yaw 123.4 deg` | `Samples 12345`, or an IMU status message |

Numbers are converted with a sequential double-dabble `bin2bcd`, one bit per clock.

**LEDs** ([slam_top.sv L414–431](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/rtl/slam_top.sv#L414-L431)):

| LED | Meaning |
|---|---|
| LD0 | Toggles every revolution |
| LD1 | A CRC error was seen (sticky) |
| LD2 | The RX FIFO overflowed (sticky) |
| LD3 | A UART framing error was seen (sticky) |
| LD4 | Nearest distance: red < 300 mm, yellow < 1000 mm, green further |
| LD5 | Red = no LiDAR data, green = last scan matched, blue = IMU wrong ID or not ready |


### 2.7 Bugs fixed

| Problem | Fix |
|---|---|
| The I/O ports in the pipelined `top.sv` used single-cycle names (`alu_result`, `rd2`, `mem_write`), had a missing comma, and loads always returned `trigger` | Decode I/O from the Memory-stage signals and return `io_rdata` on I/O loads ([`36a0489`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/36a048916e2d9fea38385381368782cd06164045)) |
| I/O accesses went through the data cache | Exclude `io_address` from the cache's write enable and `mem_access` (same commit) |
| `slam_system` passed `.PROGRAM_FILE`, but the pipelined `top.sv` calls the parameter `INSTR_INIT_FILE` | Renamed in `rtl/slam_system.sv` (same commit). The copy in `src/` still has the old name |
| Vivado ran out of memory initialising the 128 KiB data memory | `split_data.tcl` writes one file per byte lane, and `data_mem.sv` loads these under `` `ifdef SYNTHESIS `` (same commit). This affects the 128 KiB benchmark configuration (`pynq_top`, which the same commit moved to the pipelined CPU); `slam_system` uses 256 bytes and no data file, so the SLAM build does not need the split files |
| The USB-serial PC link used Pmod JB pin 2 and a second UART | Replaced by the HDMI output: the `pc_tx` pin was removed in [`c743e13`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c743e13cb579137af9d71dc4ce2877bde0941b28), and the HDMI `slam_top` (`src/` in [`cc98d48`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/cc98d4874114e94737e781ed042f34adbca0cb07), copied to `rtl/` in [`36a0489`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/36a048916e2d9fea38385381368782cd06164045)) drops `pc_link` |

### 2.8 Repository layout

| Folder | Contents |
|---|---|
| `rtl/` | Everything Vivado builds: the LiDAR, IMU, SLAM, HDMI and CPU files, plus `sincos_q14.hex`, `slam_cpu.hex` and `font8x16.hex` |
| `fpga/` | `slam_top.xdc`, `use_slam.tcl` and `Benchmarking/split_data.tcl`, plus older scripts that are not part of the build. `sv_params.py`, which the Python models import, is only here |
| `tb/` | Testbenches, run scripts and Python golden models |
| `tools/` | Copies of `ld19_model.py`, `slam_model.py`, `hdmi_check.py` and `font_gen.py` |
| `src/` | Arjun's upload of the HDMI-era files. Identical to `rtl/` except `slam_system.sv` |

---

## 3. Schematic

```mermaid
flowchart LR
    LD19([LD19 LiDAR]) --> RX[uart_rx + FIFO]
    RX --> FR[ld19_framer]
    FR --> SN[scan_nearest]
    FR --> SB[scan_builder]
    IMU([MPU-6050]) <--> I2C[i2c_master + imu_sequencer]
    I2C --> GY[gyro_yaw]
    GY -. yaw .-> SB
    SB --> ACC[slam_accel]
    CPU[RISC-V CPU<br/>slam_cpu.hex] <-->|lw / sw at 0x0002_01xx| ACC
    ACC --> MAP[(Map RAM<br/>256 x 256)]
    MAP --> ACC
    ACC -. map writes .-> HD[hdmi_video + TMDS + OSERDES]
    SN -. text .-> LCD[LCD + LEDs<br/>LiDAR, pose, IMU text]
    ACC -. pose .-> HD
    ACC -. pose .-> LCD
    GY -. yaw .-> LCD
    LCD -. text .-> HD
    HD --> MON([Monitor])

    classDef crit fill:#FAECE7,stroke:#D85A30,stroke-width:2px,color:#4A1B0C
    class RX,FR,SB,ACC,MAP crit
    linkStyle 0,1,3,7,9 stroke:#D85A30,stroke-width:3px
```

Solid arrows show data. The highlighted path carries LiDAR points from the pin to the map. Dotted arrows show side inputs (the gyro yaw used to deskew each point) and the display outputs. The CPU never touches points directly: it only reads results and writes commands and the pose.

---

## 4. Testing & Verification

### 4.1 Testbenches

Every stage has a Python golden model that copies the RTL's integer arithmetic bit for bit, and a testbench that dumps what the hardware produced. The model then compares the two exactly.

| Test | Model / checker | What it checks |
|---|---|---|
| `tb/tb_slam_top.sv` (Stage 1, whole board top) | `tools/ld19_model.py` | Every point the framer emits, every revolution result and the LCD text. The stimulus is real 8N1 frames on `lidar_rx` |
| `tb/tb_imu.sv` (Stage 2) | `tb/imu_model.py` | Every sample read over I2C, the gyro bias and every yaw value. The SV side checks that the set-up registers were written and the injected NACKs were reported |
| `tb/tb_slam_core.sv` (Stage 3) | `tools/slam_model.py` | Every published pose and all 65,536 map cells |
| `tb/tb_hdmi.sv` | `tools/hdmi_check.py` | Decodes every TMDS symbol as a monitor would. Checks DC balance, 800 x 525 timing, 96-clock hsync, 640-pixel lines, and the map, robot, heading dot and text pixels |

The stimulus deliberately includes faults:

| Test | Faults injected |
|---|---|
| LiDAR | 29 bytes of garbage with false headers before the first packet; a valid packet with `0x54 0x2C` inside its payload; a packet with one flipped bit (CRC fails); a packet cut off after 20 bytes ([ld19_model.py L134–153](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/tools/ld19_model.py#L134-L153)) |
| IMU | The slave model ignores its address for the first 2 transactions, and stretches SCL for 500 ns after every third byte it sends. The testbench shortens the timing (CLK_HZ 8 MHz, 16-sample calibration, 2,000-clock power-up wait; [tb_imu.sv L7–11](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/tb/tb_imu.sv#L7-L11)), so 16 of the 120 samples go to the bias and 104 give yaw values ([tb_imu.sv L85–92](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/tb/tb_imu.sv#L85-L92), [L117–139](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/tb/tb_imu.sv#L117-L139)) |
| SLAM | A 4.0 x 3.2 m room with 3 boxes; the robot moves 40 mm forward, 12 mm sideways and turns 2 deg per scan; the gyro drifts 0.4 deg per scan; +/-4 mm range noise. 12 scans of 450 points |

The runners are `tb/run_sim.sh`, `run_imu_sim.sh`, `run_slam_sim.sh` and `run_hdmi_sim.sh`; `tb/run_all.sh` runs all four and looks for `ALL PASS`. As committed, these scripts use Arjun's local folder layout (`lidar/src`, `lidar/tools`, `lidar/sw/build.sh`), which does not exist in the repo. `run_sim.sh` and `run_slam_sim.sh` also list the single-cycle CPU files (`alu.sv`, `pc.sv`, `mux.sv`, `sign_extend.sv`, ...) instead of the pipelined CPU's files (`cache.sv`, the four `*_register.sv` files, `hazard_unit.sv`). They do not run without changing the paths (section 5).

### 4.2 Results

The repo has no committed logs. For this write-up we compiled the committed files at [`7af2da1`](https://github.com/Isam-Ilyas29/RISC-V-Team12/tree/7af2da182c000ea73ef040f687db2fa78e3ec22f) by hand with Vivado 2026.1 `xvlog`/`xelab`/`xsim`, using `rtl/` with the pipelined `top.sv`, and ran each model's `check`. To run the models we put `fpga/sv_params.py` on the Python path and copied `rtl/slam_pkg.sv` and `rtl/imu_config_pkg.sv` into `src/`. We did not re-run the HDMI test.

| Test | Result |
|---|---|
| LiDAR (`tb_slam_top`) | 4,702 bytes received, 98 good packets, 4 CRC errors, 0 framing errors. **ALL PASS**: 1,176 framer points, 2 revolutions and the LCD text match |
| IMU (`tb_imu`) | WHOAMI read `0x68`, NACKs reported and retried, set-up registers written. 120 samples, 0 missed periods, 560 clock stretches, bias 38. **ALL PASS**: 120 samples, bias and 104 yaw values match |
| SLAM (`tb_slam_core`) | **ALL PASS**: 12 poses match, all 65,536 cells match (11,043 mapped). 0 overruns |

SLAM per-scan output (extract):

| Scan | x, y (mm) | Heading (deg) | Score | Status | Cycles |
|---|---|---|---|---|---|
| 0 | 0, 0 | 0.00 | 0 | first scan (map frame) | 71,666 |
| 1 | 32, 0 | 2.40 | 18,036 | matched | 117,428 |
| 11 | 384, 192 | 22.40 | 27,120 | matched | 118,868 |

| | Gyro only | SLAM |
|---|---|---|
| Heading at scan 11 (truth 22.00 deg) | 26.40 deg | **22.40 deg** |
| Heading error | 4.40 deg | **0.40 deg** |

Scans 1 to 11 were all accepted as matches. The position at scan 11 is 24 mm (x) and 13 mm (y) from the model's truth of (408, 205) mm, less than one 32 mm cell. The longest scan, 118,868 cycles, would take 4.75 ms at 25 MHz*. That is well inside the 100 ms revolution of the simulated LD19 (3,600 deg/s in `ld19_model.py`), and the testbench saw no overruns.

\* Calculated from the simulated cycle count, not measured on the board.

### 4.3 Demo videos

The board recordings were committed by Phalgun in [`f594c8f`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/f594c8f7a2588199baa77655fd4fa695b8f2d3c1) and renamed by Arjun through the GitHub web editor ([`e528d3b`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/e528d3b33e4a8f9cc0a4e29204117ec2be8d9a35), [`d889c70`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/d889c70977e9f7d62fafd85b9a0da4e4258df3e0), [`88d6f02`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/88d6f0274c3dbe02d4c135292f63c1091ba6f491), [`7af2da1`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/7af2da182c000ea73ef040f687db2fa78e3ec22f)). The renamed files at the branch tip are 2-byte placeholders, not videos. The links below point at the originals:

| Video | Renamed to | Size |
|---|---|---|
| [LIDART3.mp4](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/f594c8f7a2588199baa77655fd4fa695b8f2d3c1/tb/videos/LIDART3.mp4) | `LIDAR.mp4` | 13.4 MB |
| [LIDART2.mp4](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/f594c8f7a2588199baa77655fd4fa695b8f2d3c1/tb/videos/LIDART2.mp4) | `IMU_Test.mp4` | 8.5 MB |
| [LIDART5.mp4](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/f594c8f7a2588199baa77655fd4fa695b8f2d3c1/tb/videos/LIDART5.mp4) | `SLAM.mp4` | 5.1 MB |

LIDART1 (renamed `FPGA_Benchmark.mp4`) is the CPU benchmark run, not LiDAR, and is also on `main` ([`854852d`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/854852d68e8732a9372d923a77661bb54343ebd2)); LIDART4 was deleted by Arjun in [`9f0e560`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/9f0e5604b56a72387651b985f885d7e7688c1e80).

### 4.4 Building for the board

The committed build flow is Yusen's [use_slam.tcl](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/fpga/use_slam.tcl). It switches an open Vivado project to the SLAM design:

```tcl
foreach f [glob [file join $slam_rtl_dir *.sv]] {
    if {[string match tb_* [file tail $f]]} { continue }
    if {[llength [get_files -quiet $f]] == 0} { add_files -norecurse $f }
    set_property file_type SystemVerilog [get_files $f]
}
```

*From [use_slam.tcl L10–14](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/7af2da182c000ea73ef040f687db2fa78e3ec22f/fpga/use_slam.tcl#L10-L14).*

It then adds the three `.hex` files as memory initialisation files, enables only `slam_top.xdc`, clears the generics and sets `slam_top` as the top module. Run `source <path>/fpga/use_slam.tcl` in the Tcl console, then reset and rerun synthesis. To go back to the benchmark design, source `fpga/Benchmarking/add_to_project.tcl` and swap the XDC files back.

The repo has no timing or utilisation report for `slam_top`.

---

## 5. Future Improvements

| Limitation | Next step |
|---|---|
| The run scripts point at `lidar/src`, `lidar/tools` and `lidar/sw`, which are not in the repo. The models import `sv_params`, which is only in `fpga/` and reads `src/slam_pkg.sv`, which is only in `rtl/` | Rewrite them for `rtl/`, `tb/` and `tools/`, and remove the duplicate `src/`, `tools/` and `rtl/tb_*` copies |
| The CPU program source (`slam_loop.s`) is not committed. `fpga/build.sh` is its assembler script, but it cannot run from `fpga/`, and its 512-byte limit is from the single-cycle CPU (the pipelined `top.sv` has 4 KiB of instruction memory) | Commit the source and build script so `slam_cpu.hex` can be rebuilt |
| The demo videos at the branch tip are empty placeholders | Restore them from `f594c8f` |
| `pc_link.sv`, `uart_tx.sv`, `pc_link.py` and `lidar_viewer.py` are still in the repo but unused; `use_slam.tcl` still adds the `.sv` files to the project | Delete them, or bring the link back on a spare Pmod pin |
| Comments in `slam_top.sv` and `slam_system.sv` still say the single-cycle CPU sets the 25 MHz clock | Update them, and record a timing report for the pipelined build |
| The SLAM integration is only on `LIDAR`; `main` runs a different (dual-issue) CPU. `main`'s `top.sv` was replaced in [`354f34b`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/354f34b92b7b379b241e572741d2f49a8e892145) and has no `io_*` ports | Port the Memory-stage I/O decode to `main`'s CPU and merge |
| The map is fixed at 8.2 m x 8.2 m around the start point, and only +/-3 cells and +/-3 deg are searched per scan | A larger or scrolling map, and a coarse-to-fine search for faster motion |
| Matching only compares each scan to the map, so errors build up | Loop closure |
| IMU and SLAM results are from simulation only; the I2C test uses a behavioural slave, not a real MPU-6050 | Record board results alongside the videos |

---

## 6. Credits

| Part | Who | Commits |
|---|---|---|
| LiDAR (Stage 1) and IMU (Stage 2) | Designed and written by Arjun | [`0b4ae4e`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0b4ae4edb1a05d9b5b3efb2ad93794b99783a7df), [`4619fd1`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4619fd167840c1e48b55bd78474ff1f31f1cda4f) |
| SLAM topology | Arjun together with AI | |
| SLAM core: matcher, map update, accelerator, CPU program | Written with heavy AI assistance, committed by Arjun | [`0b4ae4e`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0b4ae4edb1a05d9b5b3efb2ad93794b99783a7df), [`4619fd1`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4619fd167840c1e48b55bd78474ff1f31f1cda4f), [`01fed10`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/01fed10c1568f5ee2c0ef97be3155f67ddf4efc5), [`cc98d48`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/cc98d4874114e94737e781ed042f34adbca0cb07) |
| SLAM testbench and golden model (`tb_slam_core.sv`, `slam_model.py`) | Written by Claude, committed by Arjun | [`01fed10`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/01fed10c1568f5ee2c0ef97be3155f67ddf4efc5), [`cc98d48`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/cc98d4874114e94737e781ed042f34adbca0cb07) |
| LiDAR and IMU testbenches, run scripts and golden models (`tb_slam_top.sv`, `tb_imu.sv`, `run_*.sh`, `ld19_model.py`, `imu_model.py`) | Written by Claude to test Arjun's LiDAR and IMU blocks, committed by Arjun | [`01fed10`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/01fed10c1568f5ee2c0ef97be3155f67ddf4efc5) |
| Board top level (`slam_top.sv`, LCD pages, LEDs) | Arjun | [`0b4ae4e`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0b4ae4edb1a05d9b5b3efb2ad93794b99783a7df), [`4619fd1`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4619fd167840c1e48b55bd78474ff1f31f1cda4f) |
| HD44780 LCD driver (`lcd_hd44780.sv`) | Written by Claude, committed by Arjun | [`4619fd1`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4619fd167840c1e48b55bd78474ff1f31f1cda4f) |
| HDMI output, its testbench and checker (`tb_hdmi.sv`, `hdmi_check.py`, `font_gen.py`) | Written by Claude Code at Arjun's request, committed by Arjun | [`2837135`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/283713550f37d08b4d5036843bbba06b45bbeebd), [`f5bf3ab`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/f5bf3ab70a794cd370cfc5006f53daf2702d9028), [`0aa6f39`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0aa6f39fbde13e0b933622bbc74bd10c74dd1be3), [`c743e13`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/c743e13cb579137af9d71dc4ce2877bde0941b28), [`cc98d48`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/cc98d4874114e94737e781ed042f34adbca0cb07) |
| Integration with the pipelined CPU, Vivado flow | Yusen. This commit also copied Arjun's HDMI files from `src/` into `rtl/`, so `git blame` shows Yusen for them | [`36a0489`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/36a048916e2d9fea38385381368782cd06164045) (on `LIDAR` only) |
| Board recordings | Committed by Phalgun; renamed by Arjun | [`f594c8f`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/f594c8f7a2588199baa77655fd4fa695b8f2d3c1), [`e528d3b`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/e528d3b33e4a8f9cc0a4e29204117ec2be8d9a35), [`d889c70`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/d889c70977e9f7d62fafd85b9a0da4e4258df3e0), [`88d6f02`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/88d6f0274c3dbe02d4c135292f63c1091ba6f491), [`7af2da1`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/7af2da182c000ea73ef040f687db2fa78e3ec22f) |

Git shows only who committed each file (`%an` is Arjun Dangui for every Arjun commit above), not who wrote it; the authorship split above is as Arjun gives it.

---

## 7. References

1. Digital Display Working Group, *Digital Visual Interface (DVI), Revision 1.0*, 1999. Section 3.2.2 (TMDS encoding) and section 3.3.3 (decoding).
2. J. E. Bresenham, "Algorithm for computer control of a digital plotter," *IBM Systems Journal*, vol. 4, no. 1, pp. 25–30, 1965.
3. S. L. Harris and D. Harris, *Digital Design and Computer Architecture: RISC-V Edition*, Morgan Kaufmann, 2021.
4. LDROBOT, *LD19 Development Manual* (packet format and CRC-8).
5. InvenSense, *MPU-6000 and MPU-6050 Register Map and Descriptions*, RM-MPU-6000A-00.
