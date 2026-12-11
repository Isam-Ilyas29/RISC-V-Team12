module cache #(
    parameter BYTE_OFFSET = 2,
    parameter SET_LENGTH = 2,
    parameter TAG_LENGTH = 28,
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32,
    parameter WAYS       = 4
) (
    //some inputs copied directly from data_mem module as cache takes same inputs, only using main memory when necessary
    input logic  [ADDR_WIDTH-1:0] a,           // Address input
    input logic  [DATA_WIDTH-1:0] wd,          // Write data
    input logic                   we,          // Write enable
    input logic  [2:0]            data_ctrl,   // Data control (synonymous to funct3)
    input logic                   clk,
    input logic  [DATA_WIDTH-1:0] rd,          // Read data from data_mem
    input logic                   mem_access,
    input logic                   rd_valid,    // rd is ready, so a miss can fill the cache
    input logic                   flush,       // Empty the cache

    output logic [DATA_WIDTH-1:0] data_out,    // Read data full output
    output logic [ADDR_WIDTH-1:0] D_a,         // Address to data_mem
    output logic [DATA_WIDTH-1:0] D_wd,        // Write data sent to data_mem
    output logic                  D_we,        // Write enable sent to data_mem
    output logic [2:0]            D_data_ctrl, // Data control sent to data_mem
    output logic                  D_access     // memory access for next level up
);


    localparam NUM_SETS = 1 << SET_LENGTH;

    typedef struct packed {
        logic root;
        logic left_pair;
        logic right_pair;
    } tree_t;
    tree_t plru [NUM_SETS];

    //internal arrays
    logic [WAYS-1:0]                    valid [2**SET_LENGTH-1:0];
    logic [TAG_LENGTH + DATA_WIDTH-1:0] cache [2**SET_LENGTH-1:0][WAYS-1:0];
    logic [$clog2(WAYS):0]              age  [2**SET_LENGTH-1:0][WAYS-1:0];

    //represents different segments of addresses in a more readable manner
    logic hit;
    logic [TAG_LENGTH-1:0]  tag;
    logic [SET_LENGTH-1:0]  index;
    logic [BYTE_OFFSET-1:0] b_offset;
    logic [DATA_WIDTH-1:0]  word;

    logic [$clog2(WAYS)-1:0] hit_match;   // which way matched
    logic [$clog2(WAYS)-1:0] replace;     // which way to be replaced
    logic [$clog2(WAYS)-1:0] current_way; // the way used this cycle

    assign tag      = a[ADDR_WIDTH-1 : BYTE_OFFSET + SET_LENGTH];
    assign index    = a[BYTE_OFFSET + SET_LENGTH-1 : BYTE_OFFSET];
    assign b_offset = a[BYTE_OFFSET-1 : 0]; 
    assign D_access = mem_access && (we || !hit);

    //assign hit = valid[index] && (tag == cache[index][TAG_LENGTH + DATA_WIDTH-1 : DATA_WIDTH]);

    always_comb begin
        hit     = 1'b0;
        hit_match = '0;
        for (int i = 0; i < WAYS; i++) begin
            if (valid[index][i] && (tag == cache[index][i][TAG_LENGTH + DATA_WIDTH-1 : DATA_WIDTH])) begin
                hit     = 1'b1;
                hit_match = i[$clog2(WAYS)-1:0];
            end
        end

        //first invalid way without plru
        if      (!valid[index][0]) replace = 2'd0;
        else if (!valid[index][1]) replace = 2'd1;
        else if (!valid[index][2]) replace = 2'd2;
        else if (!valid[index][3]) replace = 2'd3;
        else if (plru[index].root) replace = {1'b1, plru[index].right_pair};
        else                       replace = {1'b0, plru[index].left_pair};

    end

    assign current_way = hit ? hit_match : replace; 

    initial begin
        if (WAYS != 4 || DATA_WIDTH != 32 || BYTE_OFFSET != 2 ||
            TAG_LENGTH != ADDR_WIDTH - SET_LENGTH - BYTE_OFFSET)
            $fatal(1, "Expected four ways, 32-bit words and a matching tag width");
        //initialise every value in the cache to be 0 initially
        for (int i = 0; i < (2**SET_LENGTH); i++) begin
            valid[i] = '0;
            plru[i] = '0;
            for (int j = 0; j < WAYS; j++) begin
                cache[i][j] = '0;
                age[i][j]   = ($clog2(WAYS)+1)'(j);
            end
        end
    end

    always_comb begin
        D_we = mem_access && we;
        D_wd = wd;
        if (we) begin
            D_a         = a;                // stores: exact address and funct3 (write-through)
            D_data_ctrl = data_ctrl;
        end else begin
            D_a         = {a[ADDR_WIDTH-1:BYTE_OFFSET], {BYTE_OFFSET{1'b0}}};  // loads: whole aligned word
            D_data_ctrl = 3'b010;           // so a miss can fill the cache
        end

        if (hit) word = cache[index][hit_match][DATA_WIDTH-1:0];
        else     word = rd;         

        case (data_ctrl)
            3'b000: begin
                // lb (load byte, sign extend)
                data_out = {{24{word[8*b_offset+7]}}, word[8*b_offset +: 8]};
            end
            3'b001: begin
                // lh (load half word, sign extend)
                data_out = {{16{word[8*b_offset+15]}}, word[8*b_offset+8 +: 8], word[8*b_offset +: 8]};
            end
            3'b100: begin
                // lbu (load byte, zero extend)
                data_out = {24'b0, word[8*b_offset +: 8]};
            end
            3'b101: begin
                // lhu (load half word, zero extend)
                data_out = {16'b0, word[8*b_offset+8 +: 8], word[8*b_offset +: 8]};
            end
            default: begin
                // lw (load word)
                data_out = word;
                //note: got rid of the 3'b010 instruction as it is redundant with the default case
            end
        endcase
    end

    always_ff @(posedge clk) begin //sequential write
        if (mem_access && we && hit) begin
            if(hit) begin
                case (data_ctrl)
                    3'b000: begin
                        // sb (store byte)
                        cache[index][hit_match][8*b_offset +: 8] <= wd[7:0];
                    end
                    3'b001: begin
                        // sh (store half word)
                        cache[index][hit_match][8*b_offset +: 16] <= wd[15:0];
                    end
                    default: begin
                        // sw (store word)
                        cache[index][hit_match][DATA_WIDTH-1:0] <= wd;
                        //note: got rid of the 3'b010 instruction as it is redundant with the default case
                    end
                endcase
            end
        end
        else if(mem_access && !we && !hit && rd_valid) begin
            cache[index][replace] <= {tag, rd};
            valid[index][replace] <= 1'b1;
        end

        //LRU
        if (mem_access && (hit || (!we && rd_valid))) begin
            plru[index].root <= ~current_way[1];
            if (current_way[1])
                plru[index].right_pair <= ~current_way[0];
            else
                plru[index].left_pair <= ~current_way[0];
        end

        if (flush) begin
            for (int i = 0; i < NUM_SETS; i++) valid[i] <= '0;
        end
    end
    




endmodule
