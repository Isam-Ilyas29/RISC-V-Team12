// Finds the nearest valid point in each revolution of the LiDAR.

module scan_nearest #(
    parameter int MIN_DIST_MM   = 20,
    parameter int MIN_INTENSITY = 0
) (
    input  logic        clk,
    input  logic        rst,
    input  logic        pt_valid,
    input  logic [15:0] pt_angle,
    input  logic [15:0] pt_dist,
    input  logic [ 7:0] pt_intensity,

    output logic        scan_done,      // 1-cycle pulse when a revolution completes
    output logic        nearest_valid,  // The last revolution had at least one valid point
    output logic [15:0] nearest_dist,   // mm
    output logic [15:0] nearest_angle,  // 0.01 degree units
    output logic [15:0] scan_points     // Points received in the last revolution
);

    logic [15:0] prev_angle = '0;
    logic        have_prev = 1'b0;
    logic        run_valid = 1'b0;
    logic [15:0] run_dist = '1, run_angle = '0, run_points = '0;

    logic usable, wrapped;
    assign usable  = (pt_dist >= 16'(MIN_DIST_MM)) && (pt_intensity >= 8'(MIN_INTENSITY));
    assign wrapped = have_prev && (32'(pt_angle) + 32'd18000 < 32'(prev_angle));

    always_ff @(posedge clk) begin
        scan_done <= 1'b0;
        if (rst) begin
            have_prev     <= 1'b0;
            run_valid     <= 1'b0;
            run_dist      <= '1;
            run_points    <= '0;
            nearest_valid <= 1'b0;
            nearest_dist  <= '0;
            nearest_angle <= '0;
            scan_points   <= '0;
        end else if (pt_valid) begin
            prev_angle <= pt_angle;
            have_prev  <= 1'b1;
            if (wrapped) begin
                scan_done     <= 1'b1;
                nearest_valid <= run_valid;
                nearest_dist  <= run_dist;
                nearest_angle <= run_angle;
                scan_points   <= run_points;
                run_points    <= 16'd1;
                run_valid     <= usable;
                run_dist      <= usable ? pt_dist : '1;
                run_angle     <= pt_angle;
            end else begin
                run_points <= run_points + 1'b1;
                if (usable && (!run_valid || pt_dist < run_dist)) begin
                    run_valid <= 1'b1;
                    run_dist  <= pt_dist;
                    run_angle <= pt_angle;
                end
            end
        end
    end


endmodule
