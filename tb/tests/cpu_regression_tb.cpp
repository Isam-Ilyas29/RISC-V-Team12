#include "cpu_testbench.h"
#include <cstdlib>
#include <cstdint>
#include <vector>

unsigned int ticks = 0;

class CpuRegression : public CpuTestbench
{
protected:
    // Check that a0 takes these values in order, however many cycles each one takes.
    // A value equal to the one before it is skipped, since a0 does not change.
    void expectSequence(const std::vector<uint32_t> &values)
    {
        for (const uint32_t value : values) {
            if (top->a0 == value)
                continue;
            const uint32_t previous = top->a0;
            for (unsigned i = 0; i < 64 && top->a0 == previous; i++)
                ASSERT_NO_FATAL_FAILURE(runSimulation());
            WAVE_ASSERT_EQ(top->a0, value);
        }
    }
};

// Check ADD/SUB selection and ADDI immediates from -2048 to 2047.
TEST_F(CpuRegression, ArithmeticDecode)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("arithmetic_decode", ".S"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    expectSequence({
        0,  // li a0,0
        0,  // li t0,7
        0,  // li t1,3
        10,  // add a0,t0,t1
        4,  // sub a0,t0,t1
        1028,  // addi a0,a0,1024
        1027,  // addi a0,a0,-1
        static_cast<uint32_t>(-1021),  // addi a0,a0,-2048
        1026  // addi a0,a0,2047
    });
}

// Run the ADDI/BNE program and check a0 after each instruction and after reset.
TEST_F(CpuRegression, AddiAndBne)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("addi_bne", ".S"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());

    expectSequence({
        static_cast<uint32_t>(-2048),  // li a0,-2048
        static_cast<uint32_t>(-1),  // addi a0,a0,2047
        static_cast<uint32_t>(-1),  // addi zero,a0,3
        0,  // li a0,0
        0,  // li t6,-372
        static_cast<uint32_t>(-366),  // addi a0,t6,6
        static_cast<uint32_t>(-366),  // bne t6,a0,bfc00020 <forward>
        static_cast<uint32_t>(-366),  // mv t5,t6
        static_cast<uint32_t>(-366),  // bne t5,t6,bfc0002c <done>
        0,  // addi a0,a0,366
        static_cast<uint32_t>(-1)  // addi a0,a0,-1
    });

    reset();
    expectSequence({
        0xfffff800u  // first instruction after reset
    });
}

