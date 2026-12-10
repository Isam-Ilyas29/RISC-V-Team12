// Byte-addressed data memory, split into 4 byte-wide banks so it maps to block RAM
// Reads and writes happen on the rising clock edge (falling edge if FALLING_EDGE = 1)
module data_mem #(
    parameter ADDRESS_WIDTH = 9,
    parameter INIT_FILE = "data.hex",
    parameter FALLING_EDGE = 0
) (
    input logic [31:0] a,          // ALU result
    input logic [31:0] wd,         // Write data
    input logic        we,         // Write enable
    input logic [ 2:0] data_ctrl,  // Data control (synonymous to funct3)
    input logic        clk,

    output logic [31:0] rd  // Read data
);

    // data_ctrl
    localparam LB  = 3'b000;
    localparam LH  = 3'b001;
    localparam LW  = 3'b010;
    localparam LBU = 3'b100;
    localparam LHU = 3'b101;
    localparam SB  = 3'b000;
    localparam SH  = 3'b001;

    localparam ROW_WIDTH = ADDRESS_WIDTH - 2;
    localparam ROWS = 2 ** ROW_WIDTH;

    (* ram_style = "block" *) logic [7:0] bank0[ROWS-1:0];
    (* ram_style = "block" *) logic [7:0] bank1[ROWS-1:0];
    (* ram_style = "block" *) logic [7:0] bank2[ROWS-1:0];
    (* ram_style = "block" *) logic [7:0] bank3[ROWS-1:0];

    // Load the init file as bytes, then split them across the banks
    logic [7:0] init_bytes[2**ADDRESS_WIDTH-1:0];
    initial begin
        if (INIT_FILE != "") $readmemh(INIT_FILE, init_bytes);
        for (int r = 0; r < ROWS; r++) begin
            bank0[r] = init_bytes[4*r];
            bank1[r] = init_bytes[4*r+1];
            bank2[r] = init_bytes[4*r+2];
            bank3[r] = init_bytes[4*r+3];
        end
    end

    // Row for each bank: banks below the offset use the next row
    logic [ROW_WIDTH-1:0] row, row0, row1, row2, row3;
    logic [1:0] offset;
    assign row    = a[ADDRESS_WIDTH-1:2];
    assign offset = a[1:0];
    assign row0   = row + ROW_WIDTH'(offset > 2'd0);
    assign row1   = row + ROW_WIDTH'(offset > 2'd1);
    assign row2   = row + ROW_WIDTH'(offset > 2'd2);
    assign row3   = row;

    // Which byte of the word each bank holds
    logic [1:0] j0, j1, j2, j3;
    assign j0 = 2'd0 - offset;
    assign j1 = 2'd1 - offset;
    assign j2 = 2'd2 - offset;
    assign j3 = 2'd3 - offset;

    // Number of bytes a store writes
    logic [2:0] store_bytes;
    always_comb begin
        case (data_ctrl)
            SB:      store_bytes = 3'd1;
            SH:      store_bytes = 3'd2;
            default: store_bytes = 3'd4;  // sw
        endcase
    end

    // Write enable for each bank
    logic we0, we1, we2, we3;
    assign we0 = we && ({1'b0, j0} < store_bytes);
    assign we1 = we && ({1'b0, j1} < store_bytes);
    assign we2 = we && ({1'b0, j2} < store_bytes);
    assign we3 = we && ({1'b0, j3} < store_bytes);

    // Registered bank outputs
    logic [7:0] q0, q1, q2, q3;
    logic [1:0] offset_q;
    logic [2:0] ctrl_q;

    logic mem_clk;
    assign mem_clk = FALLING_EDGE ? !clk : clk;

    always_ff @(posedge mem_clk) begin
        if (we0) bank0[row0] <= wd[8*j0+:8];
        if (we1) bank1[row1] <= wd[8*j1+:8];
        if (we2) bank2[row2] <= wd[8*j2+:8];
        if (we3) bank3[row3] <= wd[8*j3+:8];
        q0       <= bank0[row0];
        q1       <= bank1[row1];
        q2       <= bank2[row2];
        q3       <= bank3[row3];
        offset_q <= offset;
        ctrl_q   <= data_ctrl;
    end

    // Put the bytes back in address order
    logic [7:0] banks[3:0];
    logic [7:0] b0, b1, b2, b3;
    assign banks[0] = q0;
    assign banks[1] = q1;
    assign banks[2] = q2;
    assign banks[3] = q3;
    assign b0 = banks[offset_q];
    assign b1 = banks[offset_q+2'd1];
    assign b2 = banks[offset_q+2'd2];
    assign b3 = banks[offset_q+2'd3];

    always_comb begin
        case (ctrl_q)
            LB:      rd = {{24{b0[7]}}, b0};
            LH:      rd = {{16{b1[7]}}, b1, b0};
            LW:      rd = {b3, b2, b1, b0};
            LBU:     rd = {24'b0, b0};
            LHU:     rd = {16'b0, b1, b0};
            default: rd = {b3, b2, b1, b0};
        endcase
    end

endmodule
