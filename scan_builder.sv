module scan_builder
    import slam_pkg::*;
(
    input  logic        clk,
    input  logic        rst,

    input  logic        pt_valid,
    input  logic [15:0] pt_angle,       // 0.01 degree units
    input  logic [15:0] pt_dist,        // mm
    input  logic [31:0] yaw,            

    input  logic        core_ready,
    output logic        scan_start,   
    output logic        scan_bank,
    output logic [SCAN_CAP_LOG2:0] scan_count,
    output logic [15:0] scan_yaw_end, 

    input  logic [SCAN_CAP_LOG2:0]   rd_addr,   
    output logic [31:0] rd_data,  

    output logic [15:0] overruns
);

    localparam int CAP = 1 << SCAN_CAP_LOG2;
    localparam int DEG_TO_BAM16 = 119305;  

    logic [31:0] mem[2*CAP];

    logic [15:0] prev_angle;
    logic        have_prev, wbank;
    logic [SCAN_CAP_LOG2:0] wcount;

    logic        wrapped;
    logic [32:0] angle_scaled;
    logic [15:0] theta_s, beta;

    assign wrapped      = have_prev && (32'(pt_angle) + 32'd18000 < 32'(prev_angle));
    assign angle_scaled = 33'(pt_angle) * 33'(DEG_TO_BAM16);
    assign theta_s      = -angle_scaled[31:16];
    assign beta         = theta_s + yaw[31:16];

    logic                     we, wsel;
    logic [SCAN_CAP_LOG2-1:0] widx;
    always_comb begin
        we   = pt_valid && !rst && (wrapped || wcount < (SCAN_CAP_LOG2+1)'(CAP));
        wsel = (wrapped && core_ready) ? !wbank : wbank;
        widx = wrapped ? '0 : wcount[SCAN_CAP_LOG2-1:0];
    end

    always_ff @(posedge clk) begin
        if (we) mem[{wsel, widx}] <= {beta, pt_dist};
        rd_data <= mem[rd_addr];
    end

    always_ff @(posedge clk) begin
        scan_start <= 1'b0;
        if (rst) begin
            have_prev  <= 1'b0;
            prev_angle <= '0;
            wbank      <= 1'b0;
            wcount     <= '0;
            overruns   <= '0;
            scan_bank  <= 1'b0;
            scan_count <= '0;
            scan_yaw_end <= '0;
        end else if (pt_valid) begin
            prev_angle <= pt_angle;
            have_prev  <= 1'b1;
            if (wrapped) begin
                if (core_ready) begin
                    scan_start   <= 1'b1;
                    scan_bank    <= wbank;
                    scan_count   <= wcount;
                    scan_yaw_end <= yaw[31:16];
                    wbank        <= !wbank;
                end else begin
                    overruns <= overruns + 1'b1;
                end
                wcount <= (SCAN_CAP_LOG2+1)'(1);
            end else if (wcount < (SCAN_CAP_LOG2+1)'(CAP)) begin
                wcount <= wcount + 1'b1;
            end
        end
    end

endmodule
