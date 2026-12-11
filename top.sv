
module top #(
    parameter DATA_WIDTH = 32,
    parameter DATA_MEM_ADDR_WIDTH = 17,
    parameter DATA_INIT_FILE = "data.hex",
    parameter string PROGRAM_FILE = ""  // program.hex
) (
    input  logic                  clk,
    input  logic                  rst,
    input  logic                  trigger,
    output logic [DATA_WIDTH-1:0] a0,
    // Memory-mapped I/O (SLAM accelerator registers)
    output logic [15:0]           io_addr,
    output logic [DATA_WIDTH-1:0] io_wdata,
    output logic                  io_we,
    input  logic [DATA_WIDTH-1:0] io_rdata
);
    // Signals

    // PC
    logic [DATA_WIDTH-1:0] pc, pc_plus_4, pc_target;
    // Instruction
    logic [31:0] instr;
    // Control
    logic reg_write, alu_src, mem_write, branch_taken;
    logic [1:0] pc_ctrl;
    logic [2:0] imm_src, result_src, data_ctrl, branch_ctrl;
    logic [3:0] alu_ctrl;
    // Datapath
    logic [DATA_WIDTH-1:0] rd1, rd2, imm_ext, src_b, alu_result, read_data, result;
    logic [DATA_WIDTH-1:0] memory_data;
    logic trigger_address, io_address;

    // Read-only button input, immediately above the 128 KiB data RAM.
    assign trigger_address = alu_result == 32'h00020000;
    assign io_address = alu_result[31:16] == 16'h0002 && !trigger_address;
    assign read_data = trigger_address ? {{(DATA_WIDTH-1){1'b0}}, trigger} : io_address ? io_rdata : memory_data;
    assign io_addr = alu_result[15:0];
    assign io_wdata = rd2;
    assign io_we = mem_write && !rst && io_address;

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
    if (PROGRAM_FILE == "") begin : g_imem
        instr_mem imem (
            .a (pc),
            .rd(instr)
        );
    end else begin : g_rom
        // Same 512-byte ROM as instr_mem, loading PROGRAM_FILE (the SLAM program)
        logic [7:0] rom[511:0];
        initial $readmemh(PROGRAM_FILE, rom);
        assign instr = {rom[pc[8:0]+3], rom[pc[8:0]+2], rom[pc[8:0]+1], rom[pc[8:0]]};
    end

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
    data_mem #(.ADDRESS_WIDTH(DATA_MEM_ADDR_WIDTH), .INIT_FILE(DATA_INIT_FILE)) dmem (
        .a        (alu_result),
        .wd       (rd2),
        .we       (mem_write && !rst && !trigger_address && !io_address),
        .data_ctrl(data_ctrl),
        .clk      (clk),
        .rd       (memory_data)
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
