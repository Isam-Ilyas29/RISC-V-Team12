// Counts the hazards in a program, so the pipeline model can use real rates.
//
// It runs the program one instruction at a time (like the single-cycle CPU) and,
// for every instruction, checks whether it uses a result from the one or two
// instructions before it. It also counts taken branches and jumps.
//
// Build and run (from the repo root):
//   gcc -O2 -o hazard_count docs/analysis/hazard_count.c
//   ./hazard_count fpga/Benchmarking/programs/benchmark.hex
//
// Memory map is the same as the CPUs: program at 0xBFC00000, 128 KiB data
// memory at 0x0, trigger button at 0x20000 (always pressed here).
// Stops when a0 = 0xFFFF (benchmark passed) or 0x555x (benchmark failed).

#include <stdint.h>
#include <stdio.h>

#define IMEM_BASE 0xBFC00000u
#define TRIGGER   0x00020000u

static uint8_t imem[4096], dmem[1 << 17];
static uint32_t x[32];

static uint32_t load8(uint32_t a) { return a == TRIGGER ? 1 : dmem[a & 0x1FFFF]; }
static void store8(uint32_t a, uint8_t v) { if (a < TRIGGER) dmem[a] = v; }

int main(int argc, char **argv) {
    if (argc < 2) { printf("usage: %s program.hex\n", argv[0]); return 1; }
    FILE *f = fopen(argv[1], "r");
    if (!f) { printf("can't open %s\n", argv[1]); return 1; }
    unsigned byte; int n = 0;
    while (n < 4096 && fscanf(f, "%x", &byte) == 1) imem[n++] = byte;
    fclose(f);

    // Destination register of the previous two instructions (0 = none), and whether each was a load
    int rd_1 = 0, load_1 = 0, rd_2 = 0, load_2 = 0;
    unsigned long long instrs = 0, branches = 0, taken = 0, jal = 0, jalr = 0, loads = 0, stores = 0;
    unsigned long long load_use = 0, load_use_as_built = 0, alu_use_1 = 0, alu_use_2 = 0, load_use_2 = 0;

    uint32_t pc = IMEM_BASE;
    for (;;) {
        uint32_t o = pc - IMEM_BASE;
        uint32_t in = imem[o] | imem[o + 1] << 8 | imem[o + 2] << 16 | (uint32_t)imem[o + 3] << 24;
        uint32_t op = in & 0x7f, rd = (in >> 7) & 31, f3 = (in >> 12) & 7;
        uint32_t rs1 = (in >> 15) & 31, rs2 = (in >> 20) & 31, f7 = in >> 25;
        int32_t imm_i = (int32_t)in >> 20;
        int32_t imm_s = ((int32_t)(in & 0xfe000000) >> 20) | ((in >> 7) & 0x1f);
        int32_t imm_b = ((int32_t)(in & 0x80000000) >> 19) | ((in & 0x80) << 4) | ((in >> 20) & 0x7e0) | ((in >> 7) & 0x1e);
        int32_t imm_j = ((int32_t)(in & 0x80000000) >> 11) | (in & 0xff000) | ((in >> 9) & 0x800) | ((in >> 20) & 0x7fe);

        // Which source registers this instruction really uses
        int uses_rs1 = op == 0x67 || op == 0x63 || op == 0x03 || op == 0x23 || op == 0x13 || op == 0x33;
        int uses_rs2 = op == 0x63 || op == 0x23 || op == 0x33;
        int needs_1 = rd_1 && ((uses_rs1 && rs1 == rd_1) || (uses_rs2 && rs2 == rd_1));
        int needs_2 = rd_2 && ((uses_rs1 && rs1 == rd_2) || (uses_rs2 && rs2 == rd_2));

        if (load_1 && needs_1) load_use++;
        // Our hazard unit compares the rs1 and rs2 fields even when an instruction doesn't use them
        if (load_1 && rd_1 && (rs1 == rd_1 || rs2 == rd_1)) load_use_as_built++;
        if (!load_1 && needs_1) alu_use_1++;
        if (!needs_1 && needs_2 && !load_2) alu_use_2++;
        if (!needs_1 && needs_2 && load_2) load_use_2++;
        instrs++;

        uint32_t a = x[rs1], b = x[rs2], next = pc + 4, result = 0;
        int writes = 0, is_load = 0;
        switch (op) {
        case 0x37: result = in & 0xfffff000; writes = 1; break;                      // lui
        case 0x17: result = pc + (in & 0xfffff000); writes = 1; break;               // auipc
        case 0x6f: result = pc + 4; writes = 1; next = pc + imm_j; jal++; break;     // jal
        case 0x67: result = pc + 4; writes = 1; next = (a + imm_i) & ~1u; jalr++; break;
        case 0x63: {                                                                 // branches
            int t = f3 == 0 ? a == b : f3 == 1 ? a != b : f3 == 4 ? (int32_t)a < (int32_t)b
                  : f3 == 5 ? (int32_t)a >= (int32_t)b : f3 == 6 ? a < b : a >= b;
            branches++;
            if (t) { next = pc + imm_b; taken++; }
            break;
        }
        case 0x03: {                                                                 // loads
            uint32_t ad = a + imm_i;
            loads++; writes = 1; is_load = 1;
            if (f3 == 0) result = (int32_t)(int8_t)load8(ad);
            else if (f3 == 1) result = (int32_t)(int16_t)(load8(ad) | load8(ad + 1) << 8);
            else if (f3 == 2) result = load8(ad) | load8(ad + 1) << 8 | load8(ad + 2) << 16 | load8(ad + 3) << 24;
            else if (f3 == 4) result = load8(ad);
            else result = load8(ad) | load8(ad + 1) << 8;
            break;
        }
        case 0x23: {                                                                 // stores
            uint32_t ad = a + imm_s;
            stores++;
            store8(ad, b);
            if (f3 >= 1) store8(ad + 1, b >> 8);
            if (f3 == 2) { store8(ad + 2, b >> 16); store8(ad + 3, b >> 24); }
            break;
        }
        case 0x13: case 0x33: {                                                      // ALU, immediate and register
            uint32_t y = op == 0x13 ? (uint32_t)imm_i : b, sh = y & 31;
            int sub = op == 0x33 && (f7 & 0x20), arith = f7 & 0x20;
            writes = 1;
            if (f3 == 0) result = sub ? a - y : a + y;
            else if (f3 == 1) result = a << sh;
            else if (f3 == 2) result = (int32_t)a < (int32_t)y;
            else if (f3 == 3) result = a < y;
            else if (f3 == 4) result = a ^ y;
            else if (f3 == 5) result = arith ? (uint32_t)((int32_t)a >> sh) : a >> sh;
            else if (f3 == 6) result = a | y;
            else result = a & y;
            break;
        }
        default: printf("unknown instruction %08x at %08x\n", in, pc); return 1;
        }
        if (writes && rd) x[rd] = result;
        rd_2 = rd_1; load_2 = load_1;
        rd_1 = (writes && rd) ? rd : 0; load_1 = is_load;
        if (x[10] == 0xFFFF || (x[10] >> 4) == 0x555) break;
        pc = next;
    }

    unsigned long long redirects = taken + jal + jalr;
    double N = instrs;
    printf("a0 at the end:                 0x%x\n", x[10]);
    printf("instructions:                  %llu\n", instrs);
    printf("branches (taken):              %llu (%llu)\n", branches, taken);
    printf("jal, jalr:                     %llu, %llu\n", jal, jalr);
    printf("loads, stores:                 %llu, %llu\n", loads, stores);
    printf("taken branches + jumps:        %llu  (%.2f%%)\n", redirects, 100 * redirects / N);
    printf("load used by next instruction: %llu  (%.2f%%)\n", load_use, 100 * load_use / N);
    printf("  as our hazard unit sees it:  %llu  (%.2f%%)\n", load_use_as_built, 100 * load_use_as_built / N);
    printf("ALU result used 1 later:       %llu  (%.2f%%)\n", alu_use_1, 100 * alu_use_1 / N);
    printf("ALU result used 2 later:       %llu  (%.2f%%)\n", alu_use_2, 100 * alu_use_2 / N);
    printf("load result used 2 later:      %llu  (%.2f%%)\n", load_use_2, 100 * load_use_2 / N);
    printf("5-stage cycles = instructions + 2 x redirects + load-use stalls = %llu (CPI %.4f)\n",
           instrs + 2 * redirects + load_use_as_built, (instrs + 2 * redirects + load_use_as_built) / N);
    return 0;
}
