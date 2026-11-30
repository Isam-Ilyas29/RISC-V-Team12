module hazard_unit (
    input logic [4:0] Rs1D, Rs2D,
    input logic [4:0] Rs1E, Rs2E, RdE,
    input logic [2:0] ResultSrcE,
    input logic       PCSrcE,
    input logic [4:0] RdM,
    input logic       RegWriteM,
    input logic [4:0] RdW,
    input logic       RegWriteW,

    output logic [1:0] ForwardAE, ForwardBE,
    output logic       StallF, StallD, FlushD, FlushE
);
    //5 stage pipelining

    //Forwarding
    always_comb begin
        if      (Rs1E != 0 && Rs1E == RdM && RegWriteM) ForwardAE = 2'b10;
        else if (Rs1E != 0 && Rs1E == RdW && RegWriteW) ForwardAE = 2'b01;
        else                                            ForwardAE = 2'b00;

        if      (Rs2E != 0 && Rs2E == RdM && RegWriteM) ForwardBE = 2'b10;
        else if (Rs2E != 0 && Rs2E == RdW && RegWriteW) ForwardBE = 2'b01;
        else                                            ForwardBE = 2'b00;
    end

    //load-use stall
    logic lwStall;
    assign lwStall = (ResultSrcE == 3'b001) && (RdE != 0) &&
                     ((RdE == Rs1D) || (RdE == Rs2D));

    assign StallF = lwStall;
    assign StallD = lwStall;

    // Step 6: control hazards
    assign FlushD = PCSrcE;
    assign FlushE = lwStall | PCSrcE;
endmodule
