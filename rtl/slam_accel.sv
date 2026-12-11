// SLAM accelerator, driven by the RISC-V CPU through memory-mapped registers.
//
// The CPU (lidar/sw/slam_loop.s) runs the SLAM loop for each scan:
//   1. Wait for SCAN_PENDING, read the scan's end-of-revolution yaw and predict
//      the heading from the gyro.
//   2. For each heading candidate around the prediction: write HEADING and
//      CMD_MATCH, wait for BUSY to clear, read the best score and offset.
//      (Skipped for the first scan, which defines the map frame.)
//   3. Decide: accept the best match if it averages at least MIN_AVG_SCORE per
//      point, else keep the prediction. Update the pose registers.
//   4. Write HEADING and CMD_MAP, wait for BUSY to clear.
//   5. Write the pose to publish, then PUBLISH (pose_valid; releases the scan).
//
// This hardware does the parts that touch every point or every map cell:
//   CMD_MATCH  rotate every 2^MATCH_SUB_LOG2-th point by HEADING, place it at
//              POSE_X/POSE_Y in map cells, then score every x/y offset in a
//              (2*XY_STEPS+1)^2 window by summing the map cells the points land
//              on. Keeps the highest (the first one found, in the order dy, dx).
//   CMD_MAP    trace a Bresenham ray from the robot's cell to each point's cell
//              (points rotated by HEADING); cells along the ray lose CELL_MISS,
//              the end cell gains CELL_HIT (saturating), 3 cycles per cell.
//
// The map is one 64 KB block RAM (one byte per cell), cleared to CELL_UNKNOWN
// after reset. While no scan is being processed (map_idle), map_rd_addr reads
// it, with the data on map_rd_data one cycle later. CPU + accelerator together
// are bit-exact with slam_model.py.
//
// Registers, as offsets in the CPU's I/O window at 0x0002_0000 (lw / sw only):
//   0x100 R   STATUS        bit 0 SCAN_PENDING, bit 1 BUSY
//   0x104 R   SCAN_COUNT    points in the pending scan
//   0x108 R   SCAN_YAW_END  gyro yaw[31:16] when the revolution ended
//   0x10C R   MATCH_SCORE   best score of the last CMD_MATCH
//   0x110 R   MATCH_DX      its x offset in cells, signed
//   0x114 R   MATCH_DY      its y offset in cells, signed
//   0x118 R   MATCH_POINTS  points scored by the last CMD_MATCH
//   0x120 R   ANGLE_STEP    } slam_pkg parameters, so the program never
//   0x124 R   ANGLE_STEPS   } needs its own copy
//   0x128 R   MIN_AVG_SCORE }
//   0x12C R   CELL_SHIFT    }
//   0x140 R/W POSE_X        mm, used by both commands and published
//   0x144 R/W POSE_Y        mm
//   0x148 R/W POSE_THETA    binary angle, published only
//   0x14C R/W POSE_SCORE    published only
//   0x150 R/W POSE_MATCHED  published only
//   0x154 R/W HEADING       binary angle added to each point's bearing
//   0x158 W   CMD           1 = CMD_MATCH, 2 = CMD_MAP (only while a scan is
//                           pending and the accelerator is idle)
//   0x15C W   PUBLISH       data = pose index: pulses pose_valid, releases the scan
module slam_accel
    import slam_pkg::*;
