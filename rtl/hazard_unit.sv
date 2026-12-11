module hazard_unit (
    input logic [4:0] Rs1D,
    Rs2D,
    input logic [4:0] Rs1E,         // Source register from instruction in E stage
    Rs2E,  // Source register from instruction in E stage
    RdE,  // Load's destination register matches source operands of the instruction in the D stage
    input logic [2:0] ResultSrcE,   // Indicates a lw is in the E stage
    input logic       PCSrcE,       // Assertion to indicated that next PC should be taken from the PC target in E stage
    input logic       ICacheStall,  // I-cache is fetching a line from instruction memory
    input logic [4:0] RdM,          // Destination register from instruction M stage
    input logic       RegWriteM,    // Will the destination register actually be written to from the M stage
    input logic [4:0] RdW,          // Destination register from instruction W stage
    input logic       RegWriteW,    // Will the destination register actually be written to from the W stage

    output logic [1:0] ForwardAE,
    ForwardBE,
    output logic       StallF,     // Asserted to force the F stage pipeline register to retain their values
    StallD,  // Asserted to force the D stage pipeline register to retain their values
    FlushD,  // Asserted to clear the contents of the D stage pipeline register
    FlushE  // Asserted to clear contents of the E stage pipeline register (bubble)
);
    // Note: 5 stage pipelining

    // Forwarding (data hazard)
    always_comb begin
        if (Rs1E != 0 && Rs1E == RdM && RegWriteM) ForwardAE = 2'b10;
        else if (Rs1E != 0 && Rs1E == RdW && RegWriteW) ForwardAE = 2'b01;
        else ForwardAE = 2'b00;

        if (Rs2E != 0 && Rs2E == RdM && RegWriteM) ForwardBE = 2'b10;
        else if (Rs2E != 0 && Rs2E == RdW && RegWriteW) ForwardBE = 2'b01;
        else ForwardBE = 2'b00;
    end

    // Stalling (data hazard / control hazard)
    logic lwStall;  // Indicates when the pipeline should be stalled due to lw dependency
    assign lwStall = (ResultSrcE == 3'b001) && (RdE != 0) && ((RdE == Rs1D) || (RdE == Rs2D));

    assign StallF  = lwStall | (ICacheStall & ~PCSrcE);
    assign StallD  = lwStall;

    // Flushing (control hazards)
    // TODO: Branch prediction
    assign FlushD  = PCSrcE;
    assign FlushD  = PCSrcE | (ICacheStall & ~lwStall);
    assign FlushE  = lwStall | PCSrcE;
endmodule
