`ifndef ISSUE_PACKAGE_COMPILED
`include "issue_types.svh"
`endif

module superscalar #(
    parameter bit GESTURE_IO = 0,
    parameter RAM_BITS = 17,
    parameter RAM_INIT = "data.hex",
    parameter INSTR_INIT_FILE = "program.hex"  // PYNQ: program file
) (
    input  logic        clk, rst, trigger,
    output logic [31:0] a0, issue_pc,
    output logic [1:0]  issue_count,
    input logic host_pending,
    input logic [31:0] host_word,
    output logic host_reply,
    output logic [31:0] reply_word
);
    import issue_types::*;

    logic [31:0] fetch_pc, word0, word1;
    instruction_t first, second;
    instruction_t lane0, lane1;
    logic valid0, valid1;
    logic pair_allowed, reads_first_result, same_destination;

    instr_mem #(.ADDRESS_WIDTH(12), .INIT_FILE(INSTR_INIT_FILE)) imem (  // PYNQ: 4 KiB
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

    // only pair independent ALU instructions
    assign reads_first_result = first.rd != 0 &&
                                (first.rd == second.rs1 || first.rd == second.rs2);
    assign same_destination = first.rd != 0 && first.rd == second.rd;
    assign pair_allowed = first.is_alu && second.is_alu &&
                          !reads_first_result && !same_destination;

    logic [31:0] registers [32];
    logic [31:0] src1_0, src2_0, src1_1, src2_1;

    always_comb begin
        src1_0 = lane0.rs1 == 0 ? 32'b0 : registers[lane0.rs1];
        src2_0 = lane0.rs2 == 0 ? 32'b0 : registers[lane0.rs2];
        src1_1 = lane1.rs1 == 0 ? 32'b0 : registers[lane1.rs1];
        src2_1 = lane1.rs2 == 0 ? 32'b0 : registers[lane1.rs2];
    end

    completion_t result0;
    logic [31:0] result1, operand_b1;
    issue_lane execute0 (
        .op(lane0),
        .src1(src1_0),
        .src2(src2_0),
        .result(result0)
    );

    assign operand_b1 = lane1.alu_src ? lane1.immediate : src2_1;
    alu execute1 (
        .alu1(src1_1),
        .alu2(operand_b1),
        .alu_ctrl(lane1.alu_ctrl),
        .alu_out(result1),
        .eq()
    );

    logic [31:0] memory_data, load_value, writeback0;
    logic button_selected, ai_selected, filter_selected, host_selected, store_enable;
    assign button_selected = result0.address == 32'h00020000;
    assign ai_selected     = GESTURE_IO && result0.address[31:4] == 28'h0002010;
    assign host_selected   = GESTURE_IO && result0.address[31:4] == 28'h0002020;
    assign filter_selected = GESTURE_IO && result0.address[31:4] == 28'h0002030;
    assign store_enable    = valid0 && !rst && lane0.store;
    logic [31:0] score, filtered_pixel;

    generate
        if (GESTURE_IO) begin : accelerator
            dot4 mac (.clk(clk), .rst(rst), .write_enable(store_enable && ai_selected),
                      .word_offset(result0.address[3:2]), .write_data(result0.store_data),
                      .score(score));
            conv3x3 filter (
                .clk(clk),
                .rst(rst),
                .write_enable(store_enable && filter_selected),
                .word_offset(result0.address[3:2]),
                .write_data(result0.store_data),
                .result(filtered_pixel)
            );
        end else begin
            assign score = 0;
            assign filtered_pixel = 0;
        end
    endgenerate

    assign host_reply = store_enable && host_selected && result0.address[3:2] == 2;
    assign reply_word = result0.store_data;
    always_comb begin
        load_value = memory_data;
        if (button_selected) load_value = {31'b0, trigger};
        if (filter_selected) load_value = filtered_pixel;
        if (ai_selected) load_value = score;
        if (host_selected)
            load_value = result0.address[3:2] == 0 ? {31'b0, host_pending} : host_word;
    end

    assign writeback0 = lane0.result_src == 3'd1 ? load_value : result0.value;

    // PYNQ: block RAM on the falling edge so loads are ready this cycle
    data_mem #(.ADDRESS_WIDTH(RAM_BITS), .INIT_FILE(RAM_INIT), .FALLING_EDGE(1)) dmem (
        .clk(clk),
        .a(result0.address),
        .wd(result0.store_data),
        .we(store_enable && !button_selected && !ai_selected && !host_selected && !filter_selected),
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
                // flush sequential fetch on taken branch/jump
                fetch_pc <= result0.target;
                valid0 <= 0;
                valid1 <= 0;
            end else begin
                lane0 <= first;
                lane1 <= second;
                valid0 <= 1;
                valid1 <= pair_allowed;
                fetch_pc <= fetch_pc + (pair_allowed ? 32'd8 : 32'd4);
            end
        end
    end
endmodule
