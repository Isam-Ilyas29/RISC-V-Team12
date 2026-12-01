
module top #(
    parameter DATA_WIDTH = 32
) (
    input  logic                  clk,
    input  logic                  rst,
    input  logic                  trigger,
    output logic [DATA_WIDTH-1:0] a0
);
    // Signals

    // PC
    logic [DATA_WIDTH-1:0] pc, pc_plus_4, pc_target;
    // Instruction
    logic [31:0] instr;
    // Control
    logic reg_write, alu_src, mem_write, branch_taken, D_we, l1_D_we, l1_D_access;
    logic [1:0] pc_ctrl;
    logic [2:0] imm_src, result_src, data_ctrl, branch_ctrl, D_data_ctrl, l1_D_data_ctrl;
    logic [3:0] alu_ctrl;
    // Datapath
    logic [DATA_WIDTH-1:0] rd1, rd2, imm_ext, src_b, alu_result, read_data, result, 
                            D_wd, D_a, memory_data, l1_D_a, l1_D_wd;
    logic [DATA_WIDTH-1:0] data_out, l2_data_out;
    logic trigger_address;

    // Read-only button input, immediately above the 128 KiB data RAM.
    assign trigger_address = alu_result == 32'h00020000;
    assign read_data = trigger_address ? {{(DATA_WIDTH-1){1'b0}}, trigger} : data_out;

    // Next PC: PC+4 / PC+imm (branch) / ALU result (jump)
    program_counter pc_unit (
        .clk       (clk),
        .rst       (rst),
        .pc_ctrl   (pc_ctrl),
        .immediate (imm_ext),   
        .alu_result(alu_result),
        .pc        (pc),        
        .pc_plus_4 (pc_plus_4)
    );

    // PC + imm, used as the result for AUIPC
    assign pc_target = pc + imm_ext;

    // FETCH
    instr_mem imem (
        .a (pc),
        .rd(instr)
    );

    // DECODE
    control_unit cu (
        .branch_taken(branch_taken),
        .opcode      (instr[6:0]),
        .funct3      (instr[14:12]),
        .funct7      (instr[30]),
        .reg_write   (reg_write),
        .alu_src     (alu_src),
        .mem_write   (mem_write),
        .imm_src     (imm_src),
        .result_src  (result_src),
        .alu_ctrl    (alu_ctrl),
        .data_ctrl   (data_ctrl),
        .branch_ctrl (branch_ctrl),
        .pc_ctrl     (pc_ctrl)
    );

    reg_file rf (
        .clk(clk),
        .we3(reg_write && !rst),
        .ad1(instr[19:15]),
        .ad2(instr[24:20]),
        .ad3(instr[11:7]),
        .wd3(result),
        .a0 (a0),
        .rd1(rd1),
        .rd2(rd2)
    );

    sign_extend ext (
        .imm    (instr[31:7]),
        .imm_src(imm_src),
        .imm_op (imm_ext)
    );

    // EXECUTE
    branch_unit bu (
        .rs1_data    (rd1),
        .rs2_data    (rd2),
        .branch_ctrl (branch_ctrl),
        .branch_taken(branch_taken)
    );

    mux src_b_mux (
        .in0(rd2),
        .in1(imm_ext),
        .sel(alu_src),
        .out(src_b)
    );

    alu alu_unit (
        .alu1    (rd1),
        .alu2    (src_b),
        .alu_ctrl(alu_ctrl),
        .alu_out (alu_result),
        .eq      ()             // unused: branch_unit does the comparisons
    );

    // MEMORY
    data_mem #(.ADDRESS_WIDTH(17)) dmem (
        .a        (D_a),
        .wd       (D_wd),
        .we       (D_we && !rst && !trigger_address),
        .data_ctrl(D_data_ctrl),
        .clk      (clk),
        .rd       (memory_data)
    );

    cache l_one (
        .a          (alu_result),
        .wd         (rd2),
        .we         (mem_write && !rst && !trigger_address),
        .data_ctrl  (data_ctrl),
        .clk        (clk),
        .rd         (l2_data_out),
        .mem_access ((mem_write || result_src == 3'b001) && !rst && !trigger_address),
        .data_out   (data_out),
        .D_a        (l1_D_a),
        .D_wd       (l1_D_wd),
        .D_we       (l1_D_we),
        .D_data_ctrl(l1_D_data_ctrl),
        .D_access   (l1_D_access)
    );

    cache #(.SET_LENGTH(4), .TAG_LENGTH(26)) l_two (
        .a          (l1_D_a),
        .wd         (l1_D_wd),
        .we         (l1_D_we),
        .data_ctrl  (l1_D_data_ctrl),
        .clk        (clk),
        .rd         (memory_data),
        .mem_access (l1_D_access),
        .data_out   (l2_data_out),
        .D_a        (D_a),
        .D_wd       (D_wd),
        .D_we       (D_we),
        .D_data_ctrl(D_data_ctrl),
        .D_access   ()
    );

    // WRITEBACK

    always_comb begin
        case (result_src)
            3'b000:  result = alu_result;  // ALU ops
            3'b001:  result = read_data;  // loads
            3'b010:  result = pc_plus_4;  // jal / jalr
            3'b011:  result = imm_ext;  // lui
            3'b100:  result = pc_target;  // auipc
            default: result = alu_result;
        endcase
    end

endmodule
