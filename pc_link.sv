
module pc_link
    import slam_pkg::*;
#(
    parameter int CLK_HZ      = 125_000_000,
    parameter int BAUD        = 921_600,
    parameter int POINT_DEPTH = 64
) (
    input  logic               clk,
    input  logic               rst,

    input  logic               pt_valid,
    input  logic        [15:0] pt_angle,
    input  logic        [15:0] pt_dist,
    input  logic        [ 7:0] pt_intensity,

    input  logic               pose_valid,
    input  logic        [15:0] pose_index,
    input  logic signed [31:0] pose_x,
    input  logic signed [31:0] pose_y,
    input  logic        [15:0] pose_theta,
    input  logic        [31:0] pose_score,
    input  logic               pose_matched,

    input  logic               imu_valid,
    input  logic        [31:0] imu_time_us,
    input  logic signed [15:0] ax, ay, az, gx, gy, gz,
    input  logic        [31:0] yaw,

    input  logic               map_enable,
    input  logic               map_idle,
    output logic [2*GRID_BITS-1:0] map_rd_addr,
    input  logic [7:0]         map_rd_data,

    output logic               tx,
    output logic               overflow 
);

    localparam logic [7:0] SYNC = 8'hA5;
    localparam logic [7:0] T_POINT = 8'h5A, T_POSE = 8'h5B, T_MAP = 8'h5C, T_IMU = 8'h5D;
    
    logic [39:0] pt_head;
    logic        pt_empty, pt_pop;
    sync_fifo #(.WIDTH(40), .DEPTH(POINT_DEPTH)) points (
        .clk, .rst,
        .push(pt_valid), .wdata({pt_intensity, pt_dist, pt_angle}),
        .pop(pt_pop), .rdata(pt_head), .empty(pt_empty),
        .full(), .level(), .ovf_clr(1'b0), .overflow
    );

    logic [135:0] pose_snap;
    logic [159:0] imu_snap;
    logic         pose_pend, imu_pend;

    logic [7:0]           rowbuf[GRID];
    logic [GRID_BITS-1:0] row;
    logic [GRID_BITS:0]   fill_i;
    logic                 row_full, fetch_v;
    logic [GRID_BITS-1:0] fetch_i;
    logic                 sending_map_done;

    assign map_rd_addr = {row, fill_i[GRID_BITS-1:0]};

    always_ff @(posedge clk) begin
        if (fetch_v) rowbuf[fetch_i] <= map_rd_data;
    end

    always_ff @(posedge clk) begin
        fetch_v <= 1'b0;
        if (rst) begin
            row      <= '0;
            fill_i   <= '0;
            row_full <= 1'b0;
        end else if (sending_map_done) begin
            row_full <= 1'b0;
            row      <= row + 1'b1;
            fill_i   <= '0;
        end else if (map_enable && !row_full) begin
            if (!map_idle) begin
                fill_i <= '0;                      
            end else if (!fill_i[GRID_BITS]) begin
                fetch_v <= 1'b1;                  
                fetch_i <= fill_i[GRID_BITS-1:0];
                fill_i  <= fill_i + 1'b1;
            end else begin
                row_full <= 1'b1;                 
            end
        end
    end

    logic         sending;
    logic [7:0]   ftype, chk;
    logic [8:0]   n, len;
    logic [159:0] cur;
    logic [7:0]   tx_data;
    logic         tx_ready;

    always_comb begin
        logic [8:0] p;
        p = n - 9'd2;
        if (n == 0)            tx_data = SYNC;
        else if (n == 1)       tx_data = ftype;
        else if (n == len + 2) tx_data = chk;
        else if (ftype == T_MAP) tx_data = (p == 0) ? row : rowbuf[8'(p - 1)];
        else                   tx_data = cur[8*p[4:0] +: 8];
    end

    assign pt_pop           = !sending && !pose_pend && !imu_pend && !pt_empty;
    assign sending_map_done = sending && tx_ready && ftype == T_MAP && n == len + 2;

    uart_tx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) uart (
        .clk, .rst, .data(tx_data), .valid(sending), .ready(tx_ready), .tx
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            sending   <= 1'b0;
            pose_pend <= 1'b0;
            imu_pend  <= 1'b0;
        end else begin
            if (!sending) begin
                n   <= '0;
                chk <= '0;
                if (pose_pend) begin
                    sending   <= 1'b1;
                    ftype     <= T_POSE;
                    len       <= 9'd17;
                    cur       <= 160'(pose_snap);
                    pose_pend <= 1'b0;
                end else if (imu_pend) begin
                    sending  <= 1'b1;
                    ftype    <= T_IMU;
                    len      <= 9'd20;
                    cur      <= imu_snap;
                    imu_pend <= 1'b0;
                end else if (!pt_empty) begin
                    sending <= 1'b1;
                    ftype   <= T_POINT;
                    len     <= 9'd5;
                    cur     <= 160'(pt_head);
                end else if (row_full) begin
                    sending <= 1'b1;
                    ftype   <= T_MAP;
                    len     <= 9'(GRID + 1);
                end
            end else if (tx_ready) begin
                if (n >= 2 && n < len + 2) chk <= chk ^ tx_data;
                n <= n + 1'b1;
                if (n == len + 2) sending <= 1'b0;
            end

            if (pose_valid) begin
                pose_snap <= {8'(pose_matched), pose_score, pose_theta, pose_y, pose_x, pose_index};
                pose_pend <= 1'b1;
            end
            if (imu_valid) begin
                imu_snap <= {yaw, gz, gy, gx, az, ay, ax, imu_time_us};
                imu_pend <= 1'b1;
            end
        end
    end

endmodule
