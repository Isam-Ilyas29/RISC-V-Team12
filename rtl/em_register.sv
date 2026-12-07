/*
Execute -> Memory Read : Pipeline Register
*/

module em_register (
    input logic        reg_write_e,
    input logic [ 2:0] result_src_e,
    input logic        mem_write_e,
    input logic [ 2:0] data_ctrl_e,
    input logic [31:0] ex_result_e,
    input logic [31:0] write_data_e,
    input logic [ 4:0] rd_e,
    input logic        clk,
    input logic        rst,

    output logic        reg_write_m,
    output logic [ 2:0] result_src_m,
    output logic        mem_write_m,
    output logic [ 2:0] data_ctrl_m,
    output logic [31:0] ex_result_m,
    output logic [31:0] write_data_m,
    output logic [ 4:0] rd_m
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
