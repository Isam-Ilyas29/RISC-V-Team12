module gesture_board (
    input logic MAX10_CLK1_50
);
    // divide 50 MHz -> 6.25 MHz for single-cycle execute path
    logic [2:0] clock_divider = 0;
    always_ff @(posedge MAX10_CLK1_50)
        clock_divider <= clock_divider + 1'b1;

    logic cpu_clk;
    assign cpu_clk = clock_divider[2];

    logic [33:0] source;
    logic [32:0] probe;
    altsource_probe #(
        .sld_auto_instance_index("YES"),
        .instance_id("GEST"),
        .source_width(34),
        .probe_width(33),
        .source_initial_value("0"),
        .enable_metastability("YES")
    ) link (
        .source_clk(cpu_clk),
        .source_ena(1'b1),
        .source(source),
        .probe(probe)
    );

    // host toggles source[32] per word; probe[32] echoes on reply
    logic reset, reply;
    logic [31:0] value;
    assign reset = !source[33];

    always_ff @(posedge cpu_clk) begin
        if (reset) probe <= 0;
        else if (reply) probe <= {source[32], value};
    end

    superscalar #(
        .GESTURE_IO(1),
        .RAM_BITS(9),
        .RAM_INIT(""),
        .INSTR_INIT_FILE("gesture.hex")
    ) cpu (
        .clk(cpu_clk),
        .rst(reset),
        .trigger(1'b0),
        .host_word(source[31:0]),
        .host_pending(source[32] != probe[32]),
        .host_reply(reply),
        .reply_word(value),
        .a0(),
        .issue_pc(),
        .issue_count()
    );
endmodule
