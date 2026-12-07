/*
Execute -> Memory Read : Pipeline Register
*/

module em_register #(
    DATA_WIDTH = 32
) (
    input logic                    reg_write_e,
    input logic [             2:0] result_src_e,
    input logic                    mem_write_e,
    input logic [             2:0] data_ctrl_e,
    input logic [DATA_WIDTH-1 : 0] ex_result_e,
    input logic [DATA_WIDTH-1 : 0] write_data_e,
    input logic [             4:0] rd_e,
    input logic                    clk,

    output logic                    reg_write_m,
    output logic [             2:0] result_src_m,
    output logic                    mem_write_m,
    output logic [             2:0] data_ctrl_m,
    output logic [DATA_WIDTH-1 : 0] ex_result_m,
    output logic [DATA_WIDTH-1 : 0] write_data_m,
    output logic [             4:0] rd_m
);

    always_ff @(posedge clk) begin
        reg_write_m  <= reg_write_e;
        result_src_m <= result_src_e;
        mem_write_m  <= mem_write_e;
        data_ctrl_m  <= data_ctrl_e;
        ex_result_m  <= ex_result_e;
        write_data_m <= write_data_e;
        rd_m         <= rd_e;
    end

endmodule
