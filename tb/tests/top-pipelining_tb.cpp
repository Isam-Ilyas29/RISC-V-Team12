/*
Quick pipeline check: forwarding, load-use stall and branch flush.
Each test writes a tiny program straight into program.hex and checks a0.
*/

#include "cpu_testbench.h"

#include <fstream>
#include <vector>

unsigned int ticks = 0;

class PipelineTestbench : public CpuTestbench
{
protected:
    // Write the instructions to program.hex (one byte per line, little endian)
    void loadProgram(std::vector<uint32_t> instrs)
    {
        std::ofstream hex("program.hex");
        for (uint32_t instr : instrs) {
            for (int i = 0; i < 4; i++) {
                hex << std::hex << ((instr >> (8 * i)) & 0xFF) << "\n";
            }
        }
        hex.close();  // Must be on disk before the CPU loads it
        std::ofstream data("data.hex");  // Empty data memory
        data.close();

        initSimulation();
        runSimulation(100);
    }
};


// Result used by the very next instruction (forward from M)
TEST_F(PipelineTestbench, ForwardFromM) {
    loadProgram({
        0x00500293,  // addi t0, zero, 5
        0x00528533,  // add  a0, t0, t0
        0x0000006f,  // j    .
    });
    WAVE_EXPECT_EQ(top->a0, 10);
}


// Two instructions in between (written in W while read in D)
TEST_F(PipelineTestbench, ForwardWToD) {
    loadProgram({
        0x00500293,  // addi t0, zero, 5
        0x00000013,  // nop
        0x00000013,  // nop
        0x00528533,  // add  a0, t0, t0
        0x0000006f,  // j    .
    });
    WAVE_EXPECT_EQ(top->a0, 10);
}


// lw result used straight away (1 cycle stall)
TEST_F(PipelineTestbench, LoadUseStall) {
    loadProgram({
        0x00700293,  // addi t0, zero, 7
        0x00502023,  // sw   t0, 0(zero)
        0x00002303,  // lw   t1, 0(zero)
        0x00630533,  // add  a0, t1, t1
        0x0000006f,  // j    .
    });
    WAVE_EXPECT_EQ(top->a0, 14);
}


// The two addis after a taken branch must be flushed
TEST_F(PipelineTestbench, BranchFlush) {
    loadProgram({
        0x00100513,  // addi a0, zero, 1
        0x00000663,  // beq  zero, zero, +12
        0x06450513,  // addi a0, a0, 100
        0x06450513,  // addi a0, a0, 100
        0x00150513,  // addi a0, a0, 1
        0x0000006f,  // j    .
    });
    WAVE_EXPECT_EQ(top->a0, 2);
}
