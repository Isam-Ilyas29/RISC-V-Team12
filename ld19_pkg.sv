// Shared definitions for the LD19 LiDAR pipeline.
//
// LD19 packet (47 bytes, little-endian fields, sent continuously at 230400 baud 8N1):
//   [0]      0x54 header
//   [1]      0x2C version/length (12 points per packet)
//   [2:3]    rotation speed, degrees per second
//   [4:5]    start angle, 0.01 degree units
//   [6:41]   12 points x {distance mm (2 bytes), intensity (1 byte)}
//   [42:43]  end angle, 0.01 degree units
//   [44:45]  timestamp, ms (wraps at 30000)
//   [46]     CRC-8 over bytes 0-45 (polynomial 0x4D, initial value 0, no reflection)
package ld19_pkg;

    localparam logic [7:0] HEADER       = 8'h54;
    localparam logic [7:0] VER_LEN      = 8'h2C;
    localparam int         PACKET_BYTES = 47;
    localparam int         POINTS       = 12;
    localparam int         FULL_CIRCLE  = 36000;  // 360.00 degrees in 0.01 degree units

    // One CRC-8 step (polynomial 0x4D), the same as the vendor's lookup table
    function automatic logic [7:0] crc8_update(input logic [7:0] crc, input logic [7:0] data);
        logic [7:0] c;
        c = crc ^ data;
        for (int i = 0; i < 8; i++) c = c[7] ? ((c << 1) ^ 8'h4D) : (c << 1);
        return c;
    endfunction

endpackage
