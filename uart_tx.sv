module uart_tx #(
    parameter int CLK_HZ = 125_000_000,
    parameter int BAUD   = 921_600
) (
    input  logic       clk,
    input  logic       rst,
    input  logic [7:0] data,
    input  logic       valid,
    output logic       ready, 
    output logic       tx   
);

    localparam int CLKS_PER_BIT = (CLK_HZ + BAUD / 2) / BAUD; 

    logic [9:0] frame = '1; 
    logic [3:0] bits_left = '0;
    logic [$clog2(CLKS_PER_BIT+1)-1:0] count = '0;

    assign ready = (bits_left == 0);
    assign tx    = frame[0];

    always_ff @(posedge clk) begin
        if (rst) begin
            frame     <= '1;
            bits_left <= '0;
            count     <= '0;
        end else if (bits_left == 0) begin
            if (valid) begin
                frame     <= {1'b1, data, 1'b0};
                bits_left <= 4'd10;
                count     <= '0;
            end
        end else if (count == CLKS_PER_BIT - 1) begin
            count     <= '0;
            frame     <= {1'b1, frame[9:1]};
            bits_left <= bits_left - 1'b1;
        end else begin
            count <= count + 1'b1;
        end
    end

endmodule
