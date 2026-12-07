module instr_mem (
    input  logic [31:0] a,
    output logic [31:0] rd, rd_next
);
    function automatic logic [31:0] instruction(input logic [6:0] word_address);
        case (word_address)
            `include "output_files/gesture_words.svh"
            default: instruction = 32'b0;
        endcase
    endfunction

    // 512B word-addressed ROM; 0xbfc00000 maps to word 0
    assign rd = instruction(a[8:2]);
    assign rd_next = instruction(a[8:2] + 7'd1);
endmodule