// Run all six branch instructions and check the expected a0 sequence.
TEST_F(CpuRegression, AllBranchInstructions)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("branches", ".S"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    expectSequence({
        0,  // li t1,255
        0,  // li a0,0
        0,  // li a1,0
        0,  // mv a0,a1
        2,  // addi a1,a1,1
        2,  // bne a1,t1,bfc0000c <iloop>
        2,  // mv a0,a1
        2,  // addi a1,a1,1
        3,  // bne a1,t1,bfc0000c <iloop>
        5,  // mv a0,a1
        5,  // addi a1,a1,1
        5,  // bne a1,t1,bfc0000c <iloop>
        5,  // mv a0,a1
        7,  // addi a1,a1,1
        7,  // bne a1,t1,bfc0000c <iloop>
        7,  // mv a0,a1
        7,  // addi a1,a1,1
        8,  // bne a1,t1,bfc0000c <iloop>
        10,  // mv a0,a1
        10,  // addi a1,a1,1
        10,  // bne a1,t1,bfc0000c <iloop>
        10,  // mv a0,a1
        12,  // addi a1,a1,1
        12,  // bne a1,t1,bfc0000c <iloop>
        12,  // mv a0,a1
        12,  // addi a1,a1,1
        13,  // bne a1,t1,bfc0000c <iloop>
        15,  // mv a0,a1
        15,  // addi a1,a1,1
        15,  // bne a1,t1,bfc0000c <iloop>
        15,  // mv a0,a1
        17,  // addi a1,a1,1
        17,  // bne a1,t1,bfc0000c <iloop>
        17,  // mv a0,a1
        17,  // addi a1,a1,1
        18,  // bne a1,t1,bfc0000c <iloop>
        20,  // mv a0,a1
        20,  // addi a1,a1,1
        20,  // bne a1,t1,bfc0000c <iloop>
        20,  // mv a0,a1
        22,  // addi a1,a1,1
        22,  // bne a1,t1,bfc0000c <iloop>
        22,  // mv a0,a1
        22,  // addi a1,a1,1
        23,  // bne a1,t1,bfc0000c <iloop>
        25,  // mv a0,a1
        25,  // addi a1,a1,1
        25,  // bne a1,t1,bfc0000c <iloop>
        25,  // mv a0,a1
        27,  // addi a1,a1,1
        27,  // bne a1,t1,bfc0000c <iloop>
        27,  // mv a0,a1
        27,  // addi a1,a1,1
        28,  // bne a1,t1,bfc0000c <iloop>
        30,  // mv a0,a1
        30,  // addi a1,a1,1
        30,  // bne a1,t1,bfc0000c <iloop>
        30,  // mv a0,a1
        31,  // addi a1,a1,1
        31,  // bne a1,t1,bfc0000c <iloop>
        31,  // mv a0,a1
        32,  // addi a1,a1,1
        32,  // bne a1,t1,bfc0000c <iloop>
        32,  // mv a0,a1
        32,  // addi a1,a1,1
        32,  // bne a1,t1,bfc0000c <iloop>
        33,  // mv a0,a1
        33,  // addi a1,a1,1
        33,  // bne a1,t1,bfc0000c <iloop>
        34,  // mv a0,a1
        34,  // addi a1,a1,1
        34,  // bne a1,t1,bfc0000c <iloop>
        34,  // mv a0,a1
        34,  // addi a1,a1,1
        35,  // bne a1,t1,bfc0000c <iloop>
        35,  // mv a0,a1
        35,  // addi a1,a1,1
        36,  // bne a1,t1,bfc0000c <iloop>
        36,  // mv a0,a1
        36,  // addi a1,a1,1
        36,  // bne a1,t1,bfc0000c <iloop>
        36,  // mv a0,a1
        37,  // addi a1,a1,1
        37,  // bne a1,t1,bfc0000c <iloop>
        37,  // mv a0,a1
        38,  // addi a1,a1,1
        38,  // bne a1,t1,bfc0000c <iloop>
        38,  // mv a0,a1
        38,  // addi a1,a1,1
        38,  // bne a1,t1,bfc0000c <iloop>
        39,  // mv a0,a1
        39,  // addi a1,a1,1
        39,  // bne a1,t1,bfc0000c <iloop>
        40,  // mv a0,a1
        40,  // addi a1,a1,1
        40,  // bne a1,t1,bfc0000c <iloop>
        40,  // mv a0,a1
        40,  // addi a1,a1,1
        41,  // bne a1,t1,bfc0000c <iloop>
        41,  // mv a0,a1
        41,  // addi a1,a1,1
        42,  // bne a1,t1,bfc0000c <iloop>
        42,  // mv a0,a1
        43  // addi a1,a1,1
    });
}

