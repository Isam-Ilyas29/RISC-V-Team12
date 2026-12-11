// Register file for two lanes: four reads, two writes.
// A value being written this cycle can be read in the same cycle (W -> D bypass).
module reg_file_dual (
    input  logic        clk,
    input  logic        we0, we1,
    input  logic [4:0]  rd0, rd1,
    input  logic [31:0] wd0, wd1,
    input  logic [4:0]  rs [4],
    output logic [31:0] rdata [4],
    output logic [31:0] a0
);
    logic [31:0] registers [32];

    // The pairing check never lets both lanes write the same register
    always_ff @(posedge clk) begin
        if (we0 && rd0 != 0) registers[rd0] <= wd0;
        if (we1 && rd1 != 0) registers[rd1] <= wd1;
    end

    always_comb begin
        for (int i = 0; i < 4; i++) begin
            if (rs[i] == 0)                     rdata[i] = 32'b0;
            else if (we1 && rd1 == rs[i])       rdata[i] = wd1;
            else if (we0 && rd0 == rs[i])       rdata[i] = wd0;
            else                                rdata[i] = registers[rs[i]];
        end
    end

    assign a0 = registers[10];
endmodule
