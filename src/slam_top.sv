// PYNQ-Z1 top level for the LiDAR / SLAM extension (Stages 1-3). The SLAM loop
// runs as a program on the team's RISC-V CPU (lidar/sw/slam_loop.s), which drives
// the slam_accel hardware; see lidar/src/slam_system.sv.
//
// The whole design runs on one 25 MHz clock made from the 125 MHz board clock by
// an MMCM: the single-cycle CPU sets the speed, and one clock keeps the CPU and
// the hardware it talks to in step.
//
//   LD19 TX   -> lidar_rx (Pmod JB pin 1)
//   IMU       -> imu_scl / imu_sda (Pmod JB pins 3 / 4), any I2C IMU described
//                in lidar/src/imu_config_pkg.sv
//   LCD       -> Pmod JA (same wiring as the F1 reaction timer)
//   HDMI OUT  -> any monitor: the map, the robot and the LCD pages, 640 x 480
//                (hdmi_video.sv). Needs CLK_HZ = 25 MHz, the pixel clock.
//
//   btn[1]    next LCD page (LiDAR -> SLAM pose -> IMU)
//   btn[2]    restart SLAM (clear the map, pose back to 0,0,0)
//   btn[3]    reset everything (also clears the sticky error LEDs)
//
// LCD pages:
//   LiDAR  "Near:   452 mm  " / "At:  91.3 deg   "   nearest object, last revolution
//   SLAM   "X+0123 Y-0045 cm" / "Hdg 123.4 #0042M" pose; scan count; M = matched,
//                                                     - = gyro prediction only
//   IMU    "Yaw 123.4 deg   " / "Samples 12345   "   or an IMU status message
// LEDs: LD0 toggles every revolution, LD1 a CRC error was seen, LD2 a FIFO
//       overflowed, LD3 a UART framing error was seen.
//       LD4 (RGB) shows the nearest distance: red < 0.3 m, yellow < 1 m, green further.
//       LD5: red = no LiDAR data, blue = IMU not responding, green = last scan matched.
//
// Without an IMU the SLAM still runs, predicting no rotation between scans; the
// scan matcher then has to find all of the turn itself (up to its search window).
module slam_top
    import slam_pkg::*;
