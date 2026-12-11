// HDMI (DVI) picture of the SLAM state, drawn entirely in the FPGA fabric:
// 640 x 480 at 60 Hz, with the pixel clock equal to the 25 MHz system clock
// (59.5 Hz frame rate, which monitors accept as 640 x 480 @ 60).
//
//   x 0..511    the occupancy map, 2 x 2 pixels per 32 mm cell. Map rows 8..247
//               are shown (240 of the 256; the 25 cm at the top and bottom edges
//               of the 8.2 m map are cut off), +y up, +x right. White = free,
//               grey = unknown, black = occupied. The robot is a red square,
//               with a yellow dot on the side it faces.
//   x 512..639  text panel: the three LCD pages and a legend (8 x 16 font).
//
// The map is a copy kept in this module (4 bits per cell): every write the SLAM
// accelerator makes to its own map is repeated here, so the picture is always
// current and the SLAM never waits for the display.
//
// Output: one 10-bit TMDS symbol per channel per clock (0 blue, 1 green, 2 red),
// for the 10:1 serialisers in slam_top.
module hdmi_video
    import slam_pkg::*;
#(
    parameter string FONT_FILE = "font8x16.hex"
) (
    input  logic                     clk,
    input  logic                     rst,

    // Writes to the SLAM map, copied
    input  logic                     map_wr_en,
    input  logic [2*GRID_BITS-1:0]   map_wr_addr,     // {cy, cx}
    input  logic [7:0]               map_wr_data,

    input  logic                     have_pose,
    input  logic signed [31:0]       pose_x,          // mm
    input  logic signed [31:0]       pose_y,
    input  logic        [15:0]       pose_theta,      // 65536 = 360 deg, CCW

    // The LCD's lines, 16 characters each
    input  logic [127:0]             lidar_l1, lidar_l2,
    input  logic [127:0]             slam_l1,  slam_l2,
    input  logic [127:0]             imu_l1,   imu_l2,

    output logic [9:0]               tmds_b,
    output logic [9:0]               tmds_g,
    output logic [9:0]               tmds_r,

    // For the testbench: the pixel the encoders are working on
    output logic                     dbg_de,
    output logic                     dbg_hs,
    output logic                     dbg_vs,
    output logic [23:0]              dbg_rgb
);

    // ------------------------------------------------------------
    // 640 x 480 timing: 800 x 525 clocks per frame, both syncs active low
    // ------------------------------------------------------------
    localparam int H_ACTIVE = 640, H_FP = 16, H_SYNC = 96, H_BP = 48;
    localparam int V_ACTIVE = 480, V_FP = 10, V_SYNC = 2,  V_BP = 33;
    localparam int H_TOTAL = H_ACTIVE + H_FP + H_SYNC + H_BP;   // 800
    localparam int V_TOTAL = V_ACTIVE + V_FP + V_SYNC + V_BP;   // 525

    localparam int MAP_W     = 512;          // Pixels of map, then the text panel
    localparam int ROW_SKIP  = 8;            // Map rows hidden at each edge

    logic [9:0] hc, vc;
    always_ff @(posedge clk) begin
        if (rst) begin
            hc <= '0;
            vc <= '0;
        end else if (hc == H_TOTAL - 1) begin
            hc <= '0;
            vc <= (vc == V_TOTAL - 1) ? '0 : vc + 1'b1;
        end else begin
            hc <= hc + 1'b1;
        end
    end

    logic s0_de, s0_hs, s0_vs;
    assign s0_de = (hc < H_ACTIVE) && (vc < V_ACTIVE);
    assign s0_hs = !((hc >= H_ACTIVE + H_FP) && (hc < H_ACTIVE + H_FP + H_SYNC));
    assign s0_vs = !((vc >= V_ACTIVE + V_FP) && (vc < V_ACTIVE + V_FP + V_SYNC));

    // ------------------------------------------------------------
    // Map copy, 4 bits per cell (the top bits of the SLAM's 8-bit cells)
    // ------------------------------------------------------------
    logic [3:0]             shadow[GRID*GRID];
    logic [2*GRID_BITS-1:0] sh_raddr;
    logic [3:0]             sh_rdata;

    always_ff @(posedge clk) begin
        if (map_wr_en) shadow[map_wr_addr] <= map_wr_data[7:4];
    end
    always_ff @(posedge clk) sh_rdata <= shadow[sh_raddr];

    // Map cell under the pixel: column hc/2, displayed row vc/2 + ROW_SKIP, cy = 255 - row
    logic [GRID_BITS-1:0] s0_cx, s0_cy;
    assign s0_cx    = hc[GRID_BITS:1];
    assign s0_cy    = GRID_BITS'(GRID - 1 - ROW_SKIP) - vc[GRID_BITS:1];
    assign sh_raddr = {s0_cy, s0_cx};

    // ------------------------------------------------------------
    // Text panel: 16 columns x 30 rows of 8 x 16 characters
    // ------------------------------------------------------------
    logic [127:0] panel_line;
    logic         panel_heading;
    always_comb begin
        panel_heading = 1'b0;
        case (vc[8:4])
            5'd1:  begin panel_line = " LD19 LIDAR     "; panel_heading = 1'b1; end
            5'd2:  panel_line = lidar_l1;
            5'd3:  panel_line = lidar_l2;
            5'd5:  begin panel_line = " SLAM           "; panel_heading = 1'b1; end
            5'd6:  panel_line = slam_l1;
            5'd7:  panel_line = slam_l2;
            5'd9:  begin panel_line = " IMU            "; panel_heading = 1'b1; end
            5'd10: panel_line = imu_l1;
            5'd11: panel_line = imu_l2;
            5'd13: begin panel_line = " MAP            "; panel_heading = 1'b1; end
            5'd14: panel_line = "1 cell = 32 mm  ";
            5'd15: panel_line = "Black: occupied ";
            5'd16: panel_line = "White: free     ";
            5'd17: panel_line = "Grey:  unknown  ";
            5'd18: panel_line = "Red:   robot    ";
            5'd19: panel_line = "Yellow: heading ";
            default: panel_line = "                ";
        endcase
    end

    logic [3:0] s0_tcol;
    logic [7:0] s0_char;
    assign s0_tcol = hc[6:3];                          // (hc - 512) / 8
    assign s0_char = panel_line[127 - 8*s0_tcol -: 8];

    // Font ROM: characters 32..127, 16 bytes each, bit 7 = leftmost pixel
    logic [7:0]  font[96*16];
    logic [10:0] font_addr;
    logic [7:0]  font_rdata;
    initial $readmemh(FONT_FILE, font);
    always_ff @(posedge clk) font_rdata <= font[font_addr];

    // ------------------------------------------------------------
    // Robot marker: computed once a frame, at the start of vertical blanking
    // ------------------------------------------------------------
    // Cell (pose >>> 5) + 128, centre pixel 2*cell + 1. Hidden off the map.
    logic signed [11:0] rob_x, rob_y, head_x, head_y;
    logic               rob_show;
    logic signed [31:0] pcx, pcy;
    assign pcx = (pose_x >>> CELL_SHIFT) + ORIGIN;
    assign pcy = (pose_y >>> CELL_SHIFT) + ORIGIN;

    // Dot 10 pixels from the centre, in the nearest of 8 directions (screen y is down)
    logic signed [5:0] off_x, off_y;
    always_comb begin
        case (3'((pose_theta + 16'd4096) >> 13))
            3'd0: begin off_x =  6'sd10; off_y =  6'sd0;  end
            3'd1: begin off_x =  6'sd7;  off_y = -6'sd7;  end
            3'd2: begin off_x =  6'sd0;  off_y = -6'sd10; end
            3'd3: begin off_x = -6'sd7;  off_y = -6'sd7;  end
            3'd4: begin off_x = -6'sd10; off_y =  6'sd0;  end
            3'd5: begin off_x = -6'sd7;  off_y =  6'sd7;  end
            3'd6: begin off_x =  6'sd0;  off_y =  6'sd10; end
            default: begin off_x = 6'sd7; off_y = 6'sd7;  end
        endcase
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            rob_show <= 1'b0;
            rob_x <= '0; rob_y <= '0; head_x <= '0; head_y <= '0;
        end else if (hc == 0 && vc == V_ACTIVE) begin
            rob_show <= have_pose && pcx >= 0 && pcx < GRID
                        && pcy >= ROW_SKIP && pcy < GRID - ROW_SKIP;
            rob_x    <= 12'(2 * pcx + 1);
            rob_y    <= 12'(2 * (GRID - 1 - ROW_SKIP - pcy) + 1);
            head_x   <= 12'(2 * pcx + 1 + off_x);
            head_y   <= 12'(2 * (GRID - 1 - ROW_SKIP - pcy) + 1 + off_y);
        end
    end

    function automatic logic near(input logic [9:0] p, input logic signed [11:0] c, input int r);
        logic signed [12:0] d;
        d = 13'($signed({3'b0, p})) - 13'(c);
        return d >= -r && d <= r;
    endfunction

    // ------------------------------------------------------------
    // Pipeline
    //   S1: map and character known, map read in flight
    //   S2: map data back, font read in flight
    //   S3: colour
    //   then the TMDS encoders (one more register)
    // ------------------------------------------------------------
    logic       s1_de, s1_hs, s1_vs, s1_map, s1_sep, s1_robot, s1_head, s1_heading;
    logic [7:0] s1_char;
    logic [3:0] s1_grow;
    logic [2:0] s1_bit;

    always_ff @(posedge clk) begin
        s1_de      <= s0_de;
        s1_hs      <= s0_hs;
        s1_vs      <= s0_vs;
        s1_map     <= hc < MAP_W;
        s1_sep     <= hc == MAP_W;           // Glyphs leave column 0 blank
        s1_robot   <= rob_show && hc < MAP_W && near(hc, rob_x, 3) && near(vc, rob_y, 3);
        s1_head    <= rob_show && hc < MAP_W && near(hc, head_x, 2) && near(vc, head_y, 2);
        s1_heading <= panel_heading;
        s1_char    <= (s0_char >= 8'd32 && s0_char < 8'd128) ? s0_char : 8'd32;
        s1_grow    <= vc[3:0];
        s1_bit     <= hc[2:0];
    end

    assign font_addr = {7'(s1_char - 8'd32), s1_grow};

    logic       s2_de, s2_hs, s2_vs, s2_map, s2_sep, s2_robot, s2_head, s2_heading;
    logic [2:0] s2_bit;
    logic [3:0] s2_cell;

    always_ff @(posedge clk) begin
        s2_de      <= s1_de;
        s2_hs      <= s1_hs;
        s2_vs      <= s1_vs;
        s2_map     <= s1_map;
        s2_sep     <= s1_sep;
        s2_robot   <= s1_robot;
        s2_head    <= s1_head;
        s2_heading <= s1_heading;
        s2_bit     <= s1_bit;
        s2_cell    <= sh_rdata;
    end

    logic        s3_de, s3_hs, s3_vs;
    logic [23:0] s3_rgb;
    logic        text_on;
    logic [7:0]  grey;
    assign text_on = font_rdata[3'd7 - s2_bit];
    assign grey    = ~{s2_cell, s2_cell};             // 0 free -> white, 15 occupied -> black

    always_ff @(posedge clk) begin
        s3_de <= s2_de;
        s3_hs <= s2_hs;
        s3_vs <= s2_vs;
        if (!s2_de)          s3_rgb <= 24'h000000;
        else if (s2_robot)   s3_rgb <= 24'hFF2020;
        else if (s2_head)    s3_rgb <= 24'hFFE000;
        else if (s2_map)     s3_rgb <= {grey, grey, grey};
        else if (s2_sep)     s3_rgb <= 24'h606060;
        else if (text_on)    s3_rgb <= s2_heading ? 24'h40D0FF : 24'hFFFFFF;
        else                 s3_rgb <= 24'h101828;
    end

    assign dbg_de  = s3_de;
    assign dbg_hs  = s3_hs;
    assign dbg_vs  = s3_vs;
    assign dbg_rgb = s3_rgb;

    // Channel 0 carries the syncs during blanking
    tmds_encoder enc_b (.clk, .rst, .de(s3_de), .d(s3_rgb[ 7: 0]), .c0(s3_hs), .c1(s3_vs), .q(tmds_b));
    tmds_encoder enc_g (.clk, .rst, .de(s3_de), .d(s3_rgb[15: 8]), .c0(1'b0),  .c1(1'b0),  .q(tmds_g));
    tmds_encoder enc_r (.clk, .rst, .de(s3_de), .d(s3_rgb[23:16]), .c0(1'b0),  .c1(1'b0),  .q(tmds_r));

endmodule
