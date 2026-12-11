// Hazards for the five-stage dual-issue CPU: pairing, load-use stall and forwarding.
// Source registers are x0 when an instruction does not use them (see issue_decode).
`ifndef ISSUE_PACKAGE_COMPILED
`include "issue_types.svh"
`endif

module hazard_unit_dual (
    // Decode
    input  issue_types::instruction_t first_d, second_d,
    input  logic valid0_d, valid1_d,
    // Execute
    input  issue_types::instruction_t lane0_e, lane1_e,
    input  logic valid0_e,
    // Memory and writeback destinations
    input  logic [4:0] rd0_m, rd1_m, rd0_w, rd1_w,
    input  logic write0_m, write1_m, write0_w, write1_w,

    output logic load_use,            // first has to wait for a load in Execute
    output logic issue0, issue1,      // instructions leaving Decode
    output logic [2:0] forward_e [4]  // lane 0 rs1, rs2, lane 1 rs1, rs2
);
    // forward_e
    localparam REG = 3'd0;  // value read in Decode
    localparam M0  = 3'd1;
    localparam M1  = 3'd2;
    localparam W0  = 3'd3;
    localparam W1  = 3'd4;

    logic load_e, second_waits, reads_first_result, same_destination;

    assign load_e = valid0_e && lane0_e.result_src == 3'd1 && lane0_e.rd != 0;
    assign load_use = valid0_d && load_e && (lane0_e.rd == first_d.rs1 || lane0_e.rd == first_d.rs2);
    assign second_waits = load_e && (lane0_e.rd == second_d.rs1 || lane0_e.rd == second_d.rs2);

    assign reads_first_result = first_d.rd != 0 && (first_d.rd == second_d.rs1 || first_d.rd == second_d.rs2);
    assign same_destination   = first_d.rd != 0 && first_d.rd == second_d.rd;

    // Lane 1 only has an ALU. Any instruction can be in lane 0.
    assign issue0 = valid0_d && !load_use;
    assign issue1 = issue0 && valid1_d && second_d.is_alu &&
                    !reads_first_result && !same_destination && !second_waits;

    logic [4:0] rs_e [4];
    assign rs_e[0] = lane0_e.rs1;
    assign rs_e[1] = lane0_e.rs2;
    assign rs_e[2] = lane1_e.rs1;
    assign rs_e[3] = lane1_e.rs2;

    // The newest value wins, so Memory is checked before Writeback
    always_comb begin
        for (int i = 0; i < 4; i++) begin
            if (rs_e[i] == 0)                          forward_e[i] = REG;
            else if (write1_m && rd1_m == rs_e[i])     forward_e[i] = M1;
            else if (write0_m && rd0_m == rs_e[i])     forward_e[i] = M0;
            else if (write1_w && rd1_w == rs_e[i])     forward_e[i] = W1;
            else if (write0_w && rd0_w == rs_e[i])     forward_e[i] = W0;
            else                                       forward_e[i] = REG;
        end
    end
endmodule
