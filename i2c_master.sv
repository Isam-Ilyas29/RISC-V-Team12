module i2c_master #(
    parameter int CLK_HZ = 125_000_000,
    parameter int I2C_HZ = 400_000
) (
    input  logic       clk,
    input  logic       rst,

    input  logic [1:0] cmd,        // CMD_START, CMD_STOP, CMD_WRITE, CMD_READ
    input  logic [7:0] wdata,      // Byte for CMD_WRITE
    input  logic       read_ack,   // CMD_READ: 1 = ACK (more to come), 0 = NACK (last byte)
    input  logic       cmd_valid,
    output logic       cmd_ready,  // Idle, a command can be given
    output logic       done,       // 1-cycle pulse when a command finishes
    output logic [7:0] rdata,      // Byte from CMD_READ
    output logic       got_ack,    // CMD_WRITE: the slave acknowledged

    output logic       scl_low,    // 1 = pull SCL low
    output logic       sda_low,    // 1 = pull SDA low
    input  logic       scl_in,
    input  logic       sda_in
);

    localparam logic [1:0] CMD_START = 2'd0, CMD_STOP = 2'd1, CMD_WRITE = 2'd2, CMD_READ = 2'd3;
    // 16 clocks, 391 kHz;
    localparam int QUARTER = (CLK_HZ + 4 * I2C_HZ - 1) / (4 * I2C_HZ);

    logic       busy = 1'b0;
    logic [1:0] kind;
    logic [3:0] slot;      // Bit slot 0..8 of a byte (8 = ACK)
    logic [1:0] quarter;
    logic [$clog2(QUARTER+1)-1:0] timer;
    logic [7:0] shift;
    logic       ack_out;

    logic scl_meta = 1'b1, scl_sync = 1'b1, sda_meta = 1'b1, sda_sync = 1'b1;
    always_ff @(posedge clk) begin
        scl_meta <= scl_in;
        scl_sync <= scl_meta;
        sda_meta <= sda_in;
        sda_sync <= sda_meta;
    end

    assign cmd_ready = !busy;

    always_ff @(posedge clk) begin
        done <= 1'b0;
        if (rst) begin
            busy    <= 1'b0;
            scl_low <= 1'b0;
            sda_low <= 1'b0;
        end else if (!busy) begin
            if (cmd_valid) begin
                busy    <= 1'b1;
                kind    <= cmd;
                shift   <= wdata;
                ack_out <= read_ack;
                slot    <= '0;
                quarter <= '0;
                timer   <= '0;
            end
        end else if (quarter == 2'd1 && !scl_sync) begin
            timer <= '0;
        end else if (timer != QUARTER - 1) begin
            timer <= timer + 1'b1;
        end else begin
            timer   <= '0;
            quarter <= quarter + 1'b1;

            case (kind)
                CMD_START: case (quarter)
                    2'd0: scl_low <= 1'b0;                  // q1: release SCL
                    2'd1: sda_low <= 1'b1;                  // q2: SDA falls while SCL high = START
                    2'd2: scl_low <= 1'b1;                  // q3: SCL low
                    2'd3: begin busy <= 1'b0; done <= 1'b1; end
                endcase
                CMD_STOP: case (quarter)
                    2'd0: scl_low <= 1'b0;                  // q1: release SCL (SDA held low)
                    2'd1: sda_low <= 1'b0;                  // q2: SDA rises while SCL high = STOP
                    2'd2: ;
                    2'd3: begin busy <= 1'b0; done <= 1'b1; end
                endcase
                default: case (quarter)                     // CMD_WRITE / CMD_READ
                    2'd0: scl_low <= 1'b0;                  // q1: release SCL
                    2'd1: begin                             // q2: SCL high, sample SDA
                        if (slot == 4'd8) begin
                            if (kind == CMD_WRITE) got_ack <= !sda_sync;
                        end else if (kind == CMD_READ) begin
                            shift <= {shift[6:0], sda_sync};
                        end
                    end
                    2'd2: scl_low <= 1'b1;                  // q3: SCL low
                    2'd3: begin                             // q0 of the next slot: set up SDA
                        if (slot == 4'd8) begin
                            busy <= 1'b0;
                            done <= 1'b1;
                            if (kind == CMD_READ) rdata <= shift;
                        end
                        slot <= slot + 1'b1;
                    end
                endcase
            endcase
        end

        // SDA set-up at quarter 0 of each slot
        if (!rst && busy && timer == '0 && quarter == 2'd0) begin
            case (kind)
                CMD_START: sda_low <= 1'b0;                 // Release (high) before SCL rises
                CMD_STOP:  sda_low <= 1'b1;                 // Low before SCL rises
                CMD_WRITE: sda_low <= (slot == 4'd8) ? 1'b0 : !shift[7 - slot[2:0]];
                CMD_READ:  sda_low <= (slot == 4'd8) ? ack_out : 1'b0;
            endcase
        end
    end

endmodule
