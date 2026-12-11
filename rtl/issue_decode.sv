`ifndef ISSUE_PACKAGE_COMPILED
`include "issue_types.svh"
`endif

module issue_decode (
    input logic [31:0] pc, instr,
    output issue_types::instruction_t op
);
    logic write_rd;
    logic [2:0] imm_src;
    logic [6:0] opcode;
    logic is_alu, reads_rs1, reads_rs2;

    assign opcode    = instr[6:0];
    assign is_alu    = opcode == 7'h33 || opcode == 7'h13;
    assign reads_rs1 = is_alu || opcode == 7'h03 || opcode == 7'h23 || opcode == 7'h63 || opcode == 7'h67;
    assign reads_rs2 = opcode == 7'h33 || opcode == 7'h23 || opcode == 7'h63;

    // branch condition is evaluated during execute
    control_unit decode (
        .opcode(opcode),
        .funct3(instr[14:12]),
        .funct7(instr[30]),
        .reg_write(write_rd),
        .mem_write(op.store),
        .alu_src(op.alu_src),
        .alu_ctrl(op.alu_ctrl),
        .imm_src(imm_src),
        .result_src(op.result_src),
        .data_ctrl(op.data_ctrl),
        .branch_ctrl(op.branch_ctrl),
        .pc_ctrl(op.pc_ctrl),
        .branch()  // PYNQ: this control unit has a branch output instead of a branch_taken input
    );

    sign_extend ext (
        .imm(instr[31:7]),
        .imm_src(imm_src),
        .imm_op(op.immediate)
    );

    assign op.pc = pc;
    assign op.rs1 = reads_rs1 ? instr[19:15] : 0;
    assign op.rs2 = reads_rs2 ? instr[24:20] : 0;
    assign op.rd = write_rd ? instr[11:7] : 0;
    assign op.is_alu = is_alu;
    assign op.branch = opcode == 7'h63;

    // static prediction: jal and backward branches are taken, forward branches are not
    assign op.predict_taken = op.pc_ctrl == 1 && (!op.branch || op.immediate[31]);
endmodule
