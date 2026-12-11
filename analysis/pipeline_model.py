"""
Pipeline depth model for our RV32I CPU on the PYNQ-Z1 (XC7Z020, speed grade -1).

Method (Kunkel and Smith, 1986): the clock period of a pipeline is the slowest
stage's propagation delay plus a fixed overhead per stage (clock-to-Q, setup,
clock skew, jitter). Performance is clock period x CPI, where CPI grows with
the stalls and flushes that a deeper pipeline causes.

Delays come from Path 1 of the single-cycle CPU's Vivado timing report
(Vivado 2026.2, 27 Nov 2026). Hazard rates come from hazard_count.c run on
tb/asm/benchmark.S.

Run: python3 docs/analysis/pipeline_model.py
"""

import itertools

# Path 1 of the single-cycle timing report, split into its smallest pieces (ns).
# Each piece is a wire plus the logic it drives, so a pipeline register can go
# after any piece. "F" is the forwarding mux a pipeline adds (an estimate).
PIECES = [
    ("P1", "Fetch: PC wire + instruction memory", 1.009),
    ("P2", "Fetch: instruction memory", 0.556),
    ("P3", "Register read", 1.340),
    ("P4", "Register read", 0.969),
    ("F", "Forwarding mux (estimate)", None),
    ("P5", "ALU input mux", 0.827),
    ("P6", "ALU", 1.101),
    ("P7", "ALU", 1.088),
    ("P8", "ALU", 0.942),
    ("P9", "ALU", 0.462),
    ("P10", "Data memory read", 1.725),
    ("P11", "Load byte select", 1.149),
    ("P12", "Load sign/zero extend", 0.881),
    ("P13", "Result mux", 0.770),
    ("P14", "Result mux", 0.785),
    ("P15", "Wire into the register file", 1.523),
]
T_PCQ, T_SETUP, T_SKEW, T_JITTER = 0.518, 0.081, 0.064, 0.035
OVERHEAD = T_PCQ + T_SETUP + T_SKEW + T_JITTER  # 0.698 ns per stage

# Hazard rates, per instruction
TYPICAL = dict(b=0.13, aa1=0.30, aa2=0.15, lu1=0.05, lu2=0.03)
N_INSTR = 99_978_338
MEASURED = dict(  # from hazard_count.c on the benchmark
    b=17_974_747 / N_INSTR,    # taken branches + jumps
    aa1=16_862_050 / N_INSTR,  # ALU result used by the next instruction
    aa2=15_415_310 / N_INSTR,  # ALU result used two instructions later
    lu1=10_036_880 / N_INSTR,  # load result used by the next instruction
    lu2=9_183_733 / N_INSTR,   # load result used two instructions later
)

IDX = {p[0]: i for i, p in enumerate(PIECES)}


def forwarding_delay(sources):
    # A bigger mux is slower once there are more places to forward from
    return 1.1 if sources <= 4 else (1.4 if sources <= 8 else 1.7)


def evaluate(cuts, hz):
    """cuts = set of piece indices that have a pipeline register after them."""
    stage_of, s = [], 1
    for i in range(len(PIECES)):
        stage_of.append(s)
        if i in cuts:
            s += 1
    n = s
    s_fwd, s_alu, s_load = stage_of[IDX["F"]], stage_of[IDX["P9"]], stage_of[IDX["P12"]]
    delays = [0.0] * n
    for i, (name, _, d) in enumerate(PIECES):
        delays[stage_of[i] - 1] += forwarding_delay(n - s_fwd + 1) if name == "F" else d
    tc = max(delays) + OVERHEAD
    branch_penalty = s_alu - 1  # branches resolve at the end of the ALU
    alu_stall = s_alu - s_fwd
    load_stall = s_load - s_fwd
    cpi = (1 + hz["b"] * branch_penalty
           + hz["aa1"] * alu_stall + hz["aa2"] * max(0, alu_stall - 1)
           + hz["lu1"] * load_stall + hz["lu2"] * max(0, load_stall - 1))
    return dict(n=n, tc=tc, cpi=cpi, tpi=tc * cpi, delays=delays)


def single_cycle():
    tc = sum(d for name, _, d in PIECES if name != "F") + OVERHEAD
    return dict(n=1, tc=tc, cpi=1.0, tpi=tc, delays=[tc - OVERHEAD])


def best(n, hz):
    if n == 1:
        return single_cycle()
    results = (evaluate(set(c), hz) for c in itertools.combinations(range(len(PIECES) - 1), n - 1))
    return min(results, key=lambda r: r["tpi"])


TEXTBOOK_5 = {IDX["P2"], IDX["P4"], IDX["P9"], IDX["P12"]}  # F | D | E | M | W


