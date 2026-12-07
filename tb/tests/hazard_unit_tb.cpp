#include "base_testbench.h"

class HazardUnitTestbench : public BaseTestbench
{
protected:
    void initializeInputs() override
    {
        top->Rs1D = 0;  top->Rs2D = 0;
        top->Rs1E = 0;  top->Rs2E = 0;  top->RdE = 0;
        top->ResultSrcE = 0;  top->PCSrcE = 0;
        top->RdM = 0;  top->RegWriteM = 0;
        top->RdW = 0;  top->RegWriteW = 0;
    }
    
    void expectNoStallOrFlush()
    {
        WAVE_EXPECT_EQ(top->StallF, 0u);
        WAVE_EXPECT_EQ(top->StallD, 0u);
        WAVE_EXPECT_EQ(top->FlushD, 0u);
        WAVE_EXPECT_EQ(top->FlushE, 0u);
    }
};

//no forwarding, no stalls, no flushes
TEST_F(HazardUnitTestbench, Idle)
{
    sample();
    WAVE_EXPECT_EQ(top->ForwardAE, 0b00u);
    WAVE_EXPECT_EQ(top->ForwardBE, 0b00u);
    expectNoStallOrFlush();
}


//add x1,... ; sub x4, x1, x5  -> x1 comes from the MEM stage
TEST_F(HazardUnitTestbench, ForwardFromMem)
{
    top->Rs1E = 1;
    top->Rs2E = 5;
    top->RdM = 1;
    top->RegWriteM = 1;
    sample();
    WAVE_EXPECT_EQ(top->ForwardAE, 0b10u);
    WAVE_EXPECT_EQ(top->ForwardBE, 0b00u);

    //same dependency on the second operand
    top->Rs1E = 5;
    top->Rs2E = 1;
    sample();
    WAVE_EXPECT_EQ(top->ForwardAE, 0b00u);
    WAVE_EXPECT_EQ(top->ForwardBE, 0b10u);
    expectNoStallOrFlush();
}


//add x1,... ; nop ; sub x4, x1, x5  -> x1 comes from the WB stage
TEST_F(HazardUnitTestbench, ForwardFromWb)
{
    top->Rs1E = 1;
    top->Rs2E = 1;
    top->RdW = 1;
    top->RegWriteW = 1;
    sample();
    WAVE_EXPECT_EQ(top->ForwardAE, 0b01u);
    WAVE_EXPECT_EQ(top->ForwardBE, 0b01u);
    expectNoStallOrFlush();
}


//add x1 ; add x1 ; sub x4, x1, x1 -> the newer value (MEM) must win over WB
TEST_F(HazardUnitTestbench, MemHasPriorityOverWb)
{
    top->Rs1E = 1;
    top->Rs2E = 1;
    top->RdM = 1;
    top->RegWriteM = 1;
    top->RdW = 1;
    top->RegWriteW = 1;
    sample();
    WAVE_EXPECT_EQ(top->ForwardAE, 0b10u);
    WAVE_EXPECT_EQ(top->ForwardBE, 0b10u);
}


//each operand picks its own source independently
TEST_F(HazardUnitTestbench, DifferentSourcesPerOperand)
{
    top->Rs1E = 1;
    top->Rs2E = 2;
    top->RdM = 1;
    top->RegWriteM = 1;
    top->RdW = 2;
    top->RegWriteW = 1;
    sample();
    WAVE_EXPECT_EQ(top->ForwardAE, 0b10u);
    WAVE_EXPECT_EQ(top->ForwardBE, 0b01u);
}


//stores/branches don't write rd: no forwarding even if numbers match
TEST_F(HazardUnitTestbench, NoForwardWithoutRegWrite)
{
    top->Rs1E = 1;
    top->Rs2E = 1;
    top->RdM = 1;
    top->RegWriteM = 0;
    top->RdW = 1;
    top->RegWriteW = 0;
    sample();
    WAVE_EXPECT_EQ(top->ForwardAE, 0b00u);
    WAVE_EXPECT_EQ(top->ForwardBE, 0b00u);
}