// Run register and immediate shifts, checking masking, sign extension and x0.
TEST_F(CpuRegression, ShiftInstructions)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("shifts", ".S"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    expectSequence({
        0x00000000u,  // li a0,0
        0x00000000u,  // li t0,-8
        0xfffffff8u,  // slli a0,t0,0x0
        0xfffffff0u,  // slli a0,t0,0x1
        0x00000000u,  // slli a0,t0,0x1f
        0xfffffff8u,  // srli a0,t0,0x0
        0x7ffffffcu,  // srli a0,t0,0x1
        0x00000001u,  // srli a0,t0,0x1f
        0xfffffff8u,  // srai a0,t0,0x0
        0xfffffffcu,  // srai a0,t0,0x1
        0xffffffffu,  // srai a0,t0,0x1f
        0xffffffffu,  // li t1,0
        0xfffffff8u,  // sll a0,t0,t1
        0xfffffff8u,  // li t1,1
        0xfffffff0u,  // sll a0,t0,t1
        0xfffffff0u,  // li t1,31
        0x00000000u,  // sll a0,t0,t1
        0x00000000u,  // li t1,32
        0xfffffff8u,  // sll a0,t0,t1
        0xfffffff8u,  // li t1,33
        0xfffffff0u,  // sll a0,t0,t1
        0xfffffff0u,  // li t1,-1
        0x00000000u,  // sll a0,t0,t1
        0x00000000u,  // li t1,0
        0xfffffff8u,  // srl a0,t0,t1
        0xfffffff8u,  // li t1,1
        0x7ffffffcu,  // srl a0,t0,t1
        0x7ffffffcu,  // li t1,31
        0x00000001u,  // srl a0,t0,t1
        0x00000001u,  // li t1,32
        0xfffffff8u,  // srl a0,t0,t1
        0xfffffff8u,  // li t1,33
        0x7ffffffcu,  // srl a0,t0,t1
        0x7ffffffcu,  // li t1,-1
        0x00000001u,  // srl a0,t0,t1
        0x00000001u,  // li t1,0
        0xfffffff8u,  // sra a0,t0,t1
        0xfffffff8u,  // li t1,1
        0xfffffffcu,  // sra a0,t0,t1
        0xfffffffcu,  // li t1,31
        0xffffffffu,  // sra a0,t0,t1
        0xffffffffu,  // li t1,32
        0xfffffff8u,  // sra a0,t0,t1
        0xfffffff8u,  // li t1,33
        0xfffffffcu,  // sra a0,t0,t1
        0xfffffffcu,  // li t1,-1
        0xffffffffu,  // sra a0,t0,t1
        0x00000001u,  // li a0,1
        0x80000000u,  // slli a0,a0,0x1f
        0xffffffffu,  // srai a0,a0,0x1f
        0xffffffffu,  // srli zero,a0,0x1
        0x00000000u  // li a0,0
    });
}

// Check forward and backward jumps, return addresses and JALR returns.
TEST_F(CpuRegression, JumpInstructions)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("jumps", ".S"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    expectSequence({
        0,  // li a0,0
        0,  // jal ra,bfc00010 <forward>
        0xbfc00008u,  // mv a0,ra
        0xbfc00008u,  // li t0,33
        0xbfc00008u,  // jalr t0,t0
        0xbfc0001cu,  // mv a0,t0
        0xbfc0001cu,  // li t1,53
        0xbfc0001cu,  // jalr t2,-4(t1)
        44,  // mv a0,t2
        44,  // ret
        45,  // addi a0,a0,1
        45,  // j bfc00038 <done>
        45,  // j bfc00048 <jump_back>
        45,  // jal t1,bfc0003c <back>
        0xbfc0004cu,  // mv a0,t1
        0xbfc0004cu,  // j bfc00050 <finish>
        0xbfc0004du,  // addi a0,a0,1
        0xbfc0004du,  // j bfc00054 <hold>
        0xbfc0004du  // j bfc00054 <hold>
    });
}

// Store and load words, checking that loaded data reaches the correct register.
TEST_F(CpuRegression, LoadStoreWriteback)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("memory", ".S"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    expectSequence({
        0,  // li a0,0
        0,  // li t0,16
        0,  // li t1,123
        0,  // sw t1,-4(t0)
        0,  // li t1,0
        123,  // lw a0,-4(t0)
        123,  // li t1,-1
        123,  // sw t1,4(t0)
        123,  // lw zero,4(t0)
        0xffffffffu  // lw a0,4(t0)
    });
}

