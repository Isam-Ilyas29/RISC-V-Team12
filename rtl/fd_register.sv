/*
Fetch -> Decode : Pipeline Register
*/

module fd_register #(
    DATA_WIDTH = 32;
) (
    input logic [DATA_WIDTH-1 : 0] instr_f, // rd
    input logic [DATA_WIDTH-1 : 0] pc_f,
    input logic [DATA_WIDTH-1 : 0] pc_plus_4_f,
    input logic clk,
    input logic en,  // stall_d
    input logic clr, // flush_d

    output logic [DATA_WIDTH-1 : 0] instr_d
    output logic [DATA_WIDTH-1 : 0] pc_d,
    output logic [DATA_WIDTH-1 : 0] pc_plus_4_d
);

    // if en, retain values
    // if clr, flush values

    if (en) instr_d = rd
    if (clr) instr_d = 1'b0;

    always @(posedge clk) begin
        if (clr) begin
            instr_d <= '0;
            pc_d <= '0;
            pc_plus_4_d <= '0;
        end else if (en) begin
            instr_f <= instr_d;
            pc_f <= pc_d;
            pc_plus_4_f <= pc_plus_4_d;
        end
    end

endmodule
