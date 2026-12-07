/*
Decode -> Execute : Pipeline Register
*/

module de_register #(
    DATA_WIDTH = 32
) (
    input logic                    reg_write_d,
    input logic [             2:0] result_src_d,
    input logic                    mem_write_d,
    input logic [             3:0] alu_ctrl_d,
    input logic                    alu_src_d,
    input logic [             2:0] data_ctrl_d,
    input logic [             2:0] branch_ctrl_d,
    input logic                    branch_d,
    input logic [             1:0] pc_ctrl_d,
    input logic [DATA_WIDTH-1 : 0] rd1_d,
    input logic [DATA_WIDTH-1 : 0] rd2_d,
    input logic [DATA_WIDTH-1 : 0] pc_d,
    input logic [DATA_WIDTH-1 : 0] pc_plus_4_d,
    input logic [DATA_WIDTH-1 : 0] imm_ext_d,
    input logic [             4:0] rs1_d,
    input logic [             4:0] rs2_d,
    input logic [             4:0] rd_d,
    input logic                    clk,
    input logic                    clr,            // flush_e

    output logic                      reg_write_e,
    output logic [               2:0] result_src_e,
    output logic                      mem_write_e,
    output logic [               3:0] alu_ctrl_e,
    output logic                      alu_src_e,
    output logic [               2:0] data_ctrl_e,
    output logic [               2:0] branch_ctrl_e,
    output logic                      branch_e,
    output logic [               1:0] pc_ctrl_e,
    output logic [DATA_WIDTH - 1 : 0] rd1_e,
    output logic [DATA_WIDTH - 1 : 0] rd2_e,
    output logic [DATA_WIDTH - 1 : 0] pc_e,
    output logic [DATA_WIDTH - 1 : 0] pc_plus_4_e,
    output logic [DATA_WIDTH - 1 : 0] imm_ext_e,
    output logic [               4:0] rs1_e,
    output logic [               4:0] rs2_e,
    output logic [               4:0] rd_e
);

    always_ff @(posedge clk) begin
        if (clr) begin
            // Bubble
            reg_write_e   <= '0;
            result_src_e  <= '0;
            mem_write_e   <= '0;
            alu_ctrl_e    <= '0;
            alu_src_e     <= '0;
            data_ctrl_e   <= '0;
            branch_ctrl_e <= '0;
            branch_e      <= '0;
            pc_ctrl_e     <= '0;
            rd1_e         <= '0;
            rd2_e         <= '0;
            pc_e          <= '0;
            pc_plus_4_e   <= '0;
            imm_ext_e     <= '0;
            rs1_e         <= '0;
            rs2_e         <= '0;
            rd_e          <= '0;
        end else begin
            reg_write_e   <= reg_write_d;
            result_src_e  <= result_src_d;
            mem_write_e   <= mem_write_d;
            alu_ctrl_e    <= alu_ctrl_d;
            alu_src_e     <= alu_src_d;
            data_ctrl_e   <= data_ctrl_d;
            branch_ctrl_e <= branch_ctrl_d;
            branch_e      <= branch_d;
            pc_ctrl_e     <= pc_ctrl_d;
            rd1_e         <= rd1_d;
            rd2_e         <= rd2_d;
            pc_e          <= pc_d;
            pc_plus_4_e   <= pc_plus_4_d;
            imm_ext_e     <= imm_ext_d;
            rs1_e         <= rs1_d;
            rs2_e         <= rs2_d;
            rd_e          <= rd_d;
        end
    end

endmodule