def path(name, pieces):
    total = sum(d for _, d in pieces)
    print(f"\n{name}")
    for label, d in pieces:
        print(f"  {label:44s} {d:6.3f}")
    print(f"  {'Total':44s} {total:6.3f} ns  ->  {1000 / total:.1f} MHz")
    return total


if __name__ == "__main__":
    sc = single_cycle()
    print(f"Single-cycle: t_pd = {sc['delays'][0]:.3f} ns, T_c = {sc['tc']:.3f} ns ({1000 / sc['tc']:.1f} MHz)")

    for label, hz in [("Typical hazard rates", TYPICAL), ("Measured hazard rates (benchmark)", MEASURED)]:
        print(f"\n{label}: " + ", ".join(f"{k}={v:.4f}" for k, v in hz.items()))
        print(" N   clock    CPI   time/instr  speed-up")
        rows = {n: best(n, hz) for n in range(1, 16)}
        for n, r in rows.items():
            print(f"{n:2d}  {1000 / r['tc']:4.0f} MHz  {r['cpi']:.2f}  {r['tpi']:6.2f} ns   {sc['tpi'] / r['tpi']:.2f}x")
        t5 = evaluate(TEXTBOOK_5, hz)
        print(f" 5 textbook split: {1000 / t5['tc']:.0f} MHz, CPI {t5['cpi']:.2f}, "
              f"{t5['tpi']:.2f} ns, {sc['tpi'] / t5['tpi']:.2f}x, stage delays "
              + ", ".join(f"{d:.2f}" for d in t5["delays"]))
        top = min(rows.values(), key=lambda r: r["tpi"])
        print(f" best: {top['n']} stages; within 5%: {[n for n, r in rows.items() if r['tpi'] <= 1.05 * top['tpi']]}")

    # Our design: the block RAM's output register is the M/W register, so byte
    # select, extend and the result mux run in W, then forward into the branch
    # check and flush in the same cycle.
    BRAM_CLK_TO_OUT = 2.46  # DS187 Table 65, T_RCKO_DO, -1 speed grade
    BRAM_ADDR_SETUP = 0.57  # DS187 Table 65, T_RCCK_ADDRA, -1 speed grade
    FLUSH = 0.124 + 0.124 + 0.978  # two LUTs + a high-fanout wire (fo=258 net in Path 1)
    CAPTURE = T_SETUP + T_SKEW + T_JITTER
    built = path("Built design: load data -> forward -> branch -> flush", [
        ("Block RAM clock-to-out (datasheet)", BRAM_CLK_TO_OUT),
        ("Byte select (P11)", 1.149),
        ("Sign/zero extend (P12)", 0.881),
        ("Result mux (P13 + P14)", 0.770 + 0.785),
        ("Forwarding mux (estimate)", 1.1),
        ("Branch compare (ALU, P6-P9)", 1.101 + 1.088 + 0.942 + 0.462),
        ("Flush: 2 LUTs + high-fanout wire", FLUSH),
        ("Setup + skew + jitter", CAPTURE),
    ])
    measured = 15.0 - 0.340  # 66.7 MHz build, WNS +0.340 ns
    print(f"  Measured on the board build: {measured:.3f} ns -> {1000 / measured:.1f} MHz "
          f"(model is {100 * (measured / built - 1):.0f}% short)")

    a1 = path("Future design, path 1: load data -> forward -> branch -> flush", [
        ("Flip-flop clock-to-Q", T_PCQ),
        ("Result mux (P13 + P14)", 0.770 + 0.785),
        ("Forwarding mux (estimate)", 1.1),
        ("Branch compare (ALU, P6-P9)", 1.101 + 1.088 + 0.942 + 0.462),
        ("Flush: 2 LUTs + high-fanout wire", FLUSH),
        ("Setup + skew + jitter", CAPTURE),
    ])
    a2 = path("Future design, path 2: ALU -> block RAM address", [
        ("Flip-flop clock-to-Q", T_PCQ),
        ("Forwarding mux (estimate)", 1.1),
        ("ALU input mux (P5)", 0.827),
        ("ALU (P6-P9)", 1.101 + 1.088 + 0.942 + 0.462),
        ("Wire to the RAM address pins (Path 1)", 0.908),
        ("Block RAM address setup (datasheet)", BRAM_ADDR_SETUP),
        ("Skew + jitter", T_SKEW + T_JITTER),
    ])
    future = max(a1, a2)
    scaled = future * measured / built
    cycles = 146_251_353
    print(f"\nFuture design: model {future:.2f} ns ({1000 / future:.0f} MHz); "
          f"scaled by the built design's error: {scaled:.2f} ns ({1000 / scaled:.0f} MHz)")
    print(f"Benchmark: built {cycles * 15.0e-9:.3f} s at 66.7 MHz, future about "
          f"{cycles * scaled * 1e-9:.2f}-{cycles * future * 1e-9:.2f} s")
