module instr_mem #(
    parameter ADDRESS_WIDTH = 9,
    parameter INIT_FILE = "program.hex",
    parameter BLOCK_OFFSET_LENGTH = 2
) (
    input  logic [                        31:0]       a,        // Same width as PC
    output logic [                        31:0]       rd,
    output logic [                        31:0]       rd_next,  // Next instruction for dual issue
    output logic [2**BLOCK_OFFSET_LENGTH-1 : 0][31:0] rd_block  // Complete line for the I-cache
);

    logic [7:0] instr_array[2**ADDRESS_WIDTH-1 : 0];


    initial begin
        $readmemh(INIT_FILE, instr_array);
    end

    always_comb begin
        // 4 bytes for one word (32 bits) since RV32i is byte addressable
        rd = {
            {instr_array[a[ADDRESS_WIDTH-1:0]+3]},
            {instr_array[a[ADDRESS_WIDTH-1:0]+2]},
            {instr_array[a[ADDRESS_WIDTH-1:0]+1]},
            {instr_array[a[ADDRESS_WIDTH-1:0]]}
        };

        rd_next = {
            {instr_array[a[ADDRESS_WIDTH-1:0]+7]},
            {instr_array[a[ADDRESS_WIDTH-1:0]+6]},
            {instr_array[a[ADDRESS_WIDTH-1:0]+5]},
            {instr_array[a[ADDRESS_WIDTH-1:0]+4]}
        };

        for (int i = 0; i < 2 ** BLOCK_OFFSET_LENGTH; ++i) begin
            rd_block[i] = {
                instr_array[a[ADDRESS_WIDTH-1:0]+4*i+3],
                instr_array[a[ADDRESS_WIDTH-1:0]+4*i+2],
                instr_array[a[ADDRESS_WIDTH-1:0]+4*i+1],
                instr_array[a[ADDRESS_WIDTH-1:0]+4*i]
            };
        end
    end

endmodule
