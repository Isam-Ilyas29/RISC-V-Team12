`timescale 1ns / 1ps


module tb_imu;
    import imu_config_pkg::*;

    localparam int CLK_HZ      = 8_000_000;
    localparam int SAMPLE_CLKS = 6_000;
    localparam int POWER_CLKS  = 2_000;
    localparam int CAL_LOG2    = 4;
    localparam int NACK_FIRST  = 2;

    logic clk = 0, rst = 1;
    always #5 clk = ~clk;

    // Open-drain bus with pull-ups
    logic m_scl_low, m_sda_low;
    logic s_scl_low = 0, s_sda_low = 0;
    wire  scl = !(m_scl_low || s_scl_low);
    wire  sda = !(m_sda_low || s_sda_low);

    logic               sample_valid, ready, whoami_err, nack_err, cal_done, yaw_valid;
    logic signed [15:0] ax, ay, az, gx, gy, gz;
    logic        [ 7:0] whoami_seen;
    logic        [15:0] sample_count, missed_count;
    logic signed [16:0] bias;
    logic        [31:0] yaw;

    imu_sequencer #(.CLK_HZ(CLK_HZ), .SAMPLE_CLKS(SAMPLE_CLKS), .POWER_CLKS(POWER_CLKS)) seq (
        .clk, .rst, .sample_valid, .ax, .ay, .az, .gx, .gy, .gz,
        .ready, .whoami_err, .nack_err, .whoami_seen, .sample_count, .missed_count,
        .scl_low(m_scl_low), .sda_low(m_sda_low), .scl_in(scl), .sda_in(sda)
    );

    gyro_yaw #(.CAL_LOG2(CAL_LOG2)) yaw_unit (
        .clk, .rst, .sample_valid, .gz, .cal_done, .bias, .yaw, .yaw_valid
    );

    // I2C slave model
    typedef enum {S_IDLE, S_ADDR, S_REG, S_WRITE, S_READ} sstate_t;
    sstate_t    sstate = S_IDLE, next_state;
    int         bitcnt = 0;
    logic [7:0] shreg, txbyte, ptr, read_start;
    logic [7:0] regs[256];
    logic       master_ack;
    int         addr_count = 0, sent_bytes = 0, sample_index = 0, stretches = 0;
    logic [7:0] samples[$][DATA_BYTES];

    task automatic load_sample();
        if (sample_index < samples.size())
            for (int i = 0; i < DATA_BYTES; i++) regs[DATA_REG + i] = samples[sample_index][i];
    endtask

    always @(negedge sda) if (scl === 1'b1) begin   // START or repeated START
        sstate = S_ADDR;
        bitcnt = 0;
        s_sda_low = 0;
    end

    always @(posedge sda) if (scl === 1'b1) begin   // STOP
        sstate = S_IDLE;
        s_sda_low = 0;
    end

    always @(posedge scl) begin
        case (sstate)
            S_ADDR, S_REG, S_WRITE: if (bitcnt < 8) begin
                shreg = {shreg[6:0], sda};
                bitcnt++;
            end
            S_READ: begin
                if (bitcnt < 8) bitcnt++;
                else if (bitcnt == 8) begin
                    master_ack = !sda;
                    bitcnt = 9;
                end
            end
            default: ;
        endcase
    end

    always @(negedge scl) begin
        case (sstate)
            S_ADDR, S_REG, S_WRITE: begin
                if (bitcnt == 8) begin             // Byte received: decide ACK
                    bitcnt = 9;
                    if (sstate == S_ADDR) begin
                        addr_count++;
                        if (shreg[7:1] == I2C_ADDR && addr_count > NACK_FIRST) begin
                            s_sda_low  = 1;
                            next_state = shreg[0] ? S_READ : S_REG;
                        end else next_state = S_IDLE;  // No ACK
                    end else if (sstate == S_REG) begin
                        ptr = shreg;
                        s_sda_low  = 1;
                        next_state = S_WRITE;
                    end else begin
                        regs[ptr] = shreg;
                        ptr++;
                        s_sda_low  = 1;
                        next_state = S_WRITE;
                    end
                end else if (bitcnt == 9) begin    // End of the ACK slot
                    s_sda_low = 0;
                    bitcnt = 0;
                    sstate = next_state;
                    if (sstate == S_READ) begin
                        read_start = ptr;
                        txbyte = regs[ptr];
                        s_sda_low = !txbyte[7];
                    end
                end
            end
            S_READ: begin
                if (bitcnt >= 1 && bitcnt < 8) s_sda_low = !txbyte[7 - bitcnt];
                else if (bitcnt == 8) s_sda_low = 0;  // Let the master ACK
                else if (bitcnt == 9) begin
                    sent_bytes++;
                    // Clock stretching: hold SCL low after every third byte. The
                    // next bit is set up first, while SCL is still low.
                    if (sent_bytes % 3 == 0) s_scl_low = 1;
                    if (master_ack) begin
                        ptr++;
                        txbyte = regs[ptr];
                        bitcnt = 0;
                        s_sda_low = !txbyte[7];
                    end else begin               // NACK: burst finished
                        s_sda_low = 0;
                        sstate = S_IDLE;
                        if (read_start == DATA_REG) begin
                            sample_index++;
                            load_sample();
                        end
                    end
                    if (s_scl_low) begin
                        stretches++;
                        #500 s_scl_low = 0;
                    end
                end
            end
            default: ;
        endcase
    end

    // Test
    int f_samples, f_yaw;
    always @(posedge clk) begin
        if (sample_valid) $fdisplay(f_samples, "%0d %0d %0d %0d %0d %0d", ax, ay, az, gx, gy, gz);
        if (yaw_valid) $fdisplay(f_yaw, "%0d", yaw);
    end

    initial begin
        string dir;
        int fd, errors = 0;
        logic [7:0] b[DATA_BYTES];
        if (!$value$plusargs("DIR=%s", dir)) dir = ".";

        foreach (regs[i]) regs[i] = 8'h00;
        regs[WHOAMI_REG] = WHOAMI_VALUE;
        fd = $fopen({dir, "/imu_regs.hex"}, "r");
        if (fd == 0) $fatal(1, "Run imu_model.py gen first");
        while (!$feof(fd)) begin
            int n = 0;
            for (int i = 0; i < DATA_BYTES; i++) n += $fscanf(fd, "%h", b[i]);
            if (n == DATA_BYTES) samples.push_back(b);
        end
        $fclose(fd);
        load_sample();

        f_samples = $fopen({dir, "/sim_imu_samples.txt"}, "w");
        f_yaw     = $fopen({dir, "/sim_yaw.txt"}, "w");

        repeat (10) @(posedge clk);
        rst = 0;
        wait (sample_count == samples.size());
        repeat (100) @(posedge clk);

        $display("identity read 0x%02h (expected 0x%02h), NACK error seen %b, identity error %b",
                 whoami_seen, WHOAMI_VALUE, nack_err, whoami_err);
        $display("%0d samples, %0d missed periods, %0d clock stretches, bias %0d, final yaw %.2f deg",
                 sample_count, missed_count, stretches, bias, $itor(yaw) * 360.0 / 4294967296.0);
        for (int i = 0; i < INIT_COUNT; i++)
            if (regs[INIT_REG[i]] !== INIT_VAL[i]) begin
                $display("ERROR: register 0x%02h is 0x%02h, set-up should write 0x%02h",
                         INIT_REG[i], regs[INIT_REG[i]], INIT_VAL[i]);
                errors++;
            end
        if (!nack_err) begin $display("ERROR: the injected NACKs were not reported"); errors++; end
        if (errors == 0) $display("PASS  set-up registers written, NACK retry worked");

        fd = $fopen({dir, "/sim_bias.txt"}, "w");
        $fdisplay(fd, "%0d", bias);
        $fclose(fd);
        $fclose(f_samples);
        $fclose(f_yaw);
        $finish;
    end

endmodule
