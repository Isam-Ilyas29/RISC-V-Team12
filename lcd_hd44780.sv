module lcd_hd44780 #(
    parameter CLK_HZ = 125_000_000
) (
    input  logic         clk,
    input  logic         rst,   // Synchronous to clk; hold to keep the LCD idle
    input  logic [127:0] line1,  // 16 ASCII characters, first character in [127:120]
    input  logic [127:0] line2,
    output logic         lcd_rs,
    output logic         lcd_e,
    output logic [  3:0] lcd_d   // lcd_d[0] = D4 ... lcd_d[3] = D7
);

    localparam int US = CLK_HZ / 1_000_000;  // Clock cycles per microsecond

    localparam int POWER_ON_WAIT = 100_000 * US;  // 100 ms for the LCD supply to settle
    localparam int LONG_WAIT     = 5_000 * US;  // After init steps and "clear display"
    localparam int SHORT_WAIT    = 100 * US;  // After any other command or character

    // Each step writes one byte (or one nibble during init):
    //   0-3   init nibbles 3, 3, 3, 2 (switches the LCD into 4-bit mode)
    //   4-7   function set (2 lines), display on, entry mode, clear
    //   8     move to line 1      9-24  line 1 characters
    //   25    move to line 2      26-41 line 2 characters, then back to step 8
    localparam int LAST_STEP    = 41;
    localparam int REFRESH_STEP = 8;

    logic [ 5:0] step = 0;
    logic [ 5:0] next_step;
    assign next_step = (step == LAST_STEP) ? REFRESH_STEP : step + 1;

    // Two counters: `remaining` counts down to the end of the current step (or
    // of the power-on wait); `t` counts up from the start of the step and only
    // needs to reach 6 us, so it stops at its maximum.
    logic [23:0] remaining = POWER_ON_WAIT - 1;
    logic [$clog2(8*US)-1:0] t = 0;
    logic        powered_up = 0;

    // What the current step sends
    logic        nibble_only, rs;
    logic [ 7:0] data;

    always_comb begin
        nibble_only = 1'b0;
        rs          = 1'b0;
        data        = 8'h00;
        case (step)
            0, 1, 2: begin nibble_only = 1'b1; data = 8'h30; end
            3:       begin nibble_only = 1'b1; data = 8'h20; end
            4:       data = 8'h28;  // 4-bit, 2 lines, 5x8 font
            5:       data = 8'h0C;  // Display on, no cursor
            6:       data = 8'h06;  // Move right after each character
            7:       data = 8'h01;  // Clear display
            8:       data = 8'h80;  // Line 1, column 0
            25:      data = 8'hC0;  // Line 2, column 0
            default: begin
                rs = 1'b1;
                if (step < 25) data = line1[8*(24-step)+:8];
                else           data = line2[8*(41-step)+:8];
            end
        endcase
    end

    // Timeline of one step, in microseconds from its start:
    //   0-1 high nibble set up, 1-2 E high, 2-3 hold,
    //   3-4 low nibble set up,  4-5 E high, 5-6 hold, then wait.
    // Steps 0-7 (init) wait LONG_WAIT in total, the rest SHORT_WAIT.
    always_ff @(posedge clk) begin
        if (rst) begin
            lcd_e      <= 1'b0;
            lcd_rs     <= 1'b0;
            lcd_d      <= 4'h0;
            powered_up <= 1'b0;
            remaining  <= POWER_ON_WAIT - 1;
            step       <= 0;
            t          <= 0;
        end else if (!powered_up) begin
            lcd_e  <= 1'b0;
            lcd_rs <= 1'b0;
            lcd_d  <= 4'h0;
            if (remaining == 0) begin
                powered_up <= 1'b1;
                remaining  <= LONG_WAIT - 1;  // Step 0 is an init step
                t          <= 0;
            end else begin
                remaining <= remaining - 1;
            end
        end else begin
            lcd_rs <= rs;
            lcd_d  <= (t < 3 * US) ? data[7:4] : data[3:0];
            lcd_e  <= (t >= 1 * US && t < 2 * US) || (!nibble_only && t >= 4 * US && t < 5 * US);

            if (remaining == 0) begin
                step      <= next_step;
                remaining <= (next_step < 8) ? LONG_WAIT - 1 : SHORT_WAIT - 1;
                t         <= 0;
            end else begin
                remaining <= remaining - 1;
                if (t != '1) t <= t + 1;
            end
        end
    end

endmodule
