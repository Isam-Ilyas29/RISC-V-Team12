`include "issue_types.svh"

module superscalar (
    input  logic        clk, rst, trigger,
    output logic [31:0] a0, issue_pc,
    output logic [1:0]  issue_count
);
    import issue_types::*;

    logic [31:0] fetch_pc, word0, word1;
    instruction_t first, second;
    instruction_t lane0, lane1;
    logic valid0, valid1;
    logic pair_allowed, reads_first_result, same_destination;

    //fetch & decode
    instr_mem imem (
        .a(fetch_pc),
        .rd(word0),
        .rd_next(word1)
    );

    issue_decode decode0 (
        .pc(fetch_pc),
        .instr(word0),
        .op(first)
    );

    issue_decode decode1 (
        .pc(fetch_pc + 4),
        .instr(word1),
        .op(second)
    );

    // Pair checking to prevent writing on same non0 reg
    // Only adjacent integer ALU instructions can share a cycle.
    assign reads_first_result = first.rd != 0 && (first.rd == second.rs1 || first.rd == second.rs2);
    assign same_destination = first.rd != 0 && first.rd == second.rd;
    assign pair_allowed = first.is_alu && second.is_alu && !reads_first_result && !same_destination;

    logic [31:0] registers [32];
    logic [31:0] src1_0, src2_0, src1_1, src2_1;

    // Combinational register reads; x0 always reads as zero.
    always_comb begin
        src1_0 = lane0.rs1 == 0 ? 32'b0 : registers[lane0.rs1];
        src2_0 = lane0.rs2 == 0 ? 32'b0 : registers[lane0.rs2];
        src1_1 = lane1.rs1 == 0 ? 32'b0 : registers[lane1.rs1];
        src2_1 = lane1.rs2 == 0 ? 32'b0 : registers[lane1.rs2];
    end
    //Source cases: src SOURCE_LANE so src1_0 is source 1, lane 0. 

    //Primary execution lane
    completion_t result0;
    logic [31:0] result1, operand_b1;

    issue_lane execute0 (
        .op(lane0),
        .src1(src1_0),
        .src2(src2_0),
        .result(result0)
    );

    //Secondary lane 
    assign operand_b1 = lane1.alu_src ? lane1.immediate : src2_1;

    alu execute1 (
        .alu1(src1_1),
        .alu2(operand_b1),
        .alu_ctrl(lane1.alu_ctrl),
        .alu_out(result1),
        .eq()
    );

    logic [31:0] memory_data, load_value, writeback0;
    logic button_selected;
    assign button_selected = result0.address == 32'h00020000;
    assign load_value = button_selected ? {31'b0, trigger} : memory_data;
    assign writeback0 = lane0.result_src == 3'd1 ? load_value : result0.value;

    //Memory transfers
    data_mem #(.ADDRESS_WIDTH(17)) dmem (
        .clk(clk),
        .a(result0.address),
        .wd(result0.store_data),
        .we(valid0 && !rst && lane0.store && !button_selected),
        .data_ctrl(lane0.data_ctrl),
        .rd(memory_data)
    );

    assign a0 = registers[10];
    assign issue_pc = lane0.pc;
    assign issue_count = rst || !valid0 ? 2'd0 : (valid1 ? 2'd2 : 2'd1);

    always_ff @(posedge clk) begin
        if (rst) begin
            fetch_pc <= 32'hbfc00000;
            valid0 <= 0;
            valid1 <= 0;
        end else begin
            if (valid0 && lane0.rd != 0)
                registers[lane0.rd] <= writeback0;
            if (valid1 && lane1.rd != 0)
                registers[lane1.rd] <= result1;

            if (valid0 && result0.redirect) begin
                // Discard the sequential fetch when a branch or jump changes the PC.
                fetch_pc <= result0.target;
                valid0 <= 0;
                valid1 <= 0;
            end else begin
                lane0 <= first;
                lane1 <= second;
                valid0 <= 1;
                valid1 <= pair_allowed;
                // When the pair splits, its second instruction is next in lane 0.
                fetch_pc <= fetch_pc + (pair_allowed ? 32'd8 : 32'd4);
            end
        end
    end
endmodule