//MEM matches but doesn't write -> fall through to WB if WB writes
TEST_F(HazardUnitTestbench, FallThroughToWbWhenMemDoesNotWrite)
{
    top->Rs1E = 1;
    top->RdM = 1;
    top->RegWriteM = 0;
    top->RdW = 1;
    top->RegWriteW = 1;
    sample();
    WAVE_EXPECT_EQ(top->ForwardAE, 0b01u);
}


//x0 is hard-wired to zero
TEST_F(HazardUnitTestbench, NeverForwardX0)
{
    top->Rs1E = 0;
    top->Rs2E = 0;
    top->RdM = 0;
    top->RegWriteM = 1;
    top->RdW = 0;
    top->RegWriteW = 1;
    sample();
    WAVE_EXPECT_EQ(top->ForwardAE, 0b00u);
    WAVE_EXPECT_EQ(top->ForwardBE, 0b00u);
}


//register numbers differ: no forwarding
TEST_F(HazardUnitTestbench, NoForwardOnMismatch)
{
    top->Rs1E = 3;
    top->Rs2E = 4;
    top->RdM = 1;
    top->RegWriteM = 1;
    top->RdW = 2;
    top->RegWriteW = 1;
    sample();
    WAVE_EXPECT_EQ(top->ForwardAE, 0b00u);
    WAVE_EXPECT_EQ(top->ForwardBE, 0b00u);
}


//lw x1, 0(x2) ; sub x4, x1, x5  -> stall F and D, bubble into E
TEST_F(HazardUnitTestbench, LoadUseStallRs1)
{
    top->ResultSrcE = 0b001;
    top->RdE = 1;
    top->Rs1D = 1;
    top->Rs2D = 5;
    sample();
    WAVE_EXPECT_EQ(top->StallF, 1u);
    WAVE_EXPECT_EQ(top->StallD, 1u);
    WAVE_EXPECT_EQ(top->FlushE, 1u);
    WAVE_EXPECT_EQ(top->FlushD, 0u);
}


//lw x1, 0(x2) ; sub x4, x5, x1  -> same, through rs2
TEST_F(HazardUnitTestbench, LoadUseStallRs2)
{
    top->ResultSrcE = 0b001;
    top->RdE = 1;
    top->Rs1D = 5;
    top->Rs2D = 1;
    sample();
    WAVE_EXPECT_EQ(top->StallF, 1u);
    WAVE_EXPECT_EQ(top->StallD, 1u);
    WAVE_EXPECT_EQ(top->FlushE, 1u);
    WAVE_EXPECT_EQ(top->FlushD, 0u);
}


//load whose result isn't used by the next instruction: no stall
TEST_F(HazardUnitTestbench, LoadWithoutUse)
{
    top->ResultSrcE = 0b001;
    top->RdE = 1;
    top->Rs1D = 2;
    top->Rs2D = 3;
    sample();
    expectNoStallOrFlush();
}


//ALU instruction in E with a dependent instruction in D: forwarding handles it, no stall
TEST_F(HazardUnitTestbench, AluDependencyDoesNotStall)
{
    top->ResultSrcE = 0b000;
    top->RdE = 1;
    top->Rs1D = 1;
    top->Rs2D = 1;
    sample();
    expectNoStallOrFlush();
}


//lw x0, ... : writes nothing, so no stall even if D reads x0
TEST_F(HazardUnitTestbench, LoadToX0DoesNotStall)
{
    top->ResultSrcE = 0b001;
    top->RdE = 0;
    top->Rs1D = 0;
    top->Rs2D = 0;
    sample();
    expectNoStallOrFlush();
}


//taken branch / jump in E: flush D and E, no stall
TEST_F(HazardUnitTestbench, BranchTakenFlushes)
{
    top->PCSrcE = 1;
    sample();
    WAVE_EXPECT_EQ(top->FlushD, 1u);
    WAVE_EXPECT_EQ(top->FlushE, 1u);
    WAVE_EXPECT_EQ(top->StallF, 0u);
    WAVE_EXPECT_EQ(top->StallD, 0u);
}


//branch not taken: nothing happens
TEST_F(HazardUnitTestbench, BranchNotTaken)
{
    top->PCSrcE = 0;
    sample();
    expectNoStallOrFlush();
}
