module instr_mem #(
    parameter ADDRESS_WIDTH = 9
) (
    input  logic [31:0] a,  // Same width as PC
    output logic [31:0] rd,
    output logic [31:0] rd_next
);

    logic [7:0] instr_array[2**ADDRESS_WIDTH-1 : 0];


    initial begin
        $readmemh("program.hex", instr_array);
    end

    function automatic logic [31:0] read_word(input logic [31:0] address);
        logic [ADDRESS_WIDTH-1:0] offset;
        offset = address[ADDRESS_WIDTH-1:0];
        return {instr_array[offset + ADDRESS_WIDTH'(3)], instr_array[offset + ADDRESS_WIDTH'(2)],
                instr_array[offset + ADDRESS_WIDTH'(1)], instr_array[offset]};
    endfunction

    assign rd = read_word(a);
    assign rd_next = read_word(a + 4);
endmodule
