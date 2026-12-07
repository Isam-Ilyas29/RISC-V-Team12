module program_counter #(
    parameter WIDTH = 32
) (
    input  logic               clk,
    input  logic               rst,
    input  logic               en,          // Low is equivalent to stall_f
    input  logic [        1:0] pc_ctrl,     // Decided in E
    input  logic [WIDTH-1 : 0] alu_result,  // jalr
    input  logic [WIDTH-1 : 0] pc_target,   // branch / jal (computed in E)
    output logic [WIDTH-1 : 0] pc,
    pc_plus_4
);

    logic [WIDTH-1 : 0] pc_jump;
    assign pc_plus_4 = pc + WIDTH'(4);
    assign pc_jump   = {alu_result[WIDTH-1:1], 1'b0};  // RISC-V enforces bit 0 to be 0

    always_ff @(posedge clk)
        // Instruction memory stretches 0xBFC00000-0xBFC00FFF in the brief's memory map
        if (rst)
            pc <= 32'hBFC00000;
        else if (en) begin
            case (pc_ctrl)
                2'b00:   pc <= pc_plus_4;
                2'b01:   pc <= pc_target;
                2'b10:   pc <= pc_jump;
                default: pc <= pc_plus_4;
            endcase
        end

endmodule
