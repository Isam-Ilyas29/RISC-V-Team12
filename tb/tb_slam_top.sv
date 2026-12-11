`timescale 1ns / 1ps

// End-to-end test of slam_top: the LiDAR path, bit-exact (Stage 1), with the
// IMU and SLAM blocks in place (no IMU attached: the I2C lines just float high).
//
// Plays stim.hex (made by tools/ld19_model.py gen) into the LiDAR RX pin as
// real 8N1 serial frames, and records:
//   sim_points.txt  every point the framer emits
//   sim_scans.txt   every finished revolution
//   sim_lcd.txt     the LCD's two lines at the end (decoded by an HD44780 model)
// tools/ld19_model.py check then compares them with the golden model.
//
// The clock is scaled down so one LD19 bit is 16 clocks and one PC bit is 4,
// which keeps the run short while keeping every ratio the same as on the board.

module tb_slam_top;

    localparam int LIDAR_BAUD = 230_400;
    localparam int CLK_HZ     = LIDAR_BAUD * 16;
    localparam int BIT_CLKS   = CLK_HZ / LIDAR_BAUD;

    logic       clk = 0;
    logic [3:0] btn = 0;
    logic       lidar_rx = 1'b1;
    logic [3:0] led;
    logic led4_r, led4_g, led4_b, led5_r, led5_g, led5_b;
    logic       lcd_rs, lcd_e;
    logic [3:0] lcd_d;
    wire        imu_scl, imu_sda;
    pullup (imu_scl);
    pullup (imu_sda);

    slam_top #(.CLK_HZ(CLK_HZ), .USE_MMCM(0), .LIDAR_BAUD(LIDAR_BAUD)) dut (
        .CLK125MHZ(clk), .btn, .lidar_rx, .imu_scl, .imu_sda, .led,
        .led4_r, .led4_g, .led4_b, .led5_r, .led5_g, .led5_b,
        .lcd_rs, .lcd_e, .lcd_d,
        .hdmi_tx_clk_p(), .hdmi_tx_clk_n(), .hdmi_tx_d_p(), .hdmi_tx_d_n()
    );

    always #5 clk = ~clk;

    // ----------------------------------------------------------------
    // Recorders
    // ----------------------------------------------------------------
    int f_points, f_scans;

    always @(posedge clk) begin
        if (dut.pipe.pt_valid)
            $fdisplay(f_points, "%0d %0d %0d", dut.pipe.pt_angle, dut.pipe.pt_dist, dut.pipe.pt_intensity);
        if (dut.pipe.scan_done)
            $fdisplay(f_scans, "%0d %0d %0d %0d", dut.pipe.nearest_valid, dut.pipe.nearest_dist,
                      dut.pipe.nearest_angle, dut.pipe.scan_points);
    end

    int rx_bytes = 0, rx_frame_errs = 0, popped = 0;
    always @(posedge clk) begin
        if (dut.pipe.rx_valid)     rx_bytes++;
        if (dut.pipe.rx_frame_err) rx_frame_errs++;
        if (dut.pipe.fifo_pop)     popped++;
    end

    // ----------------------------------------------------------------
    // HD44780 model (write-only, 4-bit after the init nibbles)
    // ----------------------------------------------------------------
    logic [7:0] ddram[128];
    int         cursor = 0;
    bit         four_bit = 0, have_high = 0;
    logic [3:0] high_nibble;

    initial foreach (ddram[i]) ddram[i] = " ";

    task automatic lcd_byte(input logic rs, input logic [7:0] b);
        if (rs) begin
            ddram[cursor] = b;
            cursor = (cursor + 1) % 128;
        end else if (b[7]) cursor = b[6:0];
        else if (b == 8'h01) begin
            foreach (ddram[i]) ddram[i] = " ";
            cursor = 0;
        end
    endtask

    always @(negedge lcd_e) begin
        if (!four_bit) begin
            if (lcd_d == 4'h2) four_bit = 1;
            lcd_byte(lcd_rs, {lcd_d, 4'h0});
        end else if (!have_high) begin
            high_nibble = lcd_d;
            have_high   = 1;
        end else begin
            have_high = 0;
            lcd_byte(lcd_rs, {high_nibble, lcd_d});
        end
    end

    function automatic string lcd_line(input int base);
        string s = "";
        for (int i = 0; i < 16; i++) s = {s, string'(ddram[base+i])};
        return s;
    endfunction

    // ----------------------------------------------------------------
    // Stimulus
    // ----------------------------------------------------------------
    task automatic send_byte(input logic [7:0] b);
        lidar_rx = 1'b0;                                   // start bit
        repeat (BIT_CLKS) @(posedge clk);
        for (int i = 0; i < 8; i++) begin
            lidar_rx = b[i];
            repeat (BIT_CLKS) @(posedge clk);
        end
        lidar_rx = 1'b1;                                   // stop bit
        repeat (BIT_CLKS) @(posedge clk);
    endtask

    logic [7:0] stim[$];

    initial begin
        int fd;
        logic [7:0] value;
        string dir;
        if (!$value$plusargs("DIR=%s", dir)) dir = ".";

        fd = $fopen({dir, "/stim.hex"}, "r");
        if (fd == 0) $fatal(1, "Cannot open %s/stim.hex (run ld19_model.py gen first)", dir);
        while ($fscanf(fd, "%h", value) == 1) stim.push_back(value);
        $fclose(fd);

        f_points = $fopen({dir, "/sim_points.txt"}, "w");
        f_scans  = $fopen({dir, "/sim_scans.txt"}, "w");

        repeat (50) @(posedge clk);
        $display("Sending %0d bytes", stim.size());
        foreach (stim[i]) begin
            send_byte(stim[i]);
            if (i % 200 == 199) repeat (37) @(posedge clk);  // Occasional idle gap
        end

        // Let the LCD refresh twice
        repeat (60_000) @(posedge clk);

        $display("LiDAR bytes received %0d (framing errors %0d), taken by framer %0d",
                 rx_bytes, rx_frame_errs, popped);
        $display("good packets %0d, CRC errors %0d",
                 dut.pipe.good_count, dut.pipe.crc_err_count);
        $display("SLAM poses %0d, IMU %s", dut.pose_index + dut.have_pose,
                 dut.imu_ready ? "ready" : "not responding (none attached)");
        $display("LEDs: LD0..3 = %b, LD4 r/g = %b%b, LD5 r = %b", led, led4_r, led4_g, led5_r);
        $display("LCD:\n  +----------------+\n  |%s|\n  |%s|\n  +----------------+",
                 lcd_line(0), lcd_line(64));

        fd = $fopen({dir, "/sim_lcd.txt"}, "w");
        $fdisplay(fd, "%s\n%s", lcd_line(0), lcd_line(64));
        $fclose(fd);
        $fclose(f_points);
        $fclose(f_scans);
        $finish;
    end

endmodule
