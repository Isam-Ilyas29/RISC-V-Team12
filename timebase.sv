// Shared time base: a free-running microsecond counter (wraps after ~71 minutes).
// IMU samples and LiDAR packets are stamped with it, so they can be lined up
// on the PC.
module timebase #(
    parameter int CLK_HZ = 125_000_000
) (
    input  logic        clk,
    input  logic        rst,
    output logic [31:0] time_us
);

    localparam int PER_US = (CLK_HZ / 1_000_000 > 0) ? CLK_HZ / 1_000_000 : 1;
    logic [$clog2(PER_US+1)-1:0] count;

    always_ff @(posedge clk) begin
        if (rst) begin
            count   <= '0;
            time_us <= '0;
        end else if (count == PER_US - 1) begin
            count   <= '0;
            time_us <= time_us + 1'b1;
        end else begin
            count <= count + 1'b1;
        end
    end

endmodule
