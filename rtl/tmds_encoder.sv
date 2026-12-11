// TMDS encoder (DVI 1.0, section 3.2.2): 8 bits of pixel data -> 10-bit symbol
// with few transitions and a running DC balance; during blanking, one of the four
// control symbols for {c1, c0}. One symbol per clock, registered output.
module tmds_encoder (
    input  logic       clk,
    input  logic       rst,
    input  logic       de,        // 1: video data, 0: control period
    input  logic [7:0] d,
    input  logic       c0,
    input  logic       c1,
    output logic [9:0] q
);

    // Stage 1: transition-minimised 9-bit word
    logic [3:0] n1_d;
    logic       use_xnor;
    logic [8:0] qm;

    always_comb begin
        n1_d = 4'($countones(d));
        use_xnor = (n1_d > 4) || (n1_d == 4 && !d[0]);
        qm[0] = d[0];
        for (int i = 1; i < 8; i++)
            qm[i] = use_xnor ? ~(qm[i-1] ^ d[i]) : (qm[i-1] ^ d[i]);
        qm[8] = !use_xnor;
    end

    // Stage 2: DC balance. cnt is the running disparity (ones minus zeros sent), /2.
    logic signed [4:0] n1_qm, n0_qm, diff;   // diff = ones - zeros in qm[7:0]
    logic signed [5:0] cnt;

    always_comb begin
        n1_qm = 5'($countones(qm[7:0]));
        n0_qm = 5'sd8 - n1_qm;
        diff  = n1_qm - n0_qm;
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            q   <= 10'b1101010100;
            cnt <= '0;
        end else if (!de) begin
            cnt <= '0;
            case ({c1, c0})
                2'b00: q <= 10'b1101010100;
                2'b01: q <= 10'b0010101011;
                2'b10: q <= 10'b0101010100;
                default: q <= 10'b1010101011;
            endcase
        end else if (cnt == 0 || diff == 0) begin
            q   <= {~qm[8], qm[8], qm[8] ? qm[7:0] : ~qm[7:0]};
            cnt <= qm[8] ? cnt + 6'(diff) : cnt - 6'(diff);
        end else if ((cnt > 0 && diff > 0) || (cnt < 0 && diff < 0)) begin
            q   <= {1'b1, qm[8], ~qm[7:0]};
            cnt <= cnt + 6'(qm[8] ? 5'sd2 : 5'sd0) - 6'(diff);
        end else begin
            q   <= {1'b0, qm[8], qm[7:0]};
            cnt <= cnt - 6'(qm[8] ? 5'sd0 : 5'sd2) + 6'(diff);
        end
    end

endmodule
