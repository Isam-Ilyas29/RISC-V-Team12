// HDMI output pins: each 10-bit TMDS symbol is sent LSB first, 10 bits per pixel
// clock, by an OSERDESE2 master/slave pair in DDR mode (clk_x5 = 5 x pixel
// clock, both from the same MMCM so they are phase aligned), then OBUFDS.
// The clock pair carries 1111100000, i.e. the pixel clock itself.
// Board only (Xilinx primitives); simulation leaves it out.
module hdmi_serdes (
    input  logic       clk,        // Pixel clock (25 MHz)
    input  logic       clk_x5,     // 125 MHz
    input  logic       rst,        // Synchronous to clk
    input  logic [9:0] tmds_b,
    input  logic [9:0] tmds_g,
    input  logic [9:0] tmds_r,
    output logic       hdmi_tx_clk_p,
    output logic       hdmi_tx_clk_n,
    output logic [2:0] hdmi_tx_d_p,
    output logic [2:0] hdmi_tx_d_n
);

    logic [9:0] words[4];
    assign words[0] = tmds_b;
    assign words[1] = tmds_g;
    assign words[2] = tmds_r;
    assign words[3] = 10'b0000011111;   // Clock: LSB first, so high for the first half

    logic [3:0] ser;

    for (genvar i = 0; i < 4; i++) begin : g_lane
        logic shift1, shift2;

        OSERDESE2 #(
            .DATA_RATE_OQ("DDR"), .DATA_RATE_TQ("SDR"), .DATA_WIDTH(10),
            .SERDES_MODE("MASTER"), .TRISTATE_WIDTH(1),
            .TBYTE_CTL("FALSE"), .TBYTE_SRC("FALSE")
        ) master (
            .OQ(ser[i]), .OFB(), .TQ(), .TFB(), .SHIFTOUT1(), .SHIFTOUT2(), .TBYTEOUT(),
            .CLK(clk_x5), .CLKDIV(clk),
            .D1(words[i][0]), .D2(words[i][1]), .D3(words[i][2]), .D4(words[i][3]),
            .D5(words[i][4]), .D6(words[i][5]), .D7(words[i][6]), .D8(words[i][7]),
            .OCE(1'b1), .RST(rst),
            .SHIFTIN1(shift1), .SHIFTIN2(shift2),
            .T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0), .TBYTEIN(1'b0), .TCE(1'b0)
        );

        OSERDESE2 #(
            .DATA_RATE_OQ("DDR"), .DATA_RATE_TQ("SDR"), .DATA_WIDTH(10),
            .SERDES_MODE("SLAVE"), .TRISTATE_WIDTH(1),
            .TBYTE_CTL("FALSE"), .TBYTE_SRC("FALSE")
        ) slave (
            .OQ(), .OFB(), .TQ(), .TFB(), .SHIFTOUT1(shift1), .SHIFTOUT2(shift2), .TBYTEOUT(),
            .CLK(clk_x5), .CLKDIV(clk),
            .D1(1'b0), .D2(1'b0), .D3(words[i][8]), .D4(words[i][9]),
            .D5(1'b0), .D6(1'b0), .D7(1'b0), .D8(1'b0),
            .OCE(1'b1), .RST(rst),
            .SHIFTIN1(1'b0), .SHIFTIN2(1'b0),
            .T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0), .TBYTEIN(1'b0), .TCE(1'b0)
        );
    end

    OBUFDS obuf_clk (.I(ser[3]), .O(hdmi_tx_clk_p), .OB(hdmi_tx_clk_n));
    for (genvar i = 0; i < 3; i++) begin : g_obuf
        OBUFDS obuf_d (.I(ser[i]), .O(hdmi_tx_d_p[i]), .OB(hdmi_tx_d_n[i]));
    end

endmodule
