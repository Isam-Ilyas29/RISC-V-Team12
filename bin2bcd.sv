// Binary to decimal (BCD) conversion through shift and add 3
module bin2bcd #(
    parameter int WIDTH  = 16,
    parameter int DIGITS = 5
) (
    input  logic                clk,
    input  logic                start,
    input  logic [   WIDTH-1:0] bin,
    output logic [4*DIGITS-1:0] bcd = '0
);

    localparam int WW = 4 * DIGITS - 1;

    logic [   WIDTH-1:0] bin_shift;
    logic [      WW-1:0] work, adjusted;
    logic [$clog2(WIDTH+1)-1:0] bits_left = '0;

    always_comb begin
        adjusted = work;
        for (int d = 0; d < DIGITS - 1; d++)
            if (adjusted[4*d+:4] >= 5) adjusted[4*d+:4] = adjusted[4*d+:4] + 4'd3;
    end

    always_ff @(posedge clk) begin
        if (start) begin
            bin_shift <= bin;
            work      <= '0;
            bits_left <= WIDTH;
        end else if (bits_left != 0) begin
            work      <= {adjusted[WW-2:0], bin_shift[WIDTH-1]};
            bin_shift <= bin_shift << 1;
            bits_left <= bits_left - 1'b1;
            if (bits_left == 1) bcd <= {adjusted, bin_shift[WIDTH-1]};
        end
    end

endmodule
