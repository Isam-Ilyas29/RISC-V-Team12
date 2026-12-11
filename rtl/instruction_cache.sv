module instruction_cache #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 32,

    parameter SET_LENGTH          = 2,  // 2^2 = 4 sets
    parameter BLOCK_OFFSET_LENGTH = 2,  // 2^2 = 4 words per block
    parameter BYTE_OFFSET_LENGTH  = 2,  // 2^2 = 4 bytes per word

    parameter WAYS = 4
) (
    input  logic                    clk,
    input  logic                    rst,
    input  logic [DATA_WIDTH-1 : 0] addr,
    output logic [DATA_WIDTH-1 : 0] out,   // Instruction
    output logic                    stall, // Pipeline stall when you need to do a catch fetch from instruction memory
    output logic [DATA_WIDTH-1 : 0] out_next,   // Instruction after out, for dual issue
    output logic                    next_valid, // out_next is in the same line, so it can be used

    // Redirect inputs for instruction memory if we require
    input  logic [2**BLOCK_OFFSET_LENGTH-1 : 0][DATA_WIDTH-1 : 0] rd,  // Whole line from instruction memory
    output logic [                        31:0]                   a    // Same width as PC
);

    // No write policy needed since I-Cache is read only

    // Constants
    localparam SETS_NUM = 2 ** SET_LENGTH;
    localparam BLOCK_SIZE = 2 ** BLOCK_OFFSET_LENGTH;
    localparam WORD_SIZE = 2 ** BYTE_OFFSET_LENGTH;
    localparam WAY_BITS = (WAYS > 1) ? $clog2(WAYS) : 1;  // log base 2
    localparam TAG_LENGTH = ADDR_WIDTH - SET_LENGTH - BLOCK_OFFSET_LENGTH - BYTE_OFFSET_LENGTH;

    //
    typedef struct packed {
        logic valid;
        logic [TAG_LENGTH-1 : 0] tag;
        logic [BLOCK_SIZE-1 : 0][DATA_WIDTH-1 : 0] data;
    } cache_line;

    cache_line cache[SETS_NUM][WAYS];  // A set of ways

    // wire is logic + assign on same line
    wire [TAG_LENGTH-1 : 0] tag = addr[ADDR_WIDTH-1 : BYTE_OFFSET_LENGTH+BLOCK_OFFSET_LENGTH+SET_LENGTH];
    wire [SET_LENGTH-1 : 0] set = addr[ADDR_WIDTH-1-TAG_LENGTH : BYTE_OFFSET_LENGTH+BLOCK_OFFSET_LENGTH];
    wire [BLOCK_OFFSET_LENGTH-1 : 0] block_offset = addr[ADDR_WIDTH-1-TAG_LENGTH-SET_LENGTH : BYTE_OFFSET_LENGTH];
    wire [BYTE_OFFSET_LENGTH-1 : 0] byte_offset = addr[ADDR_WIDTH-1-TAG_LENGTH-SET_LENGTH-BLOCK_OFFSET_LENGTH : 0];

    // Hit
    logic hit;
    logic [WAY_BITS-1 : 0] hit_way;

    always_comb begin
        hit = 1'b0;
        hit_way = '0;
        for (int i = 0; i < WAYS; ++i) begin
            if (cache[set][i].valid && cache[set][i].tag == tag) begin
                hit = 1'b1;
                hit_way = WAY_BITS'(i);  // cast
            end
        end
    end

    assign out = cache[set][hit_way].data[block_offset];
    assign out_next = cache[set][hit_way].data[block_offset + 1'b1];
    assign next_valid = hit && !(&block_offset);

    // 4-way Tree-Based P-LRU (represent using array)
    logic [WAYS-1 : 0] plru[SETS_NUM];  // Each set needs it own tree

    // Find victim algorithm 
    function automatic logic [WAY_BITS-1:0] plru_get_victim(input logic [WAYS-1:0] tree);
        int node = 1;  // Root

        while (node < WAYS) begin
            node = 2 * node + tree[node];  // bit 0 -> left (2n), bit 1 -> right (2n+1)
        end

        return node - WAYS;  // turn the leaf number into a way number
    endfunction

    // Update algorithm
    function automatic logic [WAYS-1:0] plru_update(input logic [WAYS-1:0] tree, input logic [WAY_BITS-1:0] way);
        int node = WAYS + way;

        while (node > 1) begin
            tree[node/2] = ~node[0];  // Inverse of its parent
            node = node / 2;
        end

        return tree;
    endfunction

    // Find victim
    logic [WAY_BITS-1 : 0] victim;
    always_comb begin
        victim = plru_get_victim(plru[set]);
        // Check for empty slots
        for (int i = WAYS - 1; i >= 0; --i) begin
            if (!cache[set][i].valid) victim = WAY_BITS'(i);
        end
    end

    // Cache fetch
    logic memory_ready;

    always_ff @(posedge clk) begin
        if (rst) begin  // Resets
            memory_ready <= 1'b0;
            for (int i = 0; i < SETS_NUM; ++i) begin
                plru[i] <= '0;
                for (int j = 0; j < WAYS; ++j) cache[i][j].valid <= 1'b0;  // Reset valid bits
            end
        end else begin
            memory_ready <= !hit && !memory_ready;

            if (memory_ready && !hit) begin  // Update victim
                cache[set][victim] <= {1'b1, tag, rd};
                plru[set] <= plru_update(plru[set], victim);
            end else if (hit) begin  // Update PLRU
                plru[set] <= plru_update(plru[set], hit_way);
            end
        end
    end

    //
    assign stall = !hit;
    assign a     = {tag, set, {(BLOCK_OFFSET_LENGTH + BYTE_OFFSET_LENGTH) {1'b0}}};  // Start of the line

endmodule
