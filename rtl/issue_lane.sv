`ifndef ISSUE_PACKAGE_COMPILED
`include "issue_types.svh"
`endif

module issue_lane (
    input issue_types::instruction_t op,
    input logic [31:0] src1, src2,
    output issue_types::completion_t result
);
    logic taken;
    logic [31:0] alu_result;
    alu execute (
        .alu1(src1),
        .alu2(op.alu_src ? op.immediate : src2),
        .alu_ctrl(op.alu_ctrl),
        .alu_out(alu_result),
        .eq()
    );

    branch_unit compare (
        .rs1_data(src1),
        .rs2_data(src2),
        .branch_ctrl(op.branch_ctrl),
        .branch_taken(taken)
    );

    assign result.address = alu_result;
    assign result.store_data = src2;
    assign result.target = op.pc_ctrl == 2 ? {alu_result[31:1], 1'b0} : op.pc + op.immediate;
    assign result.redirect = op.pc_ctrl != 0 && (!op.branch || taken);
    always_comb begin
        case (op.result_src)
            3'd2: result.value = op.pc + 4;
            3'd3: result.value = op.immediate;
            3'd4: result.value = op.pc + op.immediate;
            default: result.value = alu_result;
        endcase
    end
endmodule
