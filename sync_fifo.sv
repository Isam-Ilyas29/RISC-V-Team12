// Synchronous first-word-fall-through FIFO
module sync_fifo #(
    parameter int WIDTH = 8,
    parameter int DEPTH = 128
) (
    input  logic                   clk,
    input  logic                   rst,
    input  logic                   push,
    input  logic [WIDTH-1:0]       wdata,
    input  logic                   pop,
    output logic [WIDTH-1:0]       rdata,
    output logic                   empty,
    output logic                   full,
    output logic [$clog2(DEPTH):0] level,
    input  logic                   ovf_clr,
    output logic                   overflow
);

    localparam int AW = $clog2(DEPTH);

    logic [WIDTH-1:0] mem[DEPTH];
    logic [AW:0] wr_ptr = '0, rd_ptr = '0;
    logic do_push, do_pop;

    assign level = wr_ptr - rd_ptr;
    assign empty = (wr_ptr == rd_ptr);
    assign full  = (level == DEPTH);
    assign rdata = mem[rd_ptr[AW-1:0]];

    assign do_push = push && !full;
    assign do_pop  = pop && !empty;

    // Maps to distributed RAM
    always_ff @(posedge clk) begin
        if (do_push) mem[wr_ptr[AW-1:0]] <= wdata;
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            wr_ptr   <= '0;
            rd_ptr   <= '0;
            overflow <= 1'b0;
        end else begin
            if (do_push) wr_ptr <= wr_ptr + 1'b1;
            if (do_pop)  rd_ptr <= rd_ptr + 1'b1;
            if (push && full) overflow <= 1'b1;
            else if (ovf_clr) overflow <= 1'b0;
        end
    end


endmodule
