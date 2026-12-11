module data_mem #(
    parameter ADDRESS_WIDTH = 9,
    parameter INIT_FILE = "data.hex",
    parameter FALLING_EDGE = 0  // 0: combinational read, 1: block RAM read on the falling edge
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
    localparam SW  = 3'b010;

    // The RAM is split into 4 byte-wide lanes: byte address A is in lane A%4,
    // row A/4. Each lane is written at most once per clock, so Vivado can build
    // it from RAM instead of thousands of registers (see original below).
    localparam ROWS = 2 ** ADDRESS_WIDTH / 4;
    typedef logic [7:0] lane_t[ROWS];

`ifndef SYNTHESIS
    // Simulation: load INIT_FILE (plain byte order, as before) and return one lane of it.
    // Done in a function because Vivado ignores the copy loop in an initial block.
    function automatic lane_t load_lane(input int lane_idx);
        logic [7:0] ram[2**ADDRESS_WIDTH];
        lane_t contents;
        for (int n = 0; n < 2 ** ADDRESS_WIDTH; n++) ram[n] = 8'h00;
        if (INIT_FILE != "") $readmemh(INIT_FILE, ram);
        for (int r = 0; r < ROWS; r++) contents[r] = ram[4*r+lane_idx];
        return contents;
    endfunction
`endif

    logic [ADDRESS_WIDTH-1:0] addr;
    assign addr = a[ADDRESS_WIDTH-1:0];

    // Which bytes of the access to write: bit i set = write byte addr+i
    logic [3:0] byte_we;
    always_comb begin
        case (data_ctrl)
            SB: begin
                // sb (store byte)
                byte_we = 4'b0001;
            end
            SH: begin
                // sh (store half word)
                byte_we = 4'b0011;
            end
            SW: begin
                // sw (store word)
                byte_we = 4'b1111;
            end
            default: begin
                // sw (store word)
                byte_we = 4'b1111;
            end
        endcase
    end

    // Bytes addr+0 .. addr+3 of the access, as read from the RAM
    logic [7:0] mem_byte[4];
    logic [7:0] lane_rd [4];

    for (genvar i = 0; i < 4; i++) begin : lane
`ifdef SYNTHESIS
        // Vivado runs out of memory evaluating load_lane for 128 KiB, so synthesis
        // loads one ready-split file per lane (made by fpga/Benchmarking/split_data.tcl)
        logic [7:0] mem[ROWS];
        if (INIT_FILE != "") begin : g_init
            localparam LANE_FILE = {INIT_FILE, ".lane", 8'(48 + i)};  // 48 = "0"
            initial $readmemh(LANE_FILE, mem);
        end
`else
        logic [7:0] mem[ROWS] = load_lane(i);
