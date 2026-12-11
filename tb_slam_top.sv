`timescale 1ns / 1ps

module tb_slam_top;

    localparam int LIDAR_BAUD = 230_400;
    localparam int PC_BAUD    = 921_600;
    localparam int CLK_HZ     = LIDAR_BAUD * 16;
    localparam int BIT_CLKS   = CLK_HZ / LIDAR_BAUD;

    logic       clk = 0;
    logic [3:0] btn = 0;
    logic       lidar_rx = 1'b1;
    logic       pc_tx;
    logic [3:0] led;
    logic led4_r, led4_g, led4_b, led5_r, led5_g, led5_b;
    logic       lcd_rs, lcd_e;
    logic [3:0] lcd_d;
    wire        imu_scl, imu_sda;
    pullup (imu_scl);
    pullup (imu_sda);

    slam_top #(.CLK_HZ(CLK_HZ), .USE_MMCM(0), .LIDAR_BAUD(LIDAR_BAUD), .PC_BAUD(PC_BAUD)) dut (
        .CLK125MHZ(clk), .btn, .lidar_rx, .pc_tx, .imu_scl, .imu_sda, .led,
        .led4_r, .led4_g, .led4_b, .led5_r, .led5_g, .led5_b,
        .lcd_rs, .lcd_e, .lcd_d
    );

    always #5 clk = ~clk;
    int f_points, f_scans, f_tx;

    always @(posedge clk) begin
        if (dut.pipe.pt_valid)
            $fdisplay(f_points, "%0d %0d %0d", dut.pipe.pt_angle, dut.pipe.pt_dist, dut.pipe.pt_intensity);
        if (dut.pipe.scan_done)
            $fdisplay(f_scans, "%0d %0d %0d %0d", dut.pipe.nearest_valid, dut.pipe.nearest_dist,
                      dut.pipe.nearest_angle, dut.pipe.scan_points);
    end

    logic [7:0] tx_byte;
    logic       tx_valid, tx_frame_err;
    uart_rx #(.CLK_HZ(CLK_HZ), .BAUD(PC_BAUD)) pc_decoder (
        .clk, .rst(1'b0), .rx(pc_tx), .data(tx_byte), .valid(tx_valid), .frame_err(tx_frame_err)
    );
    int tx_bytes = 0, rx_bytes = 0, rx_frame_errs = 0, popped = 0;
    always @(posedge clk) begin
        if (dut.pipe.rx_valid)     rx_bytes++;
        if (dut.pipe.rx_frame_err) rx_frame_errs++;
        if (dut.pipe.fifo_pop)     popped++;
    end
    always @(posedge clk) begin
        if (tx_valid) begin
            $fdisplay(f_tx, "%02x", tx_byte);
            tx_bytes++;
        end
        if (tx_frame_err) $display("ERROR: framing error on the PC link");
    end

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

    task automatic send_byte(input logic [7:0] b);
        lidar_rx = 1'b0;                               
        repeat (BIT_CLKS) @(posedge clk);
        for (int i = 0; i < 8; i++) begin
            lidar_rx = b[i];
            repeat (BIT_CLKS) @(posedge clk);
        end
        lidar_rx = 1'b1;                              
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
        f_tx     = $fopen({dir, "/sim_tx.hex"}, "w");

        repeat (50) @(posedge clk);
        $display("Sending %0d bytes", stim.size());
        foreach (stim[i]) begin
            send_byte(stim[i]);
            if (i % 200 == 199) repeat (37) @(posedge clk); 
        end

        repeat (60_000) @(posedge clk);

        $display("LiDAR bytes received %0d (framing errors %0d), taken by framer %0d",
                 rx_bytes, rx_frame_errs, popped);
        $display("good packets %0d, CRC errors %0d, PC bytes %0d",
                 dut.pipe.good_count, dut.pipe.crc_err_count, tx_bytes);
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
        $fclose(f_tx);
        $finish;
    end

endmodule