#(
    parameter string SIN_FILE = "sincos_q14.hex"
) (
    input  logic        clk,
    input  logic        rst,

    // From scan_builder
    output logic        ready,
    input  logic        scan_start,
    input  logic        scan_bank,
    input  logic [SCAN_CAP_LOG2:0] scan_count,
    input  logic [15:0] scan_yaw_end,
    output logic [SCAN_CAP_LOG2:0] scan_rd_addr,
    input  logic [31:0] scan_rd_data,

    // CPU registers
    input  logic [15:0] io_addr,
    input  logic [31:0] io_wdata,
    input  logic        io_we,
    output logic [31:0] io_rdata,

    // Pose, published by the CPU after each scan
    output logic               pose_valid,
    output logic        [15:0] pose_index,
    output logic signed [31:0] pose_x,      // mm
    output logic signed [31:0] pose_y,      // mm
    output logic        [15:0] pose_theta,  // binary angle
    output logic        [31:0] pose_score,
    output logic               pose_matched,

    // Map read port (valid while map_idle)
    output logic        map_idle,
    input  logic [2*GRID_BITS-1:0] map_rd_addr,
    output logic [7:0]  map_rd_data,

    // Every map write, for a copy (the HDMI display)
    output logic        map_wr_en,
    output logic [2*GRID_BITS-1:0] map_wr_addr,
    output logic [7:0]  map_wr_data
);

    localparam int SUB     = 1 << MATCH_SUB_LOG2;
    localparam int ROT_CAP = (1 << SCAN_CAP_LOG2) / SUB;
    localparam int AW      = 2 * GRID_BITS;

    // Register offsets
    localparam logic [15:0] R_STATUS = 16'h100, R_SCAN_COUNT = 16'h104, R_SCAN_YAW = 16'h108,
                            R_M_SCORE = 16'h10C, R_M_DX = 16'h110, R_M_DY = 16'h114,
                            R_M_POINTS = 16'h118, R_ANGLE_STEP = 16'h120, R_ANGLE_STEPS = 16'h124,
                            R_MIN_AVG = 16'h128, R_CELL_SHIFT = 16'h12C,
                            R_POSE_X = 16'h140, R_POSE_Y = 16'h144, R_POSE_THETA = 16'h148,
                            R_POSE_SCORE = 16'h14C, R_POSE_MATCHED = 16'h150, R_HEADING = 16'h154,
                            R_CMD = 16'h158, R_PUBLISH = 16'h15C;
    localparam logic [31:0] CMD_MATCH = 32'd1, CMD_MAP = 32'd2;

    typedef enum logic [3:0] {
        CLEAR, IDLE, ANGLE, RD, RD_WAIT, ROT_WAIT, CELL, SCORE, COMPARE,
        MAP_INIT, RAY_INIT, TRACE, MODIFY, MISS_WR, HIT_WR
    } state_t;
    state_t state;

    // ------------------------------------------------------------
    // Memories
    // ------------------------------------------------------------
    // Map
    logic [7:0]    map_mem[GRID*GRID];
    logic [AW-1:0] m_addr;
    logic          m_we;
    logic [7:0]    m_wdata, m_rdata;
    always_ff @(posedge clk) begin
        if (m_we) map_mem[m_addr] <= m_wdata;
        m_rdata <= map_mem[m_addr];
    end
    assign map_rd_data = m_rdata;
    assign map_wr_en   = m_we;
    assign map_wr_addr = m_addr;
    assign map_wr_data = m_wdata;

    // Rotated points of the current heading: {cy, cx}
    logic [31:0] rot_mem[ROT_CAP];
    logic [$clog2(ROT_CAP)-1:0] rb_waddr, rb_raddr;
    logic        rb_we;
    logic [31:0] rb_wdata, rb_rdata;
    always_ff @(posedge clk) begin
        if (rb_we) rot_mem[rb_waddr] <= rb_wdata;
        rb_rdata <= rot_mem[rb_raddr];
    end

    // ------------------------------------------------------------
    // Rotator
    // ------------------------------------------------------------
    logic               rot_in_valid, rot_out_valid;
    logic        [15:0] rot_phi;
    logic signed [31:0] px, py;
    rotator #(.SIN_FILE(SIN_FILE)) rot (
        .clk, .in_valid(rot_in_valid), .len(scan_rd_data[15:0]), .phi(rot_phi),
        .out_valid(rot_out_valid), .px, .py
    );

    // ------------------------------------------------------------
    // State
    // ------------------------------------------------------------
    // The pending scan, from scan_builder until the CPU publishes its pose
    logic                   pending, bank;
    logic [SCAN_CAP_LOG2:0] count, k;
    logic [15:0]            yaw_end;
    logic [15:0]            heading;          // CPU register
    logic                   mapping;          // Point loop is in the map phase
    logic [AW-1:0]          clear_addr;

    assign ready    = (state == IDLE) && !pending;
    assign map_idle = ready;

    // Matcher
    logic signed [2:0]  sdx, sdy;             // -3..3 (XY_STEPS <= 3)
    logic [$clog2(ROT_CAP):0] rcount, issue;
    logic               v0, v1, v2;
    logic [AW-1:0]      score_addr;
    logic [31:0]        sum, best_score;
    logic               best_valid;
    logic signed [2:0]  best_dx, best_dy;

    // Mapper (Bresenham). Cells are 16-bit, so the error term fits in 20 bits.
    logic signed [15:0] rx, ry, cx, cy, ex, ey;
    logic signed [19:0] bdx, bdy, err;
    logic signed [15:0] sx, sy;
    logic [7:0]         cell_new;             // Updated cell value, registered in MODIFY

    // Point fields
    logic [15:0] p_beta, p_dist;
    logic        p_in_range;
    assign p_beta     = scan_rd_data[31:16];
    assign p_dist     = scan_rd_data[15:0];
    assign p_in_range = (p_dist >= 16'(MIN_RANGE_MM)) && (p_dist <= 16'(MAX_RANGE_MM));

    // Cell of the rotated point: ((pose + p) >>> CELL_SHIFT) + ORIGIN, as 16 bits.
    // Computed as (pose + p + (ORIGIN << CELL_SHIFT)) >>> CELL_SHIFT, which is the
    // same, registered in ROT_WAIT and used in CELL.
    logic signed [31:0] wx_q, wy_q;
    logic signed [15:0] pcx, pcy;
    assign pcx = 16'(wx_q >>> CELL_SHIFT);
    assign pcy = 16'(wy_q >>> CELL_SHIFT);

    function automatic logic in_grid(input logic signed [16:0] v);
        return v >= 0 && v < GRID;
    endfunction

    // Score pipeline stage 1: the offset cell of a stored point
    logic signed [16:0] sc_x, sc_y;
    assign sc_x = 17'($signed(rb_rdata[15:0])) + 17'(sdx);
    assign sc_y = 17'($signed(rb_rdata[31:16])) + 17'(sdy);

    // Bresenham step
    logic signed [20:0] e2;
    logic signed [19:0] err_n;
    logic signed [15:0] cx_n, cy_n;
    logic               step_x, step_y;
    always_comb begin
        e2     = 21'(err) <<< 1;
        step_x = (e2 >= 21'(bdy));
        step_y = (e2 <= 21'(bdx));
        err_n  = err + (step_x ? bdy : 20'sd0) + (step_y ? bdx : 20'sd0);
        cx_n   = step_x ? cx + sx : cx;
        cy_n   = step_y ? cy + sy : cy;
    end

    logic cur_in_grid, at_end;
    assign cur_in_grid = in_grid(17'(cx)) && in_grid(17'(cy));
    assign at_end      = (cx == ex) && (cy == ey);

    // Next point in the loop
    logic [SCAN_CAP_LOG2:0] k_next;
    assign k_next = k + (mapping ? (SCAN_CAP_LOG2+1)'(1) : (SCAN_CAP_LOG2+1)'(SUB));

    // ------------------------------------------------------------
    // CPU register reads (no side effects)
    // ------------------------------------------------------------
    always_comb begin
        case (io_addr)
            R_STATUS:       io_rdata = {30'b0, state != IDLE, pending};
            R_SCAN_COUNT:   io_rdata = 32'(count);
            R_SCAN_YAW:     io_rdata = 32'(yaw_end);
            R_M_SCORE:      io_rdata = best_score;
            R_M_DX:         io_rdata = 32'(best_dx);
            R_M_DY:         io_rdata = 32'(best_dy);
            R_M_POINTS:     io_rdata = 32'(rcount);
            R_ANGLE_STEP:   io_rdata = 32'(ANGLE_STEP);
            R_ANGLE_STEPS:  io_rdata = 32'(ANGLE_STEPS);
            R_MIN_AVG:      io_rdata = 32'(MIN_AVG_SCORE);
            R_CELL_SHIFT:   io_rdata = 32'(CELL_SHIFT);
            R_POSE_X:       io_rdata = pose_x;
            R_POSE_Y:       io_rdata = pose_y;
            R_POSE_THETA:   io_rdata = 32'(pose_theta);
            R_POSE_SCORE:   io_rdata = pose_score;
            R_POSE_MATCHED: io_rdata = 32'(pose_matched);
            R_HEADING:      io_rdata = 32'(heading);
            default:        io_rdata = 32'b0;
        endcase
    end

    logic cmd_match, cmd_map;
    assign cmd_match = io_we && io_addr == R_CMD && io_wdata == CMD_MATCH;
    assign cmd_map   = io_we && io_addr == R_CMD && io_wdata == CMD_MAP;

    // ------------------------------------------------------------
    // Memory port muxes
    // ------------------------------------------------------------
    always_comb begin
        scan_rd_addr = {bank, k[SCAN_CAP_LOG2-1:0]};
        rot_in_valid = (state == RD_WAIT) && p_in_range;
        rot_phi      = p_beta + heading;
        rb_we        = (state == CELL) && !mapping;
        rb_waddr     = rcount[$clog2(ROT_CAP)-1:0];
        rb_wdata     = {pcy, pcx};
        rb_raddr     = issue[$clog2(ROT_CAP)-1:0];

        m_we    = 1'b0;
        m_wdata = 8'(CELL_UNKNOWN);
        case (state)
            CLEAR:   begin m_addr = clear_addr; m_we = 1'b1; end
            SCORE:   m_addr = score_addr;
            TRACE, MODIFY: m_addr = {cy[GRID_BITS-1:0], cx[GRID_BITS-1:0]};
            MISS_WR, HIT_WR: begin
                m_addr  = {cy[GRID_BITS-1:0], cx[GRID_BITS-1:0]};
                m_we    = 1'b1;
                m_wdata = cell_new;
            end
            default: m_addr = map_rd_addr;
        endcase
    end

    // ------------------------------------------------------------
    // CPU register writes and the scan hand-over
    // ------------------------------------------------------------
    always_ff @(posedge clk) begin
        pose_valid <= 1'b0;
        if (rst) begin
            pending      <= 1'b0;
            bank         <= 1'b0;
            count        <= '0;
            yaw_end      <= '0;
            heading      <= '0;
            pose_index   <= '0;
            pose_x       <= '0;
            pose_y       <= '0;
            pose_theta   <= '0;
            pose_score   <= '0;
            pose_matched <= 1'b0;
        end else begin
            if (scan_start && ready) begin
                pending <= 1'b1;
                bank    <= scan_bank;
                count   <= scan_count;
                yaw_end <= scan_yaw_end;
            end
            if (io_we) begin
                case (io_addr)
                    R_POSE_X:       pose_x       <= io_wdata;
                    R_POSE_Y:       pose_y       <= io_wdata;
                    R_POSE_THETA:   pose_theta   <= io_wdata[15:0];
                    R_POSE_SCORE:   pose_score   <= io_wdata;
                    R_POSE_MATCHED: pose_matched <= io_wdata[0];
                    R_HEADING:      heading      <= io_wdata[15:0];
                    R_PUBLISH: if (pending) begin
                        pose_valid <= 1'b1;
                        pose_index <= io_wdata[15:0];
                        pending    <= 1'b0;
                    end
                    default: ;
                endcase
            end
        end
    end

    // ------------------------------------------------------------
    // Sequencer
    // ------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (rst) begin
            state      <= CLEAR;
            clear_addr <= '0;
            best_score <= '0;
            best_dx    <= '0;
            best_dy    <= '0;
            rcount     <= '0;
            v0 <= 1'b0; v1 <= 1'b0; v2 <= 1'b0;
        end else begin
            // Score pipeline (runs in SCORE): read point -> offset cell -> read map -> add
            v0 <= 1'b0;
            v1 <= v0 && in_grid(sc_x) && in_grid(sc_y);
            score_addr <= {sc_y[GRID_BITS-1:0], sc_x[GRID_BITS-1:0]};
            v2 <= v1;
            if (v2) sum <= sum + 32'(m_rdata);

            case (state)
                CLEAR: begin
                    clear_addr <= clear_addr + 1'b1;
                    if (&clear_addr) state <= IDLE;
                end

                IDLE: begin
                    if (pending && cmd_match) state <= ANGLE;
                    if (pending && cmd_map)   state <= MAP_INIT;
                end

                // ---------------- Matching (one heading) ----------------
                ANGLE: begin
                    k          <= '0;
                    rcount     <= '0;
                    mapping    <= 1'b0;
                    sdx        <= -3'(XY_STEPS);
                    sdy        <= -3'(XY_STEPS);
                    issue      <= '0;
                    sum        <= '0;
                    best_valid <= 1'b0;
                    state      <= (count == 0) ? SCORE : RD;
                end

                RD: state <= RD_WAIT;            // Scan RAM read in flight

                RD_WAIT: begin
                    if (p_in_range) state <= ROT_WAIT;
                    else if (k_next >= count) begin
                        k     <= k_next;
                        state <= mapping ? IDLE : SCORE;
                    end else begin
                        k     <= k_next;
                        state <= RD;
                    end
                end

                ROT_WAIT: if (rot_out_valid) begin
                    wx_q  <= pose_x + px + (ORIGIN <<< CELL_SHIFT);
                    wy_q  <= pose_y + py + (ORIGIN <<< CELL_SHIFT);
                    state <= CELL;
                end

                CELL: begin
                    if (!mapping) begin
                        rcount <= rcount + 1'b1;          // Stored by rb_we this cycle
                        k      <= k_next;
                        state  <= (k_next >= count) ? SCORE : RD;
                    end else begin
                        // Start the ray from the robot to this point
                        ex  <= pcx;
                        ey  <= pcy;
                        cx  <= rx;
                        cy  <= ry;
                        bdx <= (pcx >= rx) ? 20'(pcx) - 20'(rx) : 20'(rx) - 20'(pcx);
                        bdy <= (pcy >= ry) ? 20'(ry) - 20'(pcy) : 20'(pcy) - 20'(ry);
                        sx  <= (pcx >= rx) ? 16'sd1 : -16'sd1;
                        sy  <= (pcy >= ry) ? 16'sd1 : -16'sd1;
                        state <= RAY_INIT;
                    end
                end

                RAY_INIT: begin
                    err   <= bdx + bdy;
                    state <= TRACE;
                end

                SCORE: begin
                    if (issue < rcount) begin
                        v0    <= 1'b1;
                        issue <= issue + 1'b1;
                    end else if (!v0 && !v1 && !v2) begin
                        state <= COMPARE;
                    end
                end

                COMPARE: begin
                    if (!best_valid || sum > best_score) begin
                        best_valid <= 1'b1;
                        best_score <= sum;
                        best_dx    <= sdx;
                        best_dy    <= sdy;
                    end
                    issue <= '0;
                    sum   <= '0;
                    state <= SCORE;
                    if (sdx != 3'(XY_STEPS)) sdx <= sdx + 1'b1;
                    else begin
                        sdx <= -3'(XY_STEPS);
                        if (sdy != 3'(XY_STEPS)) sdy <= sdy + 1'b1;
                        else state <= IDLE;       // Window done: results for the CPU
                    end
                end

                // ---------------- Mapping ----------------
                MAP_INIT: begin
                    rx      <= 16'((pose_x >>> CELL_SHIFT) + ORIGIN);
                    ry      <= 16'((pose_y >>> CELL_SHIFT) + ORIGIN);
                    k       <= '0;
                    mapping <= 1'b1;
                    state   <= (count == 0) ? IDLE : RD;
                end

                TRACE: begin
                    if (at_end) state <= cur_in_grid ? MODIFY : next_point();
                    else if (cur_in_grid) state <= MODIFY;    // Map read in flight
                    else begin
                        cx  <= cx_n;
                        cy  <= cy_n;
                        err <= err_n;
                    end
                    if (at_end && !cur_in_grid) k <= k_next;
                end

                // Read-modify-write of one cell over three cycles (read, modify, write)
                MODIFY: begin
                    if (at_end) begin
                        cell_new <= (m_rdata < 8'(255 - CELL_HIT)) ? m_rdata + 8'(CELL_HIT) : 8'd255;
                        state    <= HIT_WR;
                    end else begin
                        cell_new <= (m_rdata > 8'(CELL_MISS)) ? m_rdata - 8'(CELL_MISS) : 8'd0;
                        state    <= MISS_WR;
                    end
                end

                MISS_WR: begin
                    cx    <= cx_n;
                    cy    <= cy_n;
                    err   <= err_n;
                    state <= TRACE;
                end

                HIT_WR: begin
                    k     <= k_next;
                    state <= next_point();
                end

                default: state <= IDLE;
            endcase
        end
    end

    // After a ray: the next point, or done
    function automatic state_t next_point();
        return (k_next >= count) ? IDLE : RD;
    endfunction

endmodule