`endif

        // Byte addr+k of the access lives in this lane; lanes before addr's own
        // lane hold the bytes that spill over into the next row.
        logic [1:0] k;
        logic [ADDRESS_WIDTH-3:0] row;
        assign k   = 2'(i) - addr[1:0];
        assign row = (i < addr[1:0]) ? addr[ADDRESS_WIDTH-1:2] + 1'b1 : addr[ADDRESS_WIDTH-1:2];

        // Sequential write (one write per lane per clock)
        always_ff @(posedge clk) begin
            if (we && byte_we[k]) mem[row] <= wd[8*k+:8];
        end

        if (FALLING_EDGE != 0) begin : g_read
            // Block RAM needs a clocked read. Reading halfway through the cycle
            // means the data is still ready before the next rising edge, as long
            // as the address settles in the first half of the cycle.
            always_ff @(negedge clk) lane_rd[i] <= mem[row];
        end else begin : g_read
            assign lane_rd[i] = mem[row];
        end
        assign mem_byte[i] = lane_rd[addr[1:0]+2'(i)];
    end

    // Pick and extend the bytes (combinational in both read modes)
    always_comb begin
        case (data_ctrl)
            LB: begin
                // lb (load byte, sign extend)
                rd = {{24{mem_byte[0][7]}}, {mem_byte[0]}};
            end
            LH: begin
                // lh (load half word, sign extend)
                rd = {{{16{mem_byte[1][7]}}}, {mem_byte[1]}, {mem_byte[0]}};
            end
            LW: begin
                // lw (load word)
                rd = {{mem_byte[3]}, {mem_byte[2]}, {mem_byte[1]}, {mem_byte[0]}};
            end
            LBU: begin
                // lbu (load byte, zero extend)
                rd = {24'b0, {mem_byte[0]}};
            end
            LHU: begin
                // lhu (load half word, zero extend)
                rd = {16'b0, {mem_byte[1]}, {mem_byte[0]}};
            end
            default: begin
                rd = {{mem_byte[3]}, {mem_byte[2]}, {mem_byte[1]}, {mem_byte[0]}};
            end
        endcase
    end

endmodule

// ============================================================================
// ORIGINAL VERSION (kept for reference, not compiled)
//
// Functionally identical, but a store writes up to 4 bytes of the single `ram`
// array in one clock. FPGA RAMs allow one write per clock, so Vivado built it
// from registers instead [Synth 8-4767].
// ============================================================================
//
// module data_mem #(
//     parameter ADDRESS_WIDTH = 9,
//     parameter INIT_FILE = "data.hex"
// ) (
//     input logic [31:0] a,          // ALU result
//     input logic [31:0] wd,         // Write data
//     input logic        we,         // Write enable
//     input logic [ 2:0] data_ctrl,  // Data control (synonymous to funct3)
//     input logic        clk,
//
//     output logic [31:0] rd  // Read data
// );
//
//     // data_ctrl
//     localparam LB  = 3'b000;
//     localparam LH  = 3'b001;
//     localparam LW  = 3'b010;
//     localparam LBU = 3'b100;
//     localparam LHU = 3'b101;
//     localparam SB  = 3'b000;
//     localparam SH  = 3'b001;
//     localparam SW  = 3'b010;
//
//     logic [7:0] ram[2**ADDRESS_WIDTH-1:0];
//
//     initial begin
//         if (INIT_FILE != "") $readmemh(INIT_FILE, ram);
//     end
//
//     // Sequential write
//     always_ff @(posedge clk) begin
//         if (we) begin
//             case (data_ctrl)
//                 SB: begin
//                     // sb (store byte)
//                     ram[a[ADDRESS_WIDTH-1:0]] <= wd[7:0];
//                 end
//                 SH: begin
//                     // sh (store half word)
//                     ram[a[ADDRESS_WIDTH-1:0]+1] <= wd[15:8];
//                     ram[a[ADDRESS_WIDTH-1:0]]   <= wd[7:0];
//                 end
//                 SW: begin
//                     // sw (store word)
//                     ram[a[ADDRESS_WIDTH-1:0]+3] <= wd[31:24];
//                     ram[a[ADDRESS_WIDTH-1:0]+2] <= wd[23:16];
//                     ram[a[ADDRESS_WIDTH-1:0]+1] <= wd[15:8];
//                     ram[a[ADDRESS_WIDTH-1:0]]   <= wd[7:0];
//                 end
//                 default: begin
//                     // sw (store word)
//                     ram[a[ADDRESS_WIDTH-1:0]+3] <= wd[31:24];
//                     ram[a[ADDRESS_WIDTH-1:0]+2] <= wd[23:16];
//                     ram[a[ADDRESS_WIDTH-1:0]+1] <= wd[15:8];
//                     ram[a[ADDRESS_WIDTH-1:0]]   <= wd[7:0];
//                 end
//             endcase
//         end
//     end
//
//     // Combinational read
//     always_comb begin
//         case (data_ctrl)
//             LB: begin
//                 // lb (load byte, sign extend)
//                 rd = {{24{ram[a[ADDRESS_WIDTH-1:0]][7]}}, {ram[a[ADDRESS_WIDTH-1:0]]}};
//             end
//             LH: begin
//                 // lh (load half word, sign extend)
//                 rd = {
//                     {{16{ram[a[ADDRESS_WIDTH-1:0]+1][7]}}}, {ram[a[ADDRESS_WIDTH-1:0]+1]}, {ram[a[ADDRESS_WIDTH-1:0]]}
//                 };
//             end
//             LW: begin
//                 // lw (load word)
//                 rd = {
//                     {ram[a[ADDRESS_WIDTH-1:0]+3]},
//                     {ram[a[ADDRESS_WIDTH-1:0]+2]},
//                     {ram[a[ADDRESS_WIDTH-1:0]+1]},
//                     {ram[a[ADDRESS_WIDTH-1:0]]}
//                 };
//             end
//             LBU: begin
//                 // lbu (load byte, zero extend)
//                 rd = {24'b0, {ram[a[ADDRESS_WIDTH-1:0]]}};
//             end
//             LHU: begin
//                 // lhu (load half word, zero extend)
//                 rd = {16'b0, {ram[a[ADDRESS_WIDTH-1:0]+1]}, {ram[a[ADDRESS_WIDTH-1:0]]}};
//             end
//             default: begin
//                 rd = {
//                     {ram[a[ADDRESS_WIDTH-1:0]+3]},
//                     {ram[a[ADDRESS_WIDTH-1:0]+2]},
//                     {ram[a[ADDRESS_WIDTH-1:0]+1]},
//                     {ram[a[ADDRESS_WIDTH-1:0]]}
//                 };
//             end
//         endcase
//     end
//
// endmodule