// Check signed/unsigned byte and halfword loads, and preserve bytes outside each store.
TEST_F(CpuRegression, ByteAndHalfwordTransfers)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("partial_memory", ".S"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    expectSequence({
        0,  // li a0,0
        0,  // li t0,16
        0,  // li t1,-1
        0,  // sw t1,0(t0)
        0,  // li t1,-128
        0,  // sb t1,1(t0)
        0xffffff80u,  // lb a0,1(t0)
        0x80u,  // lbu a0,1(t0)
        0xffff80ffu,  // lw a0,0(t0)
        0xffff80ffu,  // li t1,1
        0xffff80ffu,  // slli t1,t1,0xf
        0xffff80ffu,  // sh t1,2(t0)
        0x800080ffu,  // lw a0,0(t0)
        0xffff8000u,  // lh a0,2(t0)
        0x8000u,  // lhu a0,2(t0)
        0xffffffffu,  // lb a0,0(t0)
        0xffu,  // lbu a0,0(t0)
        0xffu,  // li t1,127
        0xffu,  // sb t1,1(t0)
        0x7fu,  // lb a0,1(t0)
        0x7fu,  // lbu a0,1(t0)
        0x7fffu,  // lh a0,0(t0)
        0x7fffu,  // lhu a0,0(t0)
        0x80007fffu  // lw a0,0(t0)
    });
}

// Run shifts, memory operations, branches and jumps together for the overview waveform.
TEST_F(CpuRegression, Overview)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("overview", ".S"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    expectSequence({
        0,  // li a0,0
        0,  // li t0,-8
        0,  // li t1,1
        0xfffffff0u,  // slli a0,t0,0x1
        0x7ffffffcu,  // srli a0,t0,0x1
        0xfffffffcu,  // srai a0,t0,0x1
        0xfffffff0u,  // sll a0,t0,t1
        0x7ffffffcu,  // srl a0,t0,t1
        0xfffffffcu,  // sra a0,t0,t1
        0xfffffffcu,  // sw a0,0(zero)
        0,  // li a0,0
        0xfffffffcu,  // lw a0,0(zero)
        0xfffffffcu,  // beq t0,t0,bfc00038 <check_bne>
        0xfffffffcu,  // bne t0,t1,bfc00040 <check_blt>
        0xfffffffcu,  // blt t0,t1,bfc00048 <check_bge>
        0xfffffffcu,  // bge t1,t0,bfc00050 <check_bltu>
        0xfffffffcu,  // bltu t1,t0,bfc00058 <check_bgeu>
        0xfffffffcu,  // bgeu t0,t1,bfc00060 <call_function>
        0xfffffffcu,  // jal ra,bfc0006c <increment>
        0xfffffffdu,  // addi a0,a0,1
        0xfffffffdu,  // ret
        0xfffffffeu,  // addi a0,a0,1
        0xfffffffeu,  // j bfc00074 <done>
        0xfffffffeu,  // j bfc00074 <done>
        0xfffffffeu  // j bfc00074 <done>
    });
}

int main(int argc, char **argv)
{
    testing::InitGoogleTest(&argc, argv);
    return RUN_ALL_TESTS();
}

// Run the benchmark for 3 passes: it waits for the trigger, counts passes in a0,
// checks every pass against the Python model and ends with a0 = 0xFFFF.
// Only the final result is checked, so it works for any pipeline timing.
TEST_F(CpuRegression, BenchmarkAllInstructions)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("benchmark_short", ".S"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    ASSERT_NO_FATAL_FAILURE(runSimulation(100));
    WAVE_ASSERT_EQ(top->a0, 0u) << "must wait for the trigger";

    top->trigger = 1;
    uint32_t expectedPass = 1;
    const unsigned start = ticks;
    while (top->a0 != 0xffffu && ticks - start < 400000) {
        ASSERT_NO_FATAL_FAILURE(runSimulation());
        if (top->a0 == expectedPass)
            ++expectedPass;
        ASSERT_NE(top->a0 & 0xfff0u, 0x5550u) << "benchmark reported an error";
    }
    WAVE_ASSERT_EQ(top->a0, 0xffffu);
    WAVE_EXPECT_EQ(expectedPass, 4u) << "a0 should count passes 1, 2, 3";
    std::cout << "Benchmark: 3 passes in " << ticks - start << " cycles\n";
}
