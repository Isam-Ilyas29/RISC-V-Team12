module dot4 (
    input  logic clk, rst, write_enable,
    input  logic [1:0] word_offset,
    input  logic [31:0] write_data,
    output logic signed [31:0] score
);
    logic [31:0] pixels;
    logic signed [15:0] product [4];

    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : multiply
            assign product[i] = $signed(pixels[i*8 +: 8]) * $signed(write_data[i*8 +: 8]);
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (rst) begin
            pixels <= 0;
            score <= 0;
        end else if (write_enable) begin
            case (word_offset)
                0: score <= write_data; // init with bias
                1: pixels <= write_data;
                2: score <= score + 32'(product[0]) + 32'(product[1])
                                  + 32'(product[2]) + 32'(product[3]);
                default: ;
            endcase
        end
    end
endmodule
