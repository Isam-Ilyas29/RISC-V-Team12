/*
Verifies instruction cache
*/

#include "base_testbench.h"

unsigned int ticks = 0;

class InstructionCacheTestbench : public BaseTestbench
{
protected:
    void initializeInputs() override
    {
        top->clk = 0;
        top->addr = 0;
        top->rst = 1;
        tick();
        top->rst = 0;
    }

    void tick()
    {
        top->clk = 1;
        sample();
        top->clk = 0;
        sample();
    }

    // Fake instruction memory
    void setAddr(uint32_t addr)
    {
        top->addr = addr;
        sample();
        for (int w = 0; w < 4; w++) top->rd[w] = top->a + 4 * w;
        sample();
    }

    // Miss: 1 cycle waiting for memory, 1 cycle to fill
    void fetch(uint32_t addr)
    {
        setAddr(addr);
        tick();
        tick();
    }
};


// First fetch misses, then hits
TEST_F(InstructionCacheTestbench, MissThenHit) {
    setAddr(0x100);
    WAVE_EXPECT_EQ(top->stall, 1);
    tick();
    WAVE_EXPECT_EQ(top->stall, 1);
    tick();
    WAVE_EXPECT_EQ(top->stall, 0);
    WAVE_EXPECT_EQ(top->out, 0x100);
}


// One miss brings in the whole line (4 instructions)
TEST_F(InstructionCacheTestbench, WholeLine) {
    fetch(0x100);
    for (uint32_t addr : {0x100u, 0x104u, 0x108u, 0x10Cu}) {
        setAddr(addr);
        WAVE_EXPECT_EQ(top->stall, 0);
        WAVE_EXPECT_EQ(top->out, addr);
    }
}


// 4 lines in the same set all fit (4 ways)
TEST_F(InstructionCacheTestbench, FourWays) {
    for (uint32_t addr : {0x000u, 0x040u, 0x080u, 0x0C0u}) fetch(addr);
    for (uint32_t addr : {0x000u, 0x040u, 0x080u, 0x0C0u}) {
        setAddr(addr);
        WAVE_EXPECT_EQ(top->stall, 0);
        WAVE_EXPECT_EQ(top->out, addr);
    }
}


// A 5th line in the same set kicks out the least recently used one (0x000)
TEST_F(InstructionCacheTestbench, PlruEvicts) {
    for (uint32_t addr : {0x000u, 0x040u, 0x080u, 0x0C0u, 0x100u}) fetch(addr);
    setAddr(0x000);
    WAVE_EXPECT_EQ(top->stall, 1);  // evicted
    setAddr(0x0C0);
    WAVE_EXPECT_EQ(top->stall, 0);  // still there
}
