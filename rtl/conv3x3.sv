module conv3x3 (
    input  logic        clk, rst, write_enable,
    input  logic [1:0]  word_offset,
    input  logic [31:0] write_data,
    output logic [31:0] result
);
    logic signed [7:0] kernel [3][3];
    logic [7:0] previous_row [8], two_rows_back [8];
    logic [7:0] left_pixel [3], far_left_pixel [3], right_pixel [3];
    logic [2:0] x, y;
    logic signed [31:0] sum;

    assign right_pixel[0] = two_rows_back[x];
    assign right_pixel[1] = previous_row[x];
    assign right_pixel[2] = write_data[7:0];

    function automatic logic signed [31:0] weighted_pixel(
        input logic [7:0] pixel, input logic signed [7:0] weight
    );
        return $signed({1'b0, pixel}) * weight;
    endfunction

    always_comb begin
        sum = 0;
        for (int row = 0; row < 3; row++) begin
            sum += weighted_pixel(far_left_pixel[row], kernel[row][0]);
            sum += weighted_pixel(left_pixel[row],     kernel[row][1]);
            sum += weighted_pixel(right_pixel[row],    kernel[row][2]);
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            x <= 0;
            y <= 0;
            result <= 0;
        end else if (write_enable) begin
            if (word_offset < 3) begin
                // word_offset 0..2 loads a 3-byte kernel row
                for (int col = 0; col < 3; col++)
                    kernel[word_offset][col] <= write_data[8*col +: 8];
            end else begin
                previous_row[x] <= right_pixel[2];
                two_rows_back[x] <= right_pixel[1];
                for (int row = 0; row < 3; row++) begin
                    far_left_pixel[row] <= left_pixel[row];
                    left_pixel[row] <= right_pixel[row];
                end

                // bit 31 = valid 3x3 window, ReLU clamps < 0
                result <= 0;
                if (x >= 2 && y >= 2)
                    result <= {1'b1, sum < 0 ? 31'd0 : sum[30:0]};

                x <= x + 1'b1;
                if (x == 7) y <= y + 1'b1;
            end
        end
    end
endmodule
