// PYNQ-Z1 wrapper for the superscalar CPU (superscalar.sv)
// btn0 = reset, btn1 = trigger, sw0 = fast/slow clock
// LEDs show a nibble of a0, picked by btn3 and sw1
// VIO probes: elapsed_us, cpu_cycles, {timed, timing}, instructions
module pynq_top #(
    parameter INSTR_INIT_FILE = "program.hex",
    parameter DATA_INIT_FILE  = "",
    parameter SLOW_DIV        = 75_000,  // Clock divider in slow mode
    parameter DEBOUNCE_BITS   = 17,      // Debounce time = 2^DEBOUNCE_BITS cycles
    parameter TICKS_PER_US    = 100      // Timer clock cycles per microsecond
) (
    input  logic       sysclk,
    input  logic [3:0] btn,
    input  logic [1:0] sw,
    output logic [3:0] led,
    output logic       led4_r,
    output logic       led4_g,
    output logic       led4_b,
    output logic       led5_g,
    output logic       led5_b
);

    // Clocks
    logic clk_sys, clk_cpu, clk_timer, locked, cpu_ce;

`ifdef VERILATOR
    // Simulation model of the clocks
    logic ce_latched;
    assign clk_sys   = sysclk;
    assign clk_timer = sysclk;
    assign locked    = 1'b1;
    always_latch if (!clk_sys) ce_latched = cpu_ce;
    assign clk_cpu = clk_sys & ce_latched;
`else
    logic clk_fb, clk_10, clk_100;

    // VCO = 125 MHz * 8 = 1000 MHz
    // CLKOUT0 = CPU clock (1000 MHz / CLKOUT0_DIVIDE_F), CLKOUT1 = 100 MHz timer clock
    MMCME2_BASE #(
        .CLKIN1_PERIOD   (8.0),
        .CLKFBOUT_MULT_F (8.0),
        .DIVCLK_DIVIDE   (1),
        .CLKOUT0_DIVIDE_F(23.0),
        .CLKOUT1_DIVIDE  (10)
    ) mmcm (
        .CLKIN1   (sysclk),
        .CLKFBIN  (clk_fb),
        .CLKFBOUT (clk_fb),
        .CLKOUT0  (clk_10),
        .LOCKED   (locked),
        .PWRDWN   (1'b0),
        .RST      (1'b0),
        .CLKFBOUTB(),
        .CLKOUT0B (),
        .CLKOUT1  (clk_100),
        .CLKOUT1B (),
        .CLKOUT2  (),
        .CLKOUT2B (),
        .CLKOUT3  (),
        .CLKOUT3B (),
        .CLKOUT4  (),
        .CLKOUT5  (),
        .CLKOUT6  ()
    );

    BUFG bufg_sys (
        .I(clk_10),
        .O(clk_sys)
    );

    BUFG bufg_timer (
        .I(clk_100),
        .O(clk_timer)
    );

    BUFGCE bufg_cpu (
        .I (clk_10),
        .CE(cpu_ce),
        .O (clk_cpu)
    );
`endif

    // Inputs
    logic btn_rst, btn_trigger, btn_upper, sw_fast, sw_nibble;

    debounce #(.COUNT_BITS(DEBOUNCE_BITS)) db_rst (.clk(clk_sys), .in(btn[0]), .out(btn_rst));
    debounce #(.COUNT_BITS(DEBOUNCE_BITS)) db_trig (.clk(clk_sys), .in(btn[1]), .out(btn_trigger));
    debounce #(.COUNT_BITS(DEBOUNCE_BITS)) db_upper (.clk(clk_sys), .in(btn[3]), .out(btn_upper));
    debounce #(.COUNT_BITS(DEBOUNCE_BITS)) db_fast (.clk(clk_sys), .in(sw[0]), .out(sw_fast));
    debounce #(.COUNT_BITS(DEBOUNCE_BITS)) db_nib (.clk(clk_sys), .in(sw[1]), .out(sw_nibble));

    // CPU clock enable (fast or slow mode)
    localparam DIV_BITS = $clog2(SLOW_DIV);
    logic [DIV_BITS-1:0] div_count = '0;

    always_ff @(posedge clk_sys) begin
        if (sw_fast || div_count == DIV_BITS'(SLOW_DIV - 1)) div_count <= '0;
        else div_count <= div_count + 1'b1;
    end

    assign cpu_ce = sw_fast || div_count == '0;

    // Reset, held until the CPU has seen 4 clock edges
    logic [1:0] reset_edges = '0;
    logic       cpu_rst = 1'b1;

    always_ff @(posedge clk_sys) begin
        if (!locked || btn_rst) reset_edges <= '0;
        else if (cpu_ce && reset_edges != 2'd3) reset_edges <= reset_edges + 1'b1;
        cpu_rst <= !locked || btn_rst || reset_edges != 2'd3;
    end

    // CPU
    logic [31:0] a0;
    logic [1:0]  issue_count;  // Instructions completed this cycle

    superscalar #(
        .INSTR_INIT_FILE(INSTR_INIT_FILE),
        .RAM_INIT       (DATA_INIT_FILE)
    ) cpu (
        .clk         (clk_cpu),
        .rst         (cpu_rst),
        .trigger     (btn_trigger),
        .a0          (a0),
        .issue_pc    (),
        .issue_count (issue_count),
        .host_pending(1'b0),  // Gesture demo ports, unused here
        .host_word   ('0),
        .host_reply  (),
        .reply_word  ()
    );

    // Execution timer
    logic timing = 1'b0, timed = 1'b0, finished;
    logic [31:0] cpu_cycles = '0, instructions = '0;

    assign finished = a0 == 32'h0000_FFFF || a0[31:4] == 28'h000_0555;

    always_ff @(posedge clk_sys) begin
        if (cpu_rst) begin
            timing     <= 1'b0;
            timed      <= 1'b0;
            cpu_cycles <= '0;
            instructions <= '0;
        end else if (!timing && !timed) begin
            timing <= btn_trigger;  // Start when the button is pressed
        end else if (timing) begin
            if (cpu_ce) begin
                cpu_cycles   <= cpu_cycles + 1'b1;
                instructions <= instructions + 32'(issue_count);
            end
            if (finished) begin
                timing <= 1'b0;
                timed  <= 1'b1;
            end
        end
    end

    // Synchronise the timer flags to the timer clock
    (* ASYNC_REG = "TRUE" *) logic [1:0] timing_sync = '0;
    (* ASYNC_REG = "TRUE" *) logic [1:0] timed_sync = '0;
    logic timing_t, timed_t;

    always_ff @(posedge clk_timer) begin
        timing_sync <= {timing_sync[0], timing};
        timed_sync  <= {timed_sync[0], timed};
    end

    assign timing_t = timing_sync[1];
    assign timed_t  = timed_sync[1];

    // Count microseconds
    localparam US_BITS = $clog2(TICKS_PER_US + 1);
    logic [US_BITS-1:0] us_ticks = '0;
    logic [31:0] elapsed_us = '0;

    always_ff @(posedge clk_timer) begin
        if (!timing_t && !timed_t) begin
            us_ticks   <= '0;
            elapsed_us <= '0;
        end else if (timing_t) begin
            if (us_ticks == US_BITS'(TICKS_PER_US - 1)) begin
                us_ticks   <= '0;
                elapsed_us <= elapsed_us + 1'b1;
            end else begin
                us_ticks <= us_ticks + 1'b1;
            end
        end
    end

`ifndef VERILATOR
    // VIO core to read the timer in the Hardware Manager
    vio_timer vio (
        .clk      (clk_timer),
        .probe_in0(elapsed_us),
        .probe_in1(cpu_cycles),
        .probe_in2({timed_t, timing_t}),
        .probe_in3(instructions)
    );
`endif

    // Outputs
    logic [3:0] nibble;
    always_comb begin
        case ({btn_upper, sw_nibble})
            2'b00:   nibble = a0[3:0];
            2'b01:   nibble = a0[7:4];
            2'b10:   nibble = a0[11:8];
            default: nibble = a0[15:12];
        endcase
    end

    // Dim the RGB LEDs
    logic [3:0] dim = '0;
    always_ff @(posedge clk_sys) dim <= dim + 1'b1;

    always_ff @(posedge clk_sys) begin
        led    <= nibble;
        led4_r <= cpu_rst && dim == '0;
        led4_b <= timing && dim == '0;
        led4_g <= timed && dim == '0;
        led5_g <= sw_fast && dim == '0;
        led5_b <= !sw_fast && dim == '0;
    end

endmodule


// Synchronises and debounces a button or switch
module debounce #(
    parameter COUNT_BITS = 17
) (
    input  logic clk,
    input  logic in,
    output logic out
);
    logic [1:0] sync = '0;
    logic [COUNT_BITS-1:0] count = '0;
    logic state = 1'b0;

    always_ff @(posedge clk) begin
        sync <= {sync[0], in};
        if (sync[1] == state) count <= '0;
        else begin
            count <= count + 1'b1;
            if (&count) state <= sync[1];
        end
    end

    assign out = state;
endmodule
