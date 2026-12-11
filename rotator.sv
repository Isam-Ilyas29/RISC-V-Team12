module rotator #(
    parameter string SIN_FILE = "sincos_q14.hex"
) (
    input  logic               clk,
    input  logic               in_valid,
    input  logic        [15:0] len,      // mm
    input  logic        [15:0] phi,
    output logic               out_valid,
    output logic signed [31:0] px,       // mm
    output logic signed [31:0] py
);

    logic signed [15:0] sin_table[1024];
    initial $readmemh(SIN_FILE, sin_table);

    logic        [15:0] phi_r, len_r;
    logic               valid_r;
    logic        [ 9:0] i;
    logic signed [15:0] cos_q, sin_q;
    logic        [15:0] len_q;
    logic               valid_q;
    logic signed [32:0] prod_x, prod_y;

    assign i      = phi_r[15:6];
    assign prod_x = $signed({1'b0, len_q}) * cos_q;
    assign prod_y = $signed({1'b0, len_q}) * sin_q;

    always_ff @(posedge clk) begin
        phi_r     <= phi;
        len_r     <= len;
        valid_r   <= in_valid;
        cos_q     <= sin_table[i + 10'd256];
        sin_q     <= sin_table[i];
        len_q     <= len_r;
        valid_q   <= valid_r;
        px        <= 32'(prod_x >>> 14);
        py        <= 32'(prod_y >>> 14);
        out_valid <= valid_q;
    end

endmodule
