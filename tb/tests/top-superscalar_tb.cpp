// Superscalar CPU tests (check results, not cycle timing)
#include "cpu_testbench.h"
#include <cstdint>
#include <iostream>
#include <vector>

unsigned int ticks = 0;

class Superscalar : public CpuTestbench
{
protected:
    // Run until a0 == value, counting instructions completed
    uint32_t runUntil(uint32_t value, unsigned limit)
    {
        for (unsigned i = 0; i < limit && top->a0 != value && !HasFatalFailure(); i++) {
            ++issued[top->issue_count];
            runSimulation();
        }
        return top->a0;
    }

    uint64_t issued[4] = {0, 0, 0, 0};
};

// Every RV32I instruction, checked against known results.
TEST_F(Superscalar, Rv32iSelfCheck)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("rv32i_selfcheck", ".S"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    WAVE_EXPECT_EQ(runUntil(0x600D, 2000), 0x600Du);
}

// Pairing rules, loads, branches and jumps.
TEST_F(Superscalar, DualIssueHazards)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("superscalar_hazards", ".S"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    WAVE_EXPECT_EQ(runUntil(0x600D, 2000), 0x600Du);
    EXPECT_GT(issued[2], 0u) << "no cycle issued two instructions";
}

// A predicted loop branch costs one cycle, so 100 trips of 2 instructions take about 200 cycles.
TEST_F(Superscalar, BranchPrediction)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("branch_prediction", ".S"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    WAVE_ASSERT_EQ(runUntil(1, 50), 1u);
    const unsigned start = ticks;
    WAVE_ASSERT_EQ(runUntil(2, 400), 2u);
    EXPECT_LE(ticks - start, 205u) << "taken loop branches were not predicted";
    WAVE_EXPECT_EQ(runUntil(0x600D, 100), 0x600Du);
}

// Loads return the right data on hits, misses, evictions and accesses that cross a word.
TEST_F(Superscalar, Cache)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("cache", ".S"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    WAVE_EXPECT_EQ(runUntil(0x600D, 10000), 0x600Du);
}

// The F1 program shows the right lights after the button is pressed.
TEST_F(Superscalar, F1Lights)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("f1"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    ASSERT_NO_FATAL_FAILURE(runSimulation(100));
    WAVE_ASSERT_EQ(top->a0, 0u);
    top->trigger = 1;
    const std::vector<uint32_t> expected = {0x1, 0x3, 0x7, 0xf, 0x1f, 0x3f, 0x7f, 0xff, 0x0};
    for (uint32_t light : expected) {
        const uint32_t previous = top->a0;
        for (unsigned i = 0; i < 2000 && top->a0 == previous && !HasFatalFailure(); i++)
            runSimulation();
        top->trigger = 0;
        WAVE_ASSERT_EQ(top->a0, light);
    }
}

// Benchmark (3 passes) gives the right result and dual-issues some instructions
TEST_F(Superscalar, BenchmarkAllInstructions)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("benchmark_short", ".S"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    ASSERT_NO_FATAL_FAILURE(runSimulation(100));
    WAVE_ASSERT_EQ(top->a0, 0u);  // waiting for the button
    top->trigger = 1;
    const unsigned start = ticks;
    WAVE_EXPECT_EQ(runUntil(0xFFFF, 400000), 0xFFFFu);
    const unsigned cycles = ticks - start;
    const uint64_t instructions = issued[1] + 2 * issued[2];
    std::cout << "benchmark_short: " << cycles << " cycles, " << instructions
              << " instructions, IPC " << double(instructions) / cycles << '\n';
    EXPECT_GT(issued[2], 0u) << "no cycle issued two instructions";
}

// The PDF program reads a large table and adds up the bins.
TEST_F(Superscalar, PdfProgram)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("5_pdf"));
    ASSERT_NO_FATAL_FAILURE(setData("reference/gaussian.mem"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    WAVE_EXPECT_EQ(runUntil(0x3C03, 400000), 0x3C03u);
}

// Reset in the middle of a program starts it again.
TEST_F(Superscalar, ResetRestarts)
{
    ASSERT_NO_FATAL_FAILURE(setupTest("cache", ".S"));
    ASSERT_NO_FATAL_FAILURE(initSimulation());
    ASSERT_NO_FATAL_FAILURE(runSimulation(777));
    reset();
    WAVE_EXPECT_EQ(runUntil(0x600D, 10000), 0x600Du);
}
