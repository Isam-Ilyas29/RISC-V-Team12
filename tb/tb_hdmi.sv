// HDMI picture test: fills hdmi_video's map copy with a known pattern, sets a
// pose and some text, then records two frames of TMDS symbols and the pixels
// they should carry. lidar/tools/hdmi_check.py decodes the symbols, checks the
// timing and the picture, and writes hdmi_frame.png.
//   bash lidar/tb/run_hdmi_sim.sh
`timescale 1ns/1ps
module tb_hdmi;
    import slam_pkg::*;

    logic clk = 1'b0, rst = 1'b1;
    always #20 clk = ~clk;   // 25 MHz

    logic                   map_wr_en = 1'b0;
    logic [2*GRID_BITS-1:0] map_wr_addr = '0;
    logic [7:0]             map_wr_data = '0;
    logic                   have_pose = 1'b0;
    logic signed [31:0]     pose_x = '0, pose_y = '0;
    logic [15:0]            pose_theta = '0;
    logic [9:0]             tmds_b, tmds_g, tmds_r;
    logic                   de, hs, vs;
    logic [23:0]            rgb;

    hdmi_video dut (
        .clk, .rst,
        .map_wr_en, .map_wr_addr, .map_wr_data,
        .have_pose, .pose_x, .pose_y, .pose_theta,
        .lidar_l1("Near:   452 mm  "), .lidar_l2("At:  91.3 deg   "),
        .slam_l1 ("X+0032 Y+0064 cm"), .slam_l2 ("Hdg  45.0 #0042M"),
        .imu_l1  ("Yaw  45.0 deg   "), .imu_l2  ("Samples 12345   "),
        .tmds_b, .tmds_g, .tmds_r,
        .dbg_de(de), .dbg_hs(hs), .dbg_vs(vs), .dbg_rgb(rgb)
    );

    task automatic write_cell(input int cx, input int cy, input logic [7:0] v);
        map_wr_en   <= 1'b1;
        map_wr_addr <= {cy[GRID_BITS-1:0], cx[GRID_BITS-1:0]};
        map_wr_data <= v;
        @(posedge clk);
        map_wr_en   <= 1'b0;
    endtask

    int f;
    string dir;

    initial begin
        if (!$value$plusargs("DIR=%s", dir)) dir = ".";
        repeat (4) @(posedge clk);
        rst <= 1'b0;

        // Like the accelerator after reset: every cell unknown
        for (int a = 0; a < GRID * GRID; a++) write_cell(a % GRID, a / GRID, 8'(CELL_UNKNOWN));
        // A free room (cells 100..179 x 110..169) with occupied walls
        for (int y = 110; y < 170; y++)
            for (int x = 100; x < 180; x++)
                write_cell(x, y, (x == 100 || x == 179 || y == 110 || y == 169) ? 8'd255 : 8'd0);
        // Robot at cell (138, 148), facing 45 degrees
        pose_x     <= 32'sd320;     // (320 >> 5) + 128 = 138
        pose_y     <= 32'sd640;     // (640 >> 5) + 128 = 148
        pose_theta <= 16'd8192;
        have_pose  <= 1'b1;

        // Two whole frames, so the checker sees one from start to end
        f = $fopen({dir, "/hdmi_trace.txt"}, "w");
        for (int i = 0; i < 2 * 800 * 525 + 1000; i++) begin
            @(posedge clk);
            $fdisplay(f, "%b %b %b %h %h %h %h", de, hs, vs, rgb, tmds_b, tmds_g, tmds_r);
        end
        $fclose(f);
        $display("recorded %0d clocks", 2 * 800 * 525 + 1000);
        $finish;
    end
endmodule
