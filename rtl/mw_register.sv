/*
Memory Read -> Writeback : Pipeline Register
*/

module mw_register #(
    DATA_WIDTH = 32
) (
    input logic                    reg_write_m,
    input logic [             2:0] result_src_m,
    input logic [DATA_WIDTH-1 : 0] ex_result_m,
    input logic [DATA_WIDTH-1 : 0] read_data_m,
    input logic [             4:0] rd_m,
    input logic                    clk,

    output logic                    reg_write_w,
    output logic [             2:0] result_src_w,
    output logic [DATA_WIDTH-1 : 0] ex_result_w,
    output logic [DATA_WIDTH-1 : 0] read_data_w,
    output logic [             4:0] rd_w
);

    always_ff @(posedge clk) begin
        reg_write_w  <= reg_write_m;
        result_src_w <= result_src_m;
        ex_result_w  <= ex_result_m;
        read_data_w  <= read_data_m;
        rd_w         <= rd_m;
    end

endmodule
