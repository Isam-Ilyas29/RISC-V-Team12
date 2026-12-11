// Static branch prediction in Fetch: jal and backward branches are taken.
// Uses the same rule as predict_taken in issue_decode, which Execute checks against.
module branch_predict (
    input  logic [31:0] pc, instr,
    output logic        taken,
    output logic [31:0] target
);
    logic is_jal, is_branch;
    logic [31:0] offset;

    assign is_jal    = instr[6:0] == 7'h6f;
    assign is_branch = instr[6:0] == 7'h63 && instr[14:13] != 2'b01;  // funct3 010 and 011 are undefined
    assign taken     = is_jal || (is_branch && instr[31]);

    sign_extend ext (
        .imm(instr[31:7]),
        .imm_src(is_jal ? 3'b011 : 3'b001),
        .imm_op(offset)
    );
    assign target = pc + offset;
endmodule