#(
    parameter int CLK_HZ     = 25_000_000,       // System clock (made by the MMCM)
    parameter bit USE_MMCM   = 1,                // 0: CLK125MHZ is the system clock (simulation)
    parameter int LIDAR_BAUD = 230_400,
    parameter string SIN_FILE     = "sincos_q14.hex",
    parameter string PROGRAM_FILE = "slam_cpu.hex"   // The CPU's SLAM program
) (
    input  logic       CLK125MHZ,
    input  logic [3:0] btn,
    input  logic       lidar_rx,
    inout  wire        imu_scl,
    inout  wire        imu_sda,
    output logic [3:0] led,
    output logic       led4_r,
    output logic       led4_g,
    output logic       led4_b,
    output logic       led5_r,
    output logic       led5_g,
    output logic       led5_b,
    output logic       lcd_rs,
    output logic       lcd_e,
    output logic [3:0] lcd_d,
    output logic       hdmi_tx_clk_p,
    output logic       hdmi_tx_clk_n,
    output logic [2:0] hdmi_tx_d_p,
    output logic [2:0] hdmi_tx_d_n
);

    // ----------------------------------------------------------------
    // System clock: 125 MHz x 8 / (1000 MHz / CLK_HZ), 25 MHz by default.
    // clk_x5 (5 x CLK_HZ) shifts out the HDMI bits; the system clock is also
    // the HDMI pixel clock.
    // ----------------------------------------------------------------
    logic clk, clk_x5, clk_locked;

    if (USE_MMCM) begin : g_mmcm
        localparam real OUT_DIVIDE = 1_000_000_000.0 / CLK_HZ;  // VCO at 1000 MHz
        localparam int  X5_DIVIDE  = 1_000_000_000 / (5 * CLK_HZ);
        logic clk_fb, clk_unbuf, clk_x5_unbuf;
        MMCME2_BASE #(
            .CLKIN1_PERIOD   (8.0),
            .CLKFBOUT_MULT_F (8.0),
            .DIVCLK_DIVIDE   (1),
            .CLKOUT0_DIVIDE_F(OUT_DIVIDE),
            .CLKOUT1_DIVIDE  (X5_DIVIDE)
        ) mmcm (
            .CLKIN1(CLK125MHZ), .CLKFBIN(clk_fb), .CLKFBOUT(clk_fb),
            .CLKOUT0(clk_unbuf), .CLKOUT1(clk_x5_unbuf), .LOCKED(clk_locked),
            .RST(1'b0), .PWRDWN(1'b0),
            .CLKFBOUTB(), .CLKOUT0B(), .CLKOUT1B(), .CLKOUT2(), .CLKOUT2B(),
            .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6()
        );
        BUFG clk_buf    (.I(clk_unbuf),    .O(clk));
        BUFG clk_x5_buf (.I(clk_x5_unbuf), .O(clk_x5));
    end else begin : g_direct
        assign clk        = CLK125MHZ;
        assign clk_x5     = 1'b0;
        assign clk_locked = 1'b1;
    end

    // ----------------------------------------------------------------
    // Reset and buttons
    // ----------------------------------------------------------------
    // Power-on reset: held until the clock is stable, then 15 more clocks
    logic [3:0] por = '1;
    logic [3:0] btn_meta = '0, btn_sync = '0;
    logic       locked_meta = 1'b0, locked_sync = 1'b0;
    logic rst, slam_rst;

    always_ff @(posedge clk) begin
        btn_meta    <= btn;
        btn_sync    <= btn_meta;
        locked_meta <= clk_locked;
        locked_sync <= locked_meta;
        if (!locked_sync) por <= '1;
        else if (por != 0) por <= por - 1'b1;
    end
    assign rst      = btn_sync[3] || (por != 0);
    assign slam_rst = rst || btn_sync[2];

    // BTN1: debounced (must be steady for 10 ms), one page per press
    localparam int DEBOUNCE = CLK_HZ / 100;
    logic [$clog2(DEBOUNCE+1)-1:0] btn1_count = '0;
    logic btn1_state = 1'b0;
    logic [1:0] page = '0;

    always_ff @(posedge clk) begin
        if (rst) begin
            page       <= '0;
            btn1_count <= '0;
            btn1_state <= 1'b0;
        end else if (btn_sync[1] == btn1_state) begin
            btn1_count <= '0;
        end else if (btn1_count == DEBOUNCE - 1) begin
            btn1_state <= btn_sync[1];
            btn1_count <= '0;
            if (btn_sync[1]) page <= (page == 2'd2) ? 2'd0 : page + 1'b1;
        end else begin
            btn1_count <= btn1_count + 1'b1;
        end
    end

    // ----------------------------------------------------------------
    // Stage 1: LiDAR pipeline
    // ----------------------------------------------------------------
    logic        pt_valid;
    logic [15:0] pt_angle, pt_dist;
    logic [ 7:0] pt_intensity;
    logic        scan_done, nearest_valid, good_pulse;
    logic [15:0] nearest_dist, nearest_angle, scan_points, good_count, crc_err_count;
    logic        crc_err_seen, frame_err_seen, rx_overflow;

    lidar_pipeline #(.CLK_HZ(CLK_HZ), .LIDAR_BAUD(LIDAR_BAUD)) pipe (
        .clk, .rst, .lidar_rx,
        .pt_valid, .pt_angle, .pt_dist, .pt_intensity,
        .scan_done, .nearest_valid, .nearest_dist, .nearest_angle, .scan_points,
        .good_pulse, .good_count, .crc_err_count,
        .crc_err_seen, .frame_err_seen, .rx_overflow
    );

    // ----------------------------------------------------------------
    // Stage 2: IMU over I2C, gyro yaw, time base
    // ----------------------------------------------------------------
    logic               scl_low, sda_low;
    logic               imu_sample, imu_ready, whoami_err, nack_err, cal_done, yaw_valid;
    logic signed [15:0] ax, ay, az, gx, gy, gz;
    logic        [15:0] imu_samples;
    logic signed [16:0] gyro_bias;
    logic        [31:0] yaw, time_us;

    // Open drain: pull low or let go (pull-ups on the IMU board / in the XDC)
    assign imu_scl = scl_low ? 1'b0 : 1'bz;
    assign imu_sda = sda_low ? 1'b0 : 1'bz;

    imu_sequencer #(.CLK_HZ(CLK_HZ)) imu (
        .clk, .rst,
        .sample_valid(imu_sample), .ax, .ay, .az, .gx, .gy, .gz,
        .ready(imu_ready), .whoami_err, .nack_err, .whoami_seen(),
        .sample_count(imu_samples), .missed_count(),
        .scl_low, .sda_low, .scl_in(imu_scl), .sda_in(imu_sda)
    );

    gyro_yaw yaw_unit (
        .clk, .rst, .sample_valid(imu_sample), .gz, .cal_done, .bias(gyro_bias), .yaw, .yaw_valid
    );

    timebase #(.CLK_HZ(CLK_HZ)) timer (.clk, .rst, .time_us);


    // ----------------------------------------------------------------
    // Stage 3: SLAM
    // ----------------------------------------------------------------
    logic        core_ready, scan_start, scan_bank, map_idle;
    logic [SCAN_CAP_LOG2:0] scan_count, scan_rd_addr;
    logic [15:0] scan_yaw_end, scan_overruns;
    logic [31:0] scan_rd_data;

    logic               pose_valid, pose_matched;
    logic        [15:0] pose_index, pose_theta;
    logic signed [31:0] pose_x, pose_y;
    logic        [31:0] pose_score;
    logic [2*GRID_BITS-1:0] map_rd_addr;
    logic [7:0]  map_rd_data;
    logic        map_wr_en;
    logic [2*GRID_BITS-1:0] map_wr_addr;
    logic [7:0]  map_wr_data;

    scan_builder builder (
        .clk, .rst(slam_rst), .pt_valid, .pt_angle, .pt_dist, .yaw,
        .core_ready, .scan_start, .scan_bank, .scan_count, .scan_yaw_end,
        .rd_addr(scan_rd_addr), .rd_data(scan_rd_data), .overruns(scan_overruns)
    );

    // The RISC-V CPU running the SLAM loop, with its accelerator
    slam_system #(.SIN_FILE(SIN_FILE), .PROGRAM_FILE(PROGRAM_FILE)) core (
        .clk, .rst(slam_rst), .ready(core_ready),
        .scan_start, .scan_bank, .scan_count, .scan_yaw_end, .scan_rd_addr, .scan_rd_data,
        .pose_valid, .pose_index, .pose_x, .pose_y, .pose_theta, .pose_score, .pose_matched,
        .map_idle, .map_rd_addr, .map_rd_data,
        .map_wr_en, .map_wr_addr, .map_wr_data
    );

    logic have_pose = 1'b0;
    always_ff @(posedge clk) begin
        if (slam_rst)        have_pose <= 1'b0;
        else if (pose_valid) have_pose <= 1'b1;
    end

    // The SLAM core's map read port is not used: the HDMI display keeps its own copy
    assign map_rd_addr = '0;

    // ----------------------------------------------------------------
    // Data watchdog: "no data" if no good packet for one second
    // ----------------------------------------------------------------
    logic [$clog2(CLK_HZ+1)-1:0] since_packet = '0;
    logic no_data = 1'b1;

    always_ff @(posedge clk) begin
        if (rst || good_pulse) begin
            since_packet <= '0;
            no_data      <= rst;
        end else if (since_packet == CLK_HZ - 1) begin
            no_data <= 1'b1;
        end else begin
            since_packet <= since_packet + 1'b1;
        end
    end

    // ----------------------------------------------------------------
    // Numbers for the LCD
    // ----------------------------------------------------------------
    logic have_scan = 1'b0, show_valid = 1'b0;
    logic [15:0] show_dist = '0;

    always_ff @(posedge clk) begin
        if (rst) begin
            have_scan  <= 1'b0;
            show_valid <= 1'b0;
        end else if (scan_done) begin
            have_scan  <= 1'b1;
            show_valid <= nearest_valid;
            show_dist  <= nearest_dist;
        end
    end

    // SLAM and IMU values are converted 50 times a second
    localparam int TICK = CLK_HZ / 50;
    logic [$clog2(TICK+1)-1:0] tick_count = '0;
    logic tick = 1'b0;
    always_ff @(posedge clk) begin
        tick <= (tick_count == TICK - 1);
        tick_count <= (tick_count == TICK - 1) ? '0 : tick_count + 1'b1;
    end

    // Display values, pipelined (they only need to be ready by the next tick):
    //   |mm| clamped to 65535, then cm = mm * 6554 / 65536
    //   binary angle -> tenths of a degree = bam * 3600 / 65536
    function automatic logic [15:0] mag16(input logic signed [31:0] v);
        logic [31:0] m;
        m = v[31] ? 32'(-v) : 32'(v);
        return (m > 32'd65535) ? 16'hFFFF : m[15:0];
    endfunction

    logic [15:0] x_mag, y_mag, theta_q, yaw_q, index_q;
    logic [15:0] x_cm, y_cm, hdg10, yaw10, scan_no;
    always_ff @(posedge clk) begin
        x_mag   <= mag16(pose_x);
        y_mag   <= mag16(pose_y);
        theta_q <= pose_theta;
        yaw_q   <= yaw[31:16];
        index_q <= pose_index;
        x_cm    <= 16'((32'(x_mag) * 32'd6554) >> 16);
        y_cm    <= 16'((32'(y_mag) * 32'd6554) >> 16);
        hdg10   <= 16'((32'(theta_q) * 32'd3600) >> 16);
        yaw10   <= 16'((32'(yaw_q) * 32'd3600) >> 16);
        scan_no <= index_q;                    // The LCD shows the low 4 digits
    end

    logic [19:0] dist_bcd, angle_bcd, x_bcd, y_bcd, hdg_bcd, n_bcd, yaw_bcd, imu_n_bcd;

    bin2bcd #(.WIDTH(16), .DIGITS(5)) dist_to_bcd  (.clk, .start(scan_done), .bin(nearest_dist),  .bcd(dist_bcd));
    bin2bcd #(.WIDTH(16), .DIGITS(5)) angle_to_bcd (.clk, .start(scan_done), .bin(nearest_angle), .bcd(angle_bcd));
    bin2bcd #(.WIDTH(16), .DIGITS(5)) x_to_bcd     (.clk, .start(tick), .bin(x_cm),        .bcd(x_bcd));
    bin2bcd #(.WIDTH(16), .DIGITS(5)) y_to_bcd     (.clk, .start(tick), .bin(y_cm),        .bcd(y_bcd));
    bin2bcd #(.WIDTH(16), .DIGITS(5)) hdg_to_bcd   (.clk, .start(tick), .bin(hdg10),       .bcd(hdg_bcd));
    bin2bcd #(.WIDTH(16), .DIGITS(5)) n_to_bcd     (.clk, .start(tick), .bin(scan_no),     .bcd(n_bcd));
    bin2bcd #(.WIDTH(16), .DIGITS(5)) yaw_to_bcd   (.clk, .start(tick), .bin(yaw10),       .bcd(yaw_bcd));
    bin2bcd #(.WIDTH(16), .DIGITS(5)) imu_to_bcd   (.clk, .start(tick), .bin(imu_samples), .bcd(imu_n_bcd));

    // Digit d of a BCD number as a character; leading zeros above digit `keep`
    // become spaces
    function automatic logic [7:0] digit_char(input logic [19:0] bcd, input int d, input int keep);
        logic leading;
        leading = 1'b1;
        for (int i = 4; i > d; i--) if (bcd[4*i+:4] != 0) leading = 1'b0;
        if (d > keep && leading && bcd[4*d+:4] == 0) return " ";
        return 8'h30 + 8'(bcd[4*d+:4]);
    endfunction

    function automatic logic [31:0] four_digits(input logic [19:0] bcd);
        return {digit_char(bcd, 3, 4), digit_char(bcd, 2, 4), digit_char(bcd, 1, 4), digit_char(bcd, 0, 4)};
    endfunction

    // "123.4" from tenths of a degree
    function automatic logic [39:0] degrees(input logic [19:0] bcd);
        return {digit_char(bcd, 3, 1), digit_char(bcd, 2, 1), digit_char(bcd, 1, 1), ".", digit_char(bcd, 0, 0)};
    endfunction

    logic [39:0] dist_text, angle_text;
    always_comb begin
        dist_text  = {digit_char(dist_bcd, 4, 0), digit_char(dist_bcd, 3, 0), digit_char(dist_bcd, 2, 0),
                      digit_char(dist_bcd, 1, 0), digit_char(dist_bcd, 0, 0)};
        angle_text = {digit_char(angle_bcd, 4, 2), digit_char(angle_bcd, 3, 2), digit_char(angle_bcd, 2, 2),
                      ".", digit_char(angle_bcd, 1, 1)};
    end

    // The three pages' text. The LCD shows one page (BTN1); HDMI shows all three.
    logic [127:0] lidar_l1, lidar_l2, slam_l1, slam_l2, imu_l1, imu_l2;
    always_comb begin
        // SLAM pose
        if (!have_pose) begin
            slam_l1 = "SLAM: waiting   ";
            slam_l2 = "for first scan  ";
        end else begin
            slam_l1 = {"X", pose_x[31] ? "-" : "+", four_digits(x_bcd),
                       " Y", pose_y[31] ? "-" : "+", four_digits(y_bcd), " cm"};
            slam_l2 = {"Hdg ", degrees(hdg_bcd), " #", four_digits(n_bcd), pose_matched ? "M" : "-"};
        end

        // IMU
        imu_l1 = {"Yaw ", degrees(yaw_bcd), " deg   "};
        if (whoami_err)      imu_l2 = "IMU: wrong ID   ";
        else if (!imu_ready) imu_l2 = "IMU: no reply   ";
        else if (!cal_done)  imu_l2 = "IMU: hold still ";
        else imu_l2 = {"Samples ", digit_char(imu_n_bcd, 4, 0), digit_char(imu_n_bcd, 3, 0),
                       digit_char(imu_n_bcd, 2, 0), digit_char(imu_n_bcd, 1, 0),
                       digit_char(imu_n_bcd, 0, 0), "   "};

        // LiDAR
        if (no_data) begin
            lidar_l1 = "LD19: no data   ";
            lidar_l2 = "Check RX wiring ";
        end else if (!have_scan) begin
            lidar_l1 = "LD19: scanning..";
            lidar_l2 = "                ";
        end else if (!show_valid) begin
            lidar_l1 = "Near:   --- mm  ";
            lidar_l2 = "Nothing in range";
        end else begin
            lidar_l1 = {"Near: ", dist_text, " mm  "};
            lidar_l2 = {"At: ", angle_text, " deg   "};
        end
    end

    logic [127:0] line1, line2;
    always_comb begin
        case (page)
            2'd1:    begin line1 = slam_l1;  line2 = slam_l2;  end
            2'd2:    begin line1 = imu_l1;   line2 = imu_l2;   end
            default: begin line1 = lidar_l1; line2 = lidar_l2; end
        endcase
    end

    lcd_hd44780 #(.CLK_HZ(CLK_HZ)) lcd (
        .clk, .rst,
        .line1, .line2,
        .lcd_rs, .lcd_e, .lcd_d
    );

    // ----------------------------------------------------------------
    // HDMI: map, robot and text, drawn in the fabric
    // ----------------------------------------------------------------
    logic [9:0] tmds_b, tmds_g, tmds_r;

    hdmi_video video (
        .clk, .rst,
        .map_wr_en, .map_wr_addr, .map_wr_data,
        .have_pose, .pose_x, .pose_y, .pose_theta,
        .lidar_l1, .lidar_l2, .slam_l1, .slam_l2, .imu_l1, .imu_l2,
        .tmds_b, .tmds_g, .tmds_r,
        .dbg_de(), .dbg_hs(), .dbg_vs(), .dbg_rgb()
    );

    if (USE_MMCM) begin : g_hdmi
        hdmi_serdes serdes (
            .clk, .clk_x5, .rst(!locked_sync),
            .tmds_b, .tmds_g, .tmds_r,
            .hdmi_tx_clk_p, .hdmi_tx_clk_n, .hdmi_tx_d_p, .hdmi_tx_d_n
        );
    end else begin : g_no_hdmi
        // Simulation: the picture is tested on its own in tb_hdmi
        assign hdmi_tx_clk_p = 1'b0;
        assign hdmi_tx_clk_n = 1'b1;
        assign hdmi_tx_d_p   = '0;
        assign hdmi_tx_d_n   = '1;
    end

    // ----------------------------------------------------------------
    // LEDs
    // ----------------------------------------------------------------
    logic heartbeat = 1'b0;
    always_ff @(posedge clk) if (scan_done) heartbeat <= ~heartbeat;

    assign led[0] = heartbeat;
    assign led[1] = crc_err_seen;
    assign led[2] = rx_overflow;
    assign led[3] = frame_err_seen;

    logic near, mid;
    assign near = !no_data && have_scan && show_valid && (show_dist < 16'd300);
    assign mid  = !no_data && have_scan && show_valid && (show_dist < 16'd1000);

    assign led4_r = near || mid;                                  // red or yellow
    assign led4_g = !no_data && have_scan && show_valid && !near; // yellow or green
    assign led4_b = 1'b0;
    assign led5_r = no_data;
    assign led5_g = have_pose && pose_matched;
    assign led5_b = whoami_err || !imu_ready;

endmodule
