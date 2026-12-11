// Stage 1 LiDAR pipeline, entirely in hardware:
//
//   LD19 TX pin -> uart_rx -> RX FIFO -> ld19_framer (header hunt, CRC-8, resync,
//   angle interpolation) -> point stream -> scan_nearest (per-revolution minimum)
// The point stream also goes to the SLAM blocks (in slam_top).
module lidar_pipeline #(
    parameter int CLK_HZ     = 125_000_000,
    parameter int LIDAR_BAUD = 230_400,
    parameter int RX_FIFO_DEPTH = 128
) (
    input  logic        clk,
    input  logic        rst,
    input  logic        lidar_rx,       // From the LD19's TX pin

    // Point stream
    output logic        pt_valid,
    output logic [15:0] pt_angle,
    output logic [15:0] pt_dist,
    output logic [ 7:0] pt_intensity,

    // Per-revolution results
    output logic        scan_done,
    output logic        nearest_valid,
    output logic [15:0] nearest_dist,
    output logic [15:0] nearest_angle,
    output logic [15:0] scan_points,

    // Status (sticky flags clear on reset)
    output logic        good_pulse,
    output logic [15:0] good_count,
    output logic [15:0] crc_err_count,
    output logic        crc_err_seen,
    output logic        frame_err_seen,
    output logic        rx_overflow
);

    // --- UART receiver ---
    logic [7:0] rx_byte;
    logic       rx_valid, rx_frame_err;

    uart_rx #(.CLK_HZ(CLK_HZ), .BAUD(LIDAR_BAUD)) rx (
        .clk, .rst,
        .rx       (lidar_rx),
        .data     (rx_byte),
        .valid    (rx_valid),
        .frame_err(rx_frame_err)
    );

    // --- RX FIFO ---
    logic [7:0] fifo_byte;
    logic       fifo_empty, fifo_pop;

    sync_fifo #(.WIDTH(8), .DEPTH(RX_FIFO_DEPTH)) rx_fifo (
        .clk, .rst,
        .push    (rx_valid),
        .wdata   (rx_byte),
        .pop     (fifo_pop),
        .rdata   (fifo_byte),
        .empty   (fifo_empty),
        .full    (),
        .level   (),
        .ovf_clr (1'b0),
        .overflow(rx_overflow)
    );

    // --- Framer ---
    logic framer_ready, crc_err_pulse;
    assign fifo_pop = framer_ready && !fifo_empty;

    ld19_framer framer (
        .clk, .rst,
        .in_data      (fifo_byte),
        .in_valid     (!fifo_empty),
        .in_ready     (framer_ready),
        .pt_valid, .pt_angle, .pt_dist, .pt_intensity,
        .pkt_speed    (),
        .pkt_timestamp(),
        .good_pulse,
        .crc_err_pulse,
        .good_count,
        .crc_err_count
    );

    // --- Per-revolution nearest point ---
    scan_nearest nearest (
        .clk, .rst,
        .pt_valid, .pt_angle, .pt_dist, .pt_intensity,
        .scan_done, .nearest_valid, .nearest_dist, .nearest_angle, .scan_points
    );

    // --- Sticky error flags ---
    always_ff @(posedge clk) begin
        if (rst) begin
            crc_err_seen   <= 1'b0;
            frame_err_seen <= 1'b0;
        end else begin
            if (crc_err_pulse) crc_err_seen   <= 1'b1;
            if (rx_frame_err)  frame_err_seen <= 1'b1;
        end
    end


endmodule
