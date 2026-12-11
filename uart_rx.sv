module uart_rx #(
    parameter int CLK_HZ = 125_000_000,
    parameter int BAUD   = 230_400
) (
    input  logic       clk,
    input  logic       rst,
    input  logic       rx,   
    output logic [7:0] data,
    output logic       valid,     
    output logic       frame_err 
);

    localparam int CLKS_PER_BIT = (CLK_HZ + BAUD / 2) / BAUD; 

    typedef enum logic [1:0] {IDLE, START, DATA, STOP} state_t;
    state_t state = IDLE;

    logic       rx_meta = 1'b1, rx_sync = 1'b1;
    logic [$clog2(CLKS_PER_BIT+1)-1:0] count = '0;
    logic [2:0] bit_index = '0;
    logic [7:0] shift = '0;

    always_ff @(posedge clk) begin
        rx_meta <= rx;
        rx_sync <= rx_meta;
        valid     <= 1'b0;
        frame_err <= 1'b0;

        if (rst) begin
            rx_meta   <= 1'b1;
            rx_sync   <= 1'b1;
            state     <= IDLE;
            count     <= '0;
            bit_index <= '0;
            data      <= '0;
        end else begin
            case (state)
                IDLE: begin
                    count     <= '0;
                    bit_index <= '0;
                    if (!rx_sync) state <= START;
                end
                START: begin 
                    if (count == CLKS_PER_BIT / 2 - 1) begin
                        count <= '0;
                        state <= rx_sync ? IDLE : DATA;
                    end else count <= count + 1'b1;
                end
                DATA: begin 
                    if (count == CLKS_PER_BIT - 1) begin
                        count     <= '0;
                        shift     <= {rx_sync, shift[7:1]};
                        bit_index <= bit_index + 1'b1;
                        if (bit_index == 3'd7) state <= STOP;
                    end else count <= count + 1'b1;
                end
                STOP: begin
                    if (count == CLKS_PER_BIT - 1) begin
                        count     <= '0;
                        data      <= shift;
                        valid     <= rx_sync;
                        frame_err <= !rx_sync;
                        state     <= IDLE;
                    end else count <= count + 1'b1;
                end
                default: state <= IDLE;
            endcase
        end
    end

endmodule
