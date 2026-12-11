
module imu_sequencer
    import imu_config_pkg::*;
#(
    parameter int CLK_HZ       = 125_000_000,
    parameter int SAMPLE_CLKS  = CLK_HZ / SAMPLE_HZ,  
    parameter int POWER_CLKS   = CLK_HZ / 10,        
    parameter int BUS_HZ       = I2C_HZ
) (
    input  logic               clk,
    input  logic               rst,

    output logic               sample_valid, 
    output logic signed [15:0] ax, ay, az, gx, gy, gz,

    output logic               ready,         
    output logic               whoami_err,   
    output logic               nack_err,     
    output logic [ 7:0]        whoami_seen,   
    output logic [15:0]        sample_count,
    output logic [15:0]        missed_count, 

    output logic               scl_low,
    output logic               sda_low,
    input  logic               scl_in,
    input  logic               sda_in
);

    localparam logic [1:0] CMD_START = 2'd0, CMD_STOP = 2'd1, CMD_WRITE = 2'd2, CMD_READ = 2'd3;
    localparam logic [7:0] ADDR_W = {I2C_ADDR, 1'b0};
    localparam logic [7:0] ADDR_R = {I2C_ADDR, 1'b1};

    //I2C master
    logic [1:0] cmd;
    logic [7:0] wdata, rdata;
    logic       read_ack, cmd_valid, cmd_ready, done, got_ack;

    i2c_master #(.CLK_HZ(CLK_HZ), .I2C_HZ(BUS_HZ)) bus (
        .clk, .rst, .cmd, .wdata, .read_ack, .cmd_valid, .cmd_ready, .done, .rdata, .got_ack,
        .scl_low, .sda_low, .scl_in, .sda_in
    );

    // Transaction programs
    typedef enum logic [1:0] {SEQ_WHOAMI, SEQ_INIT, SEQ_BURST} seq_t;
    typedef enum logic [2:0] {OP_START, OP_STOP, OP_WRITE, OP_READ, OP_END} op_t;

    seq_t       seq;
    logic [4:0] step;
    logic [$clog2(INIT_COUNT+1)-1:0] init_index;

    op_t        op;
    logic [7:0] op_data;
    logic       op_ack;

    always_comb begin
        op = OP_END;
        op_data = 8'h00;
        op_ack = 1'b0;
        case (seq)
            SEQ_WHOAMI: case (step)
                0: op = OP_START;
                1: begin op = OP_WRITE; op_data = ADDR_W; end
                2: begin op = OP_WRITE; op_data = WHOAMI_REG; end
                3: op = OP_START;
                4: begin op = OP_WRITE; op_data = ADDR_R; end
                5: op = OP_READ;                              
                6: op = OP_STOP;
                default: op = OP_END;
            endcase
            SEQ_INIT: case (step)
                0: op = OP_START;
                1: begin op = OP_WRITE; op_data = ADDR_W; end
                2: begin op = OP_WRITE; op_data = INIT_REG[init_index]; end
                3: begin op = OP_WRITE; op_data = INIT_VAL[init_index]; end
                4: op = OP_STOP;
                default: op = OP_END;
            endcase
            default: begin 
                if (step == 0 || step == 3)      op = OP_START;
                else if (step == 1)              begin op = OP_WRITE; op_data = ADDR_W; end
                else if (step == 2)              begin op = OP_WRITE; op_data = DATA_REG; end
                else if (step == 4)              begin op = OP_WRITE; op_data = ADDR_R; end
                else if (step < 5 + DATA_BYTES)  begin op = OP_READ; op_ack = (step != 5 + DATA_BYTES - 1); end
                else if (step == 5 + DATA_BYTES) op = OP_STOP;
                else                             op = OP_END;
            end
        endcase
    end

    //Sample timer
    logic [$clog2(SAMPLE_CLKS+1)-1:0] sample_timer = '0;
    logic tick;
    always_ff @(posedge clk) begin
        if (rst || sample_timer == SAMPLE_CLKS - 1) sample_timer <= '0;
        else sample_timer <= sample_timer + 1'b1;
    end
    assign tick = (sample_timer == SAMPLE_CLKS - 1);

    //Control
    typedef enum logic [2:0] {POWER_WAIT, ISSUE, WAIT_DONE, ABORT, ABORT_WAIT, IDLE_WAIT} state_t;
    state_t state = POWER_WAIT;
    logic [$clog2(POWER_CLKS+1)-1:0] delay = '0;
    logic [7:0] burst[DATA_BYTES];
    logic       pending;

    function automatic logic signed [15:0] get16(input int offset);
        return BIG_ENDIAN ? {burst[offset], burst[offset+1]} : {burst[offset+1], burst[offset]};
    endfunction

    always_ff @(posedge clk) begin
        sample_valid <= 1'b0;
        cmd_valid    <= 1'b0;

        if (rst) begin
            state        <= POWER_WAIT;
            delay        <= '0;
            ready        <= 1'b0;
            whoami_err   <= 1'b0;
            nack_err     <= 1'b0;
            whoami_seen  <= 8'h00;
            sample_count <= '0;
            missed_count <= '0;
            pending      <= 1'b0;
        end else begin
            if (tick && ready) begin
                if (state == IDLE_WAIT) pending <= 1'b1;
                else if (pending) missed_count <= missed_count + 1'b1;
                else pending <= 1'b1;
            end

            case (state)
                POWER_WAIT: begin
                    if (delay == POWER_CLKS - 1) begin
                        delay <= '0;
                        seq   <= SEQ_WHOAMI;
                        step  <= '0;
                        ready <= 1'b0;
                        state <= ISSUE;
                    end else delay <= delay + 1'b1;
                end

                ISSUE: begin
                    if (op == OP_END) begin
                        step <= '0;
                        case (seq)
                            SEQ_WHOAMI: begin
                                if (whoami_seen == WHOAMI_VALUE) begin
                                    seq        <= SEQ_INIT;
                                    init_index <= '0;
                                end else begin
                                    whoami_err <= 1'b1;
                                    state      <= POWER_WAIT;
                                end
                            end
                            SEQ_INIT: begin
                                if (init_index == INIT_COUNT - 1) begin
                                    ready <= 1'b1;
                                    seq   <= SEQ_BURST;
                                    state <= IDLE_WAIT;
                                end else init_index <= init_index + 1'b1;
                            end
                            default: begin
                                sample_valid <= 1'b1;
                                sample_count <= sample_count + 1'b1;
                                ax <= get16(AX_OFFSET);
                                ay <= get16(AY_OFFSET);
                                az <= get16(AZ_OFFSET);
                                gx <= get16(GX_OFFSET);
                                gy <= get16(GY_OFFSET);
                                gz <= get16(GZ_OFFSET);
                                state <= IDLE_WAIT;
                            end
                        endcase
                    end else if (cmd_ready && !cmd_valid) begin
                        case (op)
                            OP_START: cmd <= CMD_START;
                            OP_STOP:  cmd <= CMD_STOP;
                            OP_WRITE: cmd <= CMD_WRITE;
                            default:  cmd <= CMD_READ;
                        endcase
                        wdata     <= op_data;
                        read_ack  <= op_ack;
                        cmd_valid <= 1'b1;
                        state     <= WAIT_DONE;
                    end
                end

                WAIT_DONE: if (done) begin
                    if (op == OP_WRITE && !got_ack) begin
                        nack_err <= 1'b1;
                        state    <= ABORT;
                    end else begin
                        if (op == OP_READ) begin
                            if (seq == SEQ_WHOAMI) whoami_seen <= rdata;
                            else burst[step - 5] <= rdata;
                        end
                        step  <= step + 1'b1;
                        state <= ISSUE;
                    end
                end

                ABORT: if (cmd_ready && !cmd_valid) begin
                    cmd       <= CMD_STOP;
                    cmd_valid <= 1'b1;
                    state     <= ABORT_WAIT;
                end

                ABORT_WAIT: if (done) state <= POWER_WAIT;

                IDLE_WAIT: if (pending || (tick && ready)) begin
                    pending <= 1'b0;
                    step    <= '0;
                    state   <= ISSUE;
                end

                default: state <= POWER_WAIT;
            endcase
        end
    end

endmodule
