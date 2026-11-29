module cache #(
    parameter BYTE_OFFSET = 2,
    parameter SET_LENGTH = 2,
    parameter TAG_LENGTH = 28,
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32,
    parameter WAYS = 4
) (
    input  logic [ADDR_WIDTH-1:0] a,
    input  logic [DATA_WIDTH-1:0] wd,
    input  logic                  we,
    input  logic [2:0]            data_ctrl,
    input  logic                  clk,
    input  logic [DATA_WIDTH-1:0] rd,
    output logic [DATA_WIDTH-1:0] data_out,
    output logic [ADDR_WIDTH-1:0] D_a,
    output logic [DATA_WIDTH-1:0] D_wd,
    output logic                  D_we,
    output logic [2:0]            D_data_ctrl,
    input  logic                  mem_access
);

    localparam NUM_SETS = 1 << SET_LENGTH;
    logic [WAYS-1:0]       valid [NUM_SETS];
    logic [TAG_LENGTH-1:0] tags  [NUM_SETS][WAYS];
    logic [DATA_WIDTH-1:0] words [NUM_SETS][WAYS];

    // Each bit points towards the next victim: 0 for left, 1 for right.
    // PLRU tree
    typedef struct packed {
        logic root;
        logic left_pair;
        logic right_pair;
    } tree_t;
    tree_t plru [NUM_SETS];

    logic [TAG_LENGTH-1:0]  tag;
    logic [SET_LENGTH-1:0]  index;
    logic [BYTE_OFFSET-1:0] byte_off;
    logic hit;
    logic [1:0] hit_way, replace, current_way;
    logic [DATA_WIDTH-1:0] word;
    logic [7:0]  load_byte;
    logic [15:0] load_half;

    initial begin
        if (WAYS != 4 || DATA_WIDTH != 32 || BYTE_OFFSET != 2 ||
            TAG_LENGTH != ADDR_WIDTH - SET_LENGTH - BYTE_OFFSET)
            $fatal(1, "Expected four ways, 32-bit words and a matching tag width");
        for (int s = 0; s < NUM_SETS; s++) begin
            valid[s] = '0;
            plru[s] = '0;
        end
    end

    assign {tag, index, byte_off} = a;

    always_comb begin
        hit = 0;
        hit_way = 0;
        for (int w = 0; w < WAYS; w++) begin
            if (valid[index][w] && tags[index][w] == tag) begin
                hit = 1;
                hit_way = w[1:0];
            end
        end
    end

    always_comb begin
        if      (!valid[index][0]) replace = 0;
        else if (!valid[index][1]) replace = 1;
        else if (!valid[index][2]) replace = 2;
        else if (!valid[index][3]) replace = 3;
        else if (plru[index].root) replace = {1'b1, plru[index].right_pair};
        else                      replace = {1'b0, plru[index].left_pair};
    end

    assign current_way = hit ? hit_way : replace;

    // A store keeps its original address and width. A fill reads an aligned word.
    assign D_we = mem_access && we;
    assign D_wd = wd;
    assign D_a = D_we ? a : {a[ADDR_WIDTH-1:BYTE_OFFSET], {BYTE_OFFSET{1'b0}}};
    assign D_data_ctrl = D_we ? data_ctrl : 3'b010;

    assign word = hit ? words[index][hit_way] : rd;
    assign load_byte = word[8*byte_off +: 8];
    assign load_half = word[8*byte_off +: 16];

    //determine instruction used
    always_comb begin
        case (data_ctrl)
            3'b000: data_out = {{24{load_byte[7]}}, load_byte}; // LB
            3'b001: data_out = {{16{load_half[15]}}, load_half}; // LH
            3'b100: data_out = {24'b0, load_byte}; // LBU
            3'b101: data_out = {16'b0, load_half}; // LHU
            default: data_out = word; // LW
        endcase
    end
  
    //sequential process
    always_ff @(posedge clk) begin
        if (mem_access && !we && !hit) begin
            words[index][replace] <= rd;
            tags[index][replace] <= tag;
            valid[index][replace] <= 1;
        end

        // A store miss goes straight to memory. A hit also updates the cached lanes.
        if (mem_access && we && hit) begin
            case (data_ctrl)
                3'b000: words[index][hit_way][8*byte_off +: 8]  <= wd[7:0];
                3'b001: words[index][hit_way][8*byte_off +: 16] <= wd[15:0];
                3'b010: words[index][hit_way] <= wd;
                default: ;
            endcase
        end

        // After a hit or fill, point both branches on the path away from that way.
        if (mem_access && (hit || !we)) begin
            plru[index].root <= ~current_way[1];
            if (current_way[1])
                plru[index].right_pair <= ~current_way[0];
            else
                plru[index].left_pair <= ~current_way[0];
        end
    end
endmodule
