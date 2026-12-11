// Five-stage dual-issue CPU with an instruction cache and L1 + L2 data caches.
`ifndef ISSUE_PACKAGE_COMPILED
`include "issue_types.svh"
`endif

module top #(
    parameter bit GESTURE_IO = 0,
    parameter RAM_BITS = 17,
    parameter RAM_INIT = "data.hex",
    parameter INSTR_INIT_FILE = "program.hex"
) (
    input  logic        clk, rst, trigger,
    output logic [31:0] a0, issue_pc,
    output logic [1:0]  issue_count,  // instructions completed this cycle
    input  logic        host_pending,
    input  logic [31:0] host_word,
    output logic        host_reply,
    output logic [31:0] reply_word
);
    import issue_types::*;

    // Hazard signals
    logic mem_stall;         // a load in M is waiting for data memory: every stage holds
    logic load_use, issue0, issue1, split_d, redirect_e;
    completion_t result0_e;  // lane 0 result, including the redirect target
    logic [2:0] forward_e [4];

    // FETCH -------------------------------------------------------------------------------------------------
    logic [31:0] pc_f, next_pc_f, word0_f, word1_f, imem_a, target0_f, target1_f;
    logic [3:0][31:0] imem_line;
    logic icache_stall, next_valid_f, taken0_f, taken1_f, take_two_f;

    instr_mem #(.ADDRESS_WIDTH(12), .INIT_FILE(INSTR_INIT_FILE)) imem (
        .a(imem_a),
        .rd(),
        .rd_next(),
        .rd_block(imem_line)
    );

    instruction_cache icache (
        .clk(clk),
        .rst(rst),
        .addr(pc_f),
        .out(word0_f),
        .stall(icache_stall),
        .out_next(word1_f),
        .next_valid(next_valid_f),
        .rd(imem_line),
        .a(imem_a)
    );

    branch_predict predict0 (.pc(pc_f),         .instr(word0_f), .taken(taken0_f), .target(target0_f));
    branch_predict predict1 (.pc(pc_f + 32'd4), .instr(word1_f), .taken(taken1_f), .target(target1_f));

    // Only one instruction fits if Decode kept one. A pair must be in one cache line,
    // and nothing is fetched after a branch that is predicted taken.
    assign take_two_f = !split_d && next_valid_f && !taken0_f;

    always_comb begin
        if (icache_stall)                next_pc_f = pc_f;
        else if (taken0_f)               next_pc_f = target0_f;
        else if (take_two_f && taken1_f) next_pc_f = target1_f;
        else                             next_pc_f = pc_f + (take_two_f ? 32'd8 : 32'd4);
    end

    // F -> D
    logic [31:0] pc0_d, pc1_d, instr0_d, instr1_d;
    logic valid0_d, valid1_d;

    always_ff @(posedge clk) begin
        if (rst) begin
            pc_f     <= 32'hBFC00000;
            valid0_d <= 1'b0;
            valid1_d <= 1'b0;
        end else if (!mem_stall) begin
            if (redirect_e) begin
                pc_f     <= result0_e.target;
                valid0_d <= 1'b0;
                valid1_d <= 1'b0;
            end else if (!load_use) begin
                pc_f <= next_pc_f;
                if (split_d) begin
                    // second did not issue: move it to the first slot and refill behind it
                    pc0_d    <= pc1_d;
                    instr0_d <= instr1_d;
                    valid0_d <= 1'b1;
                    pc1_d    <= pc_f;
                    instr1_d <= word0_f;
                    valid1_d <= !icache_stall;
                end else begin
                    pc0_d    <= pc_f;
                    instr0_d <= word0_f;
                    valid0_d <= !icache_stall;
                    pc1_d    <= pc_f + 32'd4;
                    instr1_d <= word1_f;
                    valid1_d <= take_two_f;
                end
            end
        end
    end

    // DECODE -------------------------------------------------------------------------------------------------
    instruction_t first_d, second_d;
    logic [4:0]  rs_d [4];
    logic [31:0] rdata_d [4];

    issue_decode decode0 (.pc(pc0_d), .instr(instr0_d), .op(first_d));
    issue_decode decode1 (.pc(pc1_d), .instr(instr1_d), .op(second_d));

    assign rs_d[0] = first_d.rs1;
    assign rs_d[1] = first_d.rs2;
    assign rs_d[2] = second_d.rs1;
    assign rs_d[3] = second_d.rs2;

    assign split_d = issue0 && valid1_d && !issue1;

    // Writeback signals
    logic valid0_w, valid1_w;
    logic [4:0]  rd0_w, rd1_w;
    logic [31:0] result0_w, result1_w, pc_w;

    reg_file_dual rf (
        .clk(clk),
        .we0(valid0_w && !rst),
        .we1(valid1_w && !rst),
        .rd0(rd0_w),
        .rd1(rd1_w),
        .wd0(result0_w),
        .wd1(result1_w),
        .rs(rs_d),
        .rdata(rdata_d),
        .a0(a0)
    );

    // D -> E
    instruction_t lane0_e, lane1_e;
    logic valid0_e, valid1_e;
    logic [31:0] rdata_e [4];

    always_ff @(posedge clk) begin
        if (rst) begin
            valid0_e <= 1'b0;
            valid1_e <= 1'b0;
        end else if (!mem_stall) begin
            valid0_e <= issue0 && !redirect_e;
            valid1_e <= issue1 && !redirect_e;
            lane0_e  <= first_d;
            lane1_e  <= second_d;
            rdata_e  <= rdata_d;
        end
    end

    // EXECUTE -------------------------------------------------------------------------------------------------
    logic valid0_m, valid1_m;
    logic [31:0] result1_m;
    completion_t result0_m;
    logic [31:0] src_e [4];
    logic [31:0] operand_b1_e, result1_e;

    always_comb begin
        for (int i = 0; i < 4; i++) begin
            case (forward_e[i])
                3'd1:    src_e[i] = result0_m.value;
                3'd2:    src_e[i] = result1_m;
                3'd3:    src_e[i] = result0_w;
                3'd4:    src_e[i] = result1_w;
                default: src_e[i] = rdata_e[i];
            endcase
        end
    end

    // Lane 0: any instruction. Also checks the branch prediction.
    issue_lane execute0 (
        .op(lane0_e),
        .src1(src_e[0]),
        .src2(src_e[1]),
        .result(result0_e)
    );

    // Lane 1: ALU instructions only
    assign operand_b1_e = lane1_e.alu_src ? lane1_e.immediate : src_e[3];
    alu execute1 (
        .alu1(src_e[2]),
        .alu2(operand_b1_e),
        .alu_ctrl(lane1_e.alu_ctrl),
        .alu_out(result1_e),
        .eq()
    );

    assign redirect_e = valid0_e && result0_e.redirect;

    // E -> M
    instruction_t lane0_m;
    logic [4:0] rd1_m;

    always_ff @(posedge clk) begin
        if (rst) begin
            valid0_m <= 1'b0;
            valid1_m <= 1'b0;
        end else if (!mem_stall) begin
            valid0_m  <= valid0_e;
            valid1_m  <= valid1_e && !redirect_e;  // lane 1 is younger than the branch in lane 0
            lane0_m   <= lane0_e;
            result0_m <= result0_e;
            rd1_m     <= lane1_e.rd;
            result1_m <= result1_e;
        end
    end

    // MEMORY -------------------------------------------------------------------------------------------------
    logic [31:0] address_m, memory_data, cache_data, load_value_m, writeback0_m;
    logic button_selected, ai_selected, filter_selected, host_selected, memory_selected;
    logic store_enable, load_enable, crosses_word, cache_access, memory_ready, flush;
    logic [31:0] score, filtered_pixel;

    assign address_m       = result0_m.address;
    assign button_selected = address_m == 32'h00020000;
    assign ai_selected     = GESTURE_IO && address_m[31:4] == 28'h0002010;
    assign host_selected   = GESTURE_IO && address_m[31:4] == 28'h0002020;
    assign filter_selected = GESTURE_IO && address_m[31:4] == 28'h0002030;
    assign memory_selected = !button_selected && !ai_selected && !host_selected && !filter_selected;
    assign store_enable    = valid0_m && !rst && lane0_m.store;
    assign load_enable     = valid0_m && !rst && lane0_m.result_src == 3'd1;

    // Accesses that cross a word boundary skip the caches
    assign crosses_word = (lane0_m.data_ctrl[1:0] == 2 && address_m[1:0] != 0) ||
                          (lane0_m.data_ctrl[1:0] == 1 && address_m[1:0] == 3);
    assign cache_access = (store_enable || load_enable) && memory_selected && !crosses_word;
    assign flush        = store_enable && memory_selected && crosses_word;  // cached words may be out of date

    logic [31:0] l2_data, l2_address, l2_write_data, miss_address;
    logic [2:0]  l2_data_ctrl, miss_data_ctrl;
    logic l2_access, l2_write, miss_access;

    cache l_one (
        .clk(clk),
        .a(address_m),
        .wd(result0_m.store_data),
        .we(lane0_m.store),
        .data_ctrl(lane0_m.data_ctrl),
        .rd(l2_data),
        .mem_access(cache_access),
        .rd_valid(!mem_stall),
        .flush(flush),
        .data_out(cache_data),
        .D_a(l2_address),
        .D_wd(l2_write_data),
        .D_we(l2_write),
        .D_data_ctrl(l2_data_ctrl),
        .D_access(l2_access)
    );

    cache #(.SET_LENGTH(4), .TAG_LENGTH(26)) l_two (
        .clk(clk),
        .a(l2_address),
        .wd(l2_write_data),
        .we(l2_write),
        .data_ctrl(l2_data_ctrl),
        .rd(memory_data),
        .mem_access(l2_access),
        .rd_valid(memory_ready),
        .flush(flush),
        .data_out(l2_data),
        .D_a(miss_address),
        .D_wd(),
        .D_we(),
        .D_data_ctrl(miss_data_ctrl),
        .D_access(miss_access)
    );

    // A load that misses both caches waits one cycle for the block RAM
    assign mem_stall = load_enable && memory_selected && (miss_access || crosses_word) && !memory_ready;
    always_ff @(posedge clk) memory_ready <= mem_stall;

    data_mem #(.ADDRESS_WIDTH(RAM_BITS), .INIT_FILE(RAM_INIT)) dmem (
        .clk(clk),
        .a(crosses_word ? address_m : miss_address),
        .wd(result0_m.store_data),
        .we(store_enable && memory_selected),
        .data_ctrl(crosses_word ? lane0_m.data_ctrl : miss_data_ctrl),
        .rd(memory_data)
    );

    generate
        if (GESTURE_IO) begin : accelerator
            dot4 mac (
                .clk(clk),
                .rst(rst),
                .write_enable(store_enable && ai_selected),
                .word_offset(address_m[3:2]),
                .write_data(result0_m.store_data),
                .score(score)
            );
            conv3x3 filter (
                .clk(clk),
                .rst(rst),
                .write_enable(store_enable && filter_selected),
                .word_offset(address_m[3:2]),
                .write_data(result0_m.store_data),
                .result(filtered_pixel)
            );
        end else begin
            assign score = 0;
            assign filtered_pixel = 0;
        end
    endgenerate

    assign host_reply = store_enable && host_selected && address_m[3:2] == 2;
    assign reply_word = result0_m.store_data;

    always_comb begin
        load_value_m = crosses_word ? memory_data : cache_data;
        if (button_selected) load_value_m = {31'b0, trigger};
        if (filter_selected) load_value_m = filtered_pixel;
        if (ai_selected) load_value_m = score;
        if (host_selected) load_value_m = address_m[3:2] == 0 ? {31'b0, host_pending} : host_word;
    end

    assign writeback0_m = lane0_m.result_src == 3'd1 ? load_value_m : result0_m.value;

    // M -> W
    // W also holds during mem_stall, so a value being forwarded to E is still there afterwards
    always_ff @(posedge clk) begin
        if (rst) begin
            valid0_w <= 1'b0;
            valid1_w <= 1'b0;
        end else if (!mem_stall) begin
            valid0_w  <= valid0_m;
            valid1_w  <= valid1_m;
            rd0_w     <= lane0_m.rd;
            rd1_w     <= rd1_m;
            result0_w <= writeback0_m;
            result1_w <= result1_m;
            pc_w      <= lane0_m.pc;
        end
    end

    // WRITEBACK -------------------------------------------------------------------------------------------------
    assign issue_pc    = pc_w;
    assign issue_count = rst || mem_stall ? 2'd0 : 2'(valid0_w) + 2'(valid1_w);

    // HAZARD UNIT -------------------------------------------------------------------------------------------------
    hazard_unit_dual hu (
        .first_d(first_d),
        .second_d(second_d),
        .valid0_d(valid0_d),
        .valid1_d(valid1_d),
        .lane0_e(lane0_e),
        .lane1_e(lane1_e),
        .valid0_e(valid0_e),
        .rd0_m(lane0_m.rd),
        .rd1_m(rd1_m),
        .rd0_w(rd0_w),
        .rd1_w(rd1_w),
        .write0_m(valid0_m),
        .write1_m(valid1_m),
        .write0_w(valid0_w),
        .write1_w(valid1_w),
        .load_use(load_use),
        .issue0(issue0),
        .issue1(issue1),
        .forward_e(forward_e)
    );
endmodule
