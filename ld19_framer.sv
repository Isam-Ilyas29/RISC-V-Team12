module ld19_framer
    import ld19_pkg::*;
(
    input  logic        clk,
    input  logic        rst,

    // Byte input from FIFO
    input  logic [ 7:0] in_data,
    input  logic        in_valid,
    output logic        in_ready,

    // Point stream
    output logic        pt_valid,
    output logic [15:0] pt_angle,      // 0.01 degree units, 0..35999
    output logic [15:0] pt_dist,       // mm
    output logic [ 7:0] pt_intensity,

    // Per-packet information
    output logic [15:0] pkt_speed,     // degrees per second
    output logic [15:0] pkt_timestamp, // ms

    // Status
    output logic        good_pulse,    // CRC is passed
    output logic        crc_err_pulse,
    output logic [15:0] good_count,
    output logic [15:0] crc_err_count
);

    typedef enum logic [2:0] {HUNT_HEADER, HUNT_VERLEN, COLLECT, PREPARE, EMIT} state_t;
    state_t state = HUNT_HEADER;

    logic [7:0] buffer[PACKET_BYTES];
    logic [5:0] wr_index = '0;            // Next buffer slot to fill
    logic [5:0] replay_index = 6'(PACKET_BYTES); 
    logic [7:0] crc = '0;

    logic replaying;
    assign replaying = (replay_index != 6'(PACKET_BYTES));

    // Current input byte: from the replay buffer first, then from the FIFO
    logic       consuming, have_byte;
    logic [7:0] byte_in;
    assign consuming = (state == HUNT_HEADER) || (state == HUNT_VERLEN) || (state == COLLECT);
    assign byte_in   = replaying ? buffer[replay_index] : in_data;
    assign have_byte = consuming && (replaying || in_valid);
    assign in_ready  = consuming && !replaying;

    // Packet fields, little-endian
    logic [15:0] start_angle, end_angle, diff;
    assign start_angle = {buffer[5], buffer[4]};
    assign end_angle   = {buffer[43], buffer[42]};
    assign diff = (end_angle >= start_angle) ? end_angle - start_angle
                                             : end_angle + 16'(FULL_CIRCLE) - start_angle;

    logic [31:0] step_scaled;
    logic [31:0] offset_scaled; 
    logic [3:0]  point_index;
    logic [16:0] angle_sum;
    assign angle_sum = {1'b0, start_angle} + {1'b0, offset_scaled[31:16]};

    logic [5:0] dist_lo;
    assign dist_lo = 6'd6 + 6'(point_index) * 6'd3;

    always_ff @(posedge clk) begin
        pt_valid      <= 1'b0;
        good_pulse    <= 1'b0;
        crc_err_pulse <= 1'b0;

        if (rst) begin
            state         <= HUNT_HEADER;
            wr_index      <= '0;
            replay_index  <= 6'(PACKET_BYTES);
            good_count    <= '0;
            crc_err_count <= '0;
        end else begin
            if (have_byte && replaying) replay_index <= replay_index + 1'b1;

            case (state)
                HUNT_HEADER: if (have_byte && byte_in == HEADER) begin
                    buffer[0] <= byte_in;
                    state     <= HUNT_VERLEN;
                end

                HUNT_VERLEN: if (have_byte) begin
                    if (byte_in == VER_LEN) begin
                        buffer[1] <= byte_in;
                        crc       <= crc8_update(crc8_update(8'h00, HEADER), VER_LEN);
                        wr_index  <= 6'd2;
                        state     <= COLLECT;
                    end else if (byte_in != HEADER) begin
                        state <= HUNT_HEADER; 
                    end
                end

                COLLECT: if (have_byte) begin
                    buffer[wr_index] <= byte_in;
                    if (wr_index == 6'(PACKET_BYTES - 1)) begin
                        if (byte_in == crc) begin
                            state <= PREPARE;
                        end else begin
                            crc_err_pulse <= 1'b1;
                            crc_err_count <= crc_err_count + 1'b1;
                            replay_index  <= 6'd1; 
                            state         <= HUNT_HEADER;
                        end
                    end else begin
                        crc      <= crc8_update(crc, byte_in);
                        wr_index <= wr_index + 1'b1;
                    end
                end

                PREPARE: begin 
                    step_scaled   <= 32'(diff) * 32'd5958;
                    offset_scaled <= '0;
                    point_index   <= '0;
                    pkt_speed     <= {buffer[3], buffer[2]};
                    pkt_timestamp <= {buffer[45], buffer[44]};
                    good_pulse    <= 1'b1;
                    good_count    <= good_count + 1'b1;
                    state         <= EMIT;
                end

                EMIT: begin
                    pt_valid      <= 1'b1;
                    pt_angle      <= (angle_sum >= 17'(FULL_CIRCLE)) ? 16'(angle_sum - 17'(FULL_CIRCLE))
                                                                     : angle_sum[15:0];
                    pt_dist       <= {buffer[dist_lo+1], buffer[dist_lo]};
                    pt_intensity  <= buffer[dist_lo+2];
                    offset_scaled <= offset_scaled + step_scaled;
                    point_index   <= point_index + 1'b1;
                    if (point_index == 4'(POINTS - 1)) state <= HUNT_HEADER;
                end

                default: state <= HUNT_HEADER;
            endcase
        end
    end


endmodule
