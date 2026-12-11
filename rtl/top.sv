
module top #(
    parameter DATA_WIDTH = 32,
    parameter DATA_MEM_ADDR_WIDTH = 17,         // data memory size = 2^this bytes (17 = 128 KiB)
    parameter INSTR_INIT_FILE = "program.hex",  // program, as bytes from 0xBFC00000
    parameter DATA_INIT_FILE = "data.hex"       // initial data memory bytes ("" for none)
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
    // Signals -------------------------------------------------------------------------------------------------

    // PC
    logic [DATA_WIDTH-1:0] pc_f, pc_plus_4_f, pc_d, pc_plus_4_d, pc_e, pc_plus_4_e, pc_target_e;
    // Instruction
    logic [31:0] instr_f, instr_d;
    logic [4:0] rs1_d, rs2_d, rd_d, rs1_e, rs2_e, rd_e, rd_m, rd_w;
    // Control
    logic reg_write_d, alu_src_d, mem_write_d, branch_d;
    logic reg_write_e, alu_src_e, mem_write_e, branch_e, branch_taken_e, pc_src_e;
    logic reg_write_m, mem_write_m, mem_write1_m, mem_write2_m, reg_write_w, access_m;
    logic [1:0] pc_ctrl_d, pc_ctrl_e, pc_sel_e;
    logic [2:0] imm_src_d, result_src_d, data_ctrl_d, branch_ctrl_d;
    logic [2:0] result_src_e, data_ctrl_e, branch_ctrl_e, result_src_m, data_ctrl_m, data_ctrl1_m, data_ctrl2_m, result_src_w;
    logic [3:0] alu_ctrl_d, alu_ctrl_e;
    // Datapath
    logic [DATA_WIDTH-1:0] rf_rd1_d, rf_rd2_d, rd1_d, rd2_d, imm_ext_d;
    logic [DATA_WIDTH-1:0] rd1_e, rd2_e, imm_ext_e, src_a_e, write_data_e, src_b_e, alu_result_e, ex_result_e;
    logic [DATA_WIDTH-1:0] ex_result_m, write_data_m, read_data_m, ex_result1_m, write_data1_m, ex_result2_m, write_data2_m, ex_result_w, read_data_w, result_w;
    logic [DATA_WIDTH-1:0] memory_data_m, memory_data1_m, memory_data2_m, memory_data_w, load_data_w;
    logic trigger_address, trigger_address_w, io_address;
    // Hazard unit
    logic [1:0] forward_a_e, forward_b_e;
    logic stall_f, stall_d, flush_d, flush_e;

    // Read-only button input, immediately above the 128 KiB data RAM.
    // The button value goes through the M -> W register; the RAM's read data
    // comes out of the RAM's own output register in W (see data_mem).
    assign trigger_address = ex_result_m == 32'h00020000;
    assign io_address = ex_result_m[31:16] == 16'h0002 && !trigger_address;
    assign read_data_m = trigger_address ? {{(DATA_WIDTH - 1) {1'b0}}, trigger} : io_rdata;
    assign io_addr = ex_result_m[15:0];
    assign io_wdata = write_data_m;
    assign io_we = mem_write_m && !rst && io_address;

    // Next PC: PC+4 / PCE+imm (branch, jal) / ALU result (jalr), decided in Execute
    program_counter pc_unit (
        .clk       (clk),
        .rst       (rst),
        .en        (!stall_f),
        .pc_ctrl   (pc_sel_e),
        .pc_target (pc_target_e),
        .alu_result(alu_result_e),
        .pc        (pc_f),
        .pc_plus_4 (pc_plus_4_f)
    );

    assign pc_target_e = pc_e + imm_ext_e;

    // FETCH -------------------------------------------------------------------------------------------------
    // 4 KiB: 0xBFC00000-0xBFC00FFF in the memory map
    instr_mem #(
        .ADDRESS_WIDTH(12),
        .INIT_FILE    (INSTR_INIT_FILE)
    ) imem (
        .a (pc_f),
        .rd(instr_f)
    );

    fd_register fd_reg (
        .clk        (clk),
        .en         (!stall_d),
        .clr        (flush_d || rst),
        .instr_f    (instr_f),
        .pc_f       (pc_f),
        .pc_plus_4_f(pc_plus_4_f),
        .instr_d    (instr_d),
        .pc_d       (pc_d),
        .pc_plus_4_d(pc_plus_4_d)
    );

    // DECODE -------------------------------------------------------------------------------------------------
    assign rs1_d = instr_d[19:15];
    assign rs2_d = instr_d[24:20];
    assign rd_d  = instr_d[11:7];

    control_unit cu (
        .opcode     (instr_d[6:0]),
        .funct3     (instr_d[14:12]),
        .funct7     (instr_d[30]),
        .reg_write  (reg_write_d),
        .alu_src    (alu_src_d),
        .mem_write  (mem_write_d),
        .imm_src    (imm_src_d),
        .result_src (result_src_d),
        .alu_ctrl   (alu_ctrl_d),
        .data_ctrl  (data_ctrl_d),
        .branch_ctrl(branch_ctrl_d),
        .branch     (branch_d),
        .pc_ctrl    (pc_ctrl_d)
    );

    reg_file rf (
        .clk(clk),
        .we3(reg_write_w && !rst),
        .ad1(rs1_d),
        .ad2(rs2_d),
        .ad3(rd_w),
        .wd3(result_w),
        .a0 (a0),
        .rd1(rf_rd1_d),
        .rd2(rf_rd2_d)
    );

    assign rd1_d = (reg_write_w && rd_w != 0 && rd_w == rs1_d) ? result_w : rf_rd1_d;
    assign rd2_d = (reg_write_w && rd_w != 0 && rd_w == rs2_d) ? result_w : rf_rd2_d;

    sign_extend ext (
        .imm    (instr_d[31:7]),
        .imm_src(imm_src_d),
        .imm_op (imm_ext_d)
    );

    de_register de_reg (
        .clk          (clk),
        .clr          (flush_e || rst),
        .reg_write_d  (reg_write_d),
        .result_src_d (result_src_d),
        .mem_write_d  (mem_write_d),
        .alu_ctrl_d   (alu_ctrl_d),
        .alu_src_d    (alu_src_d),
        .data_ctrl_d  (data_ctrl_d),
        .branch_ctrl_d(branch_ctrl_d),
        .branch_d     (branch_d),
        .pc_ctrl_d    (pc_ctrl_d),
        .rd1_d        (rd1_d),
        .rd2_d        (rd2_d),
        .pc_d         (pc_d),
        .pc_plus_4_d  (pc_plus_4_d),
        .imm_ext_d    (imm_ext_d),
        .rs1_d        (rs1_d),
        .rs2_d        (rs2_d),
        .rd_d         (rd_d),
        .reg_write_e  (reg_write_e),
        .result_src_e (result_src_e),
        .mem_write_e  (mem_write_e),
        .alu_ctrl_e   (alu_ctrl_e),
        .alu_src_e    (alu_src_e),
        .data_ctrl_e  (data_ctrl_e),
        .branch_ctrl_e(branch_ctrl_e),
        .branch_e     (branch_e),
        .pc_ctrl_e    (pc_ctrl_e),
        .rd1_e        (rd1_e),
        .rd2_e        (rd2_e),
        .pc_e         (pc_e),
        .pc_plus_4_e  (pc_plus_4_e),
        .imm_ext_e    (imm_ext_e),
        .rs1_e        (rs1_e),
        .rs2_e        (rs2_e),
        .rd_e         (rd_e)
    );

    // EXECUTE -------------------------------------------------------------------------------------------------
    always_comb begin
        case (forward_a_e)
            2'b10:   src_a_e = ex_result_m;
            2'b01:   src_a_e = result_w;
            default: src_a_e = rd1_e;
        endcase
        case (forward_b_e)
            2'b10:   write_data_e = ex_result_m;
            2'b01:   write_data_e = result_w;
            default: write_data_e = rd2_e;
        endcase
    end

    branch_unit bu (
        .rs1_data    (src_a_e),
        .rs2_data    (write_data_e),
        .branch_ctrl (branch_ctrl_e),
        .branch_taken(branch_taken_e)
    );

    assign pc_sel_e = (branch_e && !branch_taken_e) ? 2'b00 : pc_ctrl_e;
    assign pc_src_e = pc_sel_e != 2'b00;

    mux src_b_mux (
        .in0(write_data_e),
        .in1(imm_ext_e),
        .sel(alu_src_e),
        .out(src_b_e)
    );

    alu alu_unit (
        .alu1    (src_a_e),
        .alu2    (src_b_e),
        .alu_ctrl(alu_ctrl_e),
        .alu_out (alu_result_e),
        .eq      ()               // unused: branch_unit does the comparisons
    );

    em_register em_reg (
        .clk         (clk),
        .reg_write_e (reg_write_e),
        .result_src_e(result_src_e),
        .mem_write_e (mem_write_e),
        .data_ctrl_e (data_ctrl_e),
        .ex_result_e (ex_result_e),
        .write_data_e(write_data_e),
        .rd_e        (rd_e),
        .reg_write_m (reg_write_m),
        .result_src_m(result_src_m),
        .mem_write_m (mem_write_m),
        .data_ctrl_m (data_ctrl_m),
        .ex_result_m (ex_result_m),
        .write_data_m(write_data_m),
        .rd_m        (rd_m)
    );

    // MEMORY -------------------------------------------------------------------------------------------------
    // Block RAM on the falling edge, so a cache miss gets its data within M

    //4 way associative write through cache, with 2 stages
    data_mem #(
        .ADDRESS_WIDTH(DATA_MEM_ADDR_WIDTH),
        .INIT_FILE    (DATA_INIT_FILE),
        .FALLING_EDGE (1)
    ) dmem (
        .a        (ex_result2_m),
        .wd       (write_data2_m),
        .we       (mem_write2_m),
        .data_ctrl(data_ctrl2_m),
        .clk      (clk),
        .rd       (memory_data2_m)
    );

        cache l_one (
        .a          (ex_result_m),
        .wd         (write_data_m),
        .we         (mem_write_m && !rst && !trigger_address && !io_address),
        .data_ctrl  (data_ctrl_m),
        .clk        (clk),
        .rd         (memory_data1_m),
        .mem_access ((mem_write_m || result_src_m == 3'b001) && !rst && !trigger_address && !io_address),
        .data_out   (memory_data_m),
        .D_a        (ex_result1_m),
        .D_wd       (write_data1_m),
        .D_we       (mem_write1_m),
        .D_data_ctrl(data_ctrl1_m),
        .D_access   (access_m)
    );

    cache #(.SET_LENGTH(4), .TAG_LENGTH(26)) l_two (
        .a          (ex_result1_m),
        .wd         (write_data1_m),
        .we         (mem_write1_m),
        .data_ctrl  (data_ctrl1_m),
        .clk        (clk),
        .rd         (memory_data2_m),
        .mem_access (access_m),
        .data_out   (memory_data1_m),
        .D_a        (ex_result2_m),
        .D_wd       (write_data2_m),
        .D_we       (mem_write2_m),
        .D_data_ctrl(data_ctrl2_m),
        .D_access   ()
    );


    // Cache output goes to W in step with the M -> W register
    always_ff @(posedge clk) begin
        trigger_address_w <= trigger_address || io_address;  // either one bypasses the cache
        memory_data_w     <= memory_data_m;
    end

    mw_register mw_reg (
        .clk         (clk),
        .reg_write_m (reg_write_m),
        .result_src_m(result_src_m),
        .ex_result_m (ex_result_m),
        .read_data_m (read_data_m),
        .rd_m        (rd_m),
        .reg_write_w (reg_write_w),
        .result_src_w(result_src_w),
        .ex_result_w (ex_result_w),
        .read_data_w (read_data_w),
        .rd_w        (rd_w)
    );

    // WRITEBACK -------------------------------------------------------------------------------------------------
    assign load_data_w = trigger_address_w ? read_data_w : memory_data_w;
    assign result_w = (result_src_w == 3'b001) ? load_data_w : ex_result_w;

    always_comb begin  // Can potentially make a mux4 
        case (result_src_e)
            3'b010:  ex_result_e = pc_plus_4_e;  // jal / jalr
            3'b011:  ex_result_e = imm_ext_e;  // lui
            3'b100:  ex_result_e = pc_target_e;  // auipc
            default: ex_result_e = alu_result_e;
        endcase
    end

    // HAZARD UNIT -------------------------------------------------------------------------------------------------
    hazard_unit hu (
        .Rs1D      (rs1_d),
        .Rs2D      (rs2_d),
        .Rs1E      (rs1_e),
        .Rs2E      (rs2_e),
        .RdE       (rd_e),
        .ResultSrcE(result_src_e),
        .PCSrcE    (pc_src_e),
        .RdM       (rd_m),
        .RegWriteM (reg_write_m),
        .RdW       (rd_w),
        .RegWriteW (reg_write_w),
        .ForwardAE (forward_a_e),
        .ForwardBE (forward_b_e),
        .StallF    (stall_f),
        .StallD    (stall_d),
        .FlushD    (flush_d),
        .FlushE    (flush_e)
    );

endmodule
