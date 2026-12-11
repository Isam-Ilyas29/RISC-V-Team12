`timescale 1ns / 1ps
module tb_slam_core;
    import slam_pkg::*;

    localparam int POINT_GAP = 8;

    logic clk = 0, rst = 1;
    always #4 clk = ~clk;

    logic        pt_valid = 0;
    logic [15:0] pt_angle = 0, pt_dist = 0;
    logic [31:0] yaw = 0;

    logic        ready, scan_start, scan_bank;
    logic [SCAN_CAP_LOG2:0] scan_count, scan_rd_addr;
    logic [15:0] scan_yaw_end, overruns;
    logic [31:0] scan_rd_data;

    logic               pose_valid, pose_matched, map_idle;
    logic        [15:0] pose_index, pose_theta;
    logic signed [31:0] pose_x, pose_y;
    logic        [31:0] pose_score;
    logic [2*GRID_BITS-1:0] map_rd_addr, tb_map_addr = 0, link_map_addr;
    logic [7:0]  map_rd_data;
    bit          dumping = 0;
    assign map_rd_addr = dumping ? tb_map_addr : link_map_addr;

    scan_builder builder (
        .clk, .rst, .pt_valid, .pt_angle, .pt_dist, .yaw,
        .core_ready(ready), .scan_start, .scan_bank, .scan_count, .scan_yaw_end,
        .rd_addr(scan_rd_addr), .rd_data(scan_rd_data), .overruns
    );

    slam_system core (
        .clk, .rst, .ready, .scan_start, .scan_bank, .scan_count, .scan_yaw_end,
        .scan_rd_addr, .scan_rd_data,
        .pose_valid, .pose_index, .pose_x, .pose_y, .pose_theta, .pose_score, .pose_matched,
        .map_idle, .map_rd_addr, .map_rd_data
    );

    // PC link at 4 clocks per bit, decoded by the design's own receiver
    logic       link_tx, link_byte_valid, have_pose = 0;
    logic [7:0] link_byte;
    int         rows_sent = 0;
    always @(posedge clk) if (pose_valid) have_pose <= 1;

    pc_link #(.CLK_HZ(4), .BAUD(1)) link (
        .clk, .rst, .pt_valid(1'b0), .pt_angle('0), .pt_dist('0), .pt_intensity('0),
        .pose_valid, .pose_index, .pose_x, .pose_y, .pose_theta, .pose_score, .pose_matched,
        .imu_valid(1'b0), .imu_time_us('0), .ax('0), .ay('0), .az('0), .gx('0), .gy('0), .gz('0), .yaw('0),
        .map_enable(have_pose), .map_idle, .map_rd_addr(link_map_addr), .map_rd_data,
        .tx(link_tx), .overflow()
    );
    uart_rx #(.CLK_HZ(4), .BAUD(1)) link_rx (
        .clk, .rst(1'b0), .rx(link_tx), .data(link_byte), .valid(link_byte_valid), .frame_err()
    );
    int f_link;
    always @(posedge clk) begin
        if (link_byte_valid && !dumping) $fdisplay(f_link, "%02x", link_byte);  // The bench owns the map port while dumping
        if (link.sending_map_done) rows_sent++;
    end

    int f_poses;
    longint busy_cycles = 0, scan_cycles_max = 0, scan_cycles = 0;
    always @(posedge clk) begin
        if (pose_valid) begin
            $fdisplay(f_poses, "%0d %0d %0d %0d %0d %0d",
                      pose_index, pose_x, pose_y, pose_theta, pose_score, pose_matched);
            $display("  scan %2d: x %5d mm  y %5d mm  heading %7.2f deg  score %6d  %s  (%0d cycles)",
                     pose_index, pose_x, pose_y, $itor(pose_theta) * 360.0 / 65536.0,
                     pose_score, pose_matched ? "matched" : "predicted", scan_cycles);
        end
        if (!rst && !map_idle && core.accel.state != core.accel.CLEAR) begin
            scan_cycles++;
            busy_cycles++;
        end else if (map_idle) begin
            if (scan_cycles > scan_cycles_max) scan_cycles_max = scan_cycles;
            if (!pose_valid) scan_cycles = 0;
        end
    end

    initial begin
        string dir;
        int fd, n;
        int unsigned a, d, yw;
        logic [15:0] prev = 0;
        bit have_prev = 0;
        if (!$value$plusargs("DIR=%s", dir)) dir = ".";
        f_poses = $fopen({dir, "/sim_poses.txt"}, "w");
        f_link  = $fopen({dir, "/sim_link.hex"}, "w");
        fd = $fopen({dir, "/slam_points.txt"}, "r");
        if (fd == 0) $fatal(1, "Run slam_model.py gen first");

        repeat (10) @(posedge clk);
        rst <= 0;                          // Nonblocking: the CPU must see it on the same edge everywhere
        wait (ready);                      // Map cleared
        @(posedge clk);

        while (!$feof(fd)) begin
            n = $fscanf(fd, "%d %d %d\n", a, d, yw);
            if (n != 3) break;
            if (have_prev && a + 18000 < prev) begin
                while (!ready) @(posedge clk);
            end
            prev = a;
            have_prev = 1;
            pt_angle <= a;
            pt_dist  <= d;
            yaw      <= yw;
            pt_valid <= 1;
            @(posedge clk);
            pt_valid <= 0;
            repeat (POINT_GAP - 1) @(posedge clk);
        end
        $fclose(fd);

        repeat (5) @(posedge clk);
        while (!ready) @(posedge clk);

        // Let the link send every row of the final map once more
        begin
            int start = rows_sent;
            wait (rows_sent >= start + GRID + 1);
        end
        repeat (400) @(posedge clk);

        // Read the map out through the idle port
        dumping = 1;
        fd = $fopen({dir, "/sim_map.hex"}, "w");
        // The address is set between edges; the RAM reads it at the next edge
        for (int i = 0; i < GRID * GRID; i++) begin
            tb_map_addr <= i;
            @(posedge clk);
            #1;
            $fdisplay(fd, "%02h", map_rd_data);
        end
        $fclose(fd);
        $fclose(f_poses);
        $fclose(f_link);
        $display("overruns %0d, longest scan %0d cycles (%.2f ms at 25 MHz)",
                 overruns, scan_cycles_max, $itor(scan_cycles_max) / 25000.0);
        $finish;
    end

endmodule
