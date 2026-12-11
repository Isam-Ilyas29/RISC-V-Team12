# Caches

## Table of Contents

- [1. Overview](#1-overview)
- [2. Data Cache (L1)](#2-data-cache-l1)
- [3. L2 Cache](#3-l2-cache)
- [4. Pseudo-LRU Replacement](#4-pseudo-lru-replacement)
- [5. Instruction Cache](#5-instruction-cache)
- [6. Integration into the CPU](#6-integration-into-the-cpu)
- [7. Schematic](#7-schematic)
- [8. Testing & Verification](#8-testing--verification)
- [9. Mistakes and Fixes](#9-mistakes-and-fixes)
- [10. Limitations and Future Improvements](#10-limitations-and-future-improvements)
- [11. References](#11-references)

---

## 1. Overview

Our CPU has three caches. Data accesses go through an **L1** and an **L2** data cache, which are two instances of one module, `cache.sv`. Instruction fetches go through a separate, read-only **instruction cache**, `instruction_cache.sv`. All three are four-way set-associative and use a tree pseudo-LRU (PLRU) replacement policy.

On the PYNQ-Z1, adding L1 and L2 to the two-stage superscalar CPU raised the maximum clock from **34.5 MHz** to **43.5 MHz**. Miss and cross-word-load stalls added **4.8%** more cycles, but the benchmark took **17% less time** (2.75 s down to 2.29 s\*) ([FPGA Summary.md](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/f44cceb8d87aa8c3eadffb763fa21534ea5ef210/docs/FPGA%20Summary.md)). This is relative to that 34.5 MHz build. The uncached 50 MHz superscalar, which pairs more instructions, was still faster (1.652 s).

\* Calculated from the simulated cycle count and the maximum clock, not measured on the board.

| | L1 data | L2 data | Instruction cache |
|---|---|---|---|
| File | `cache.sv` | `cache.sv` (second instance) | `instruction_cache.sv` |
| Sets × ways | 4 × 4 | 16 × 4 | 4 × 4 |
| Line size | 1 word (4 B) | 1 word (4 B) | 4 words (16 B) |
| Data capacity | 64 B | 256 B | 256 B |
| Tag bits | 28 | 26 | 26 |
| Writes | Write-through, no write-allocate | Write-through, no write-allocate | Read-only |
| Replacement | 3-bit tree PLRU, fixed at 4 ways | Same | Tree PLRU, any power-of-two number of ways |

The work was split between four of us.

| Part | Author (git name) | Main commits |
|---|---|---|
| Base data cache, L2 interface and first CPU hookups | Arjun Dangui | [`0c277a8`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0c277a897642c32238bb388c538881ae65bea898), [`dd629a4`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/dd629a4441e391174ad290c63d3d3a1d0bdbf01f), [`239a6af`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/239a6af3cb532240ead21b01036ed9a703220bdf), [`809b085`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/809b085c48e0fbaf7d7edab7d3a5c2982d7d3b27), [`2453738`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/245373836658fb71121cdb1bb4f53e75a9aac3f9), [`596d4e9`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/596d4e923b5279db52415e0e66c7a07726292a51) |
| Data cache PLRU and `mem_access` gating | Phalgun Deevanapalli (P7D3) | [`8ed333f`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/8ed333f2984943551cc332685f0f0c972740a0cb) |
| Instruction cache with generic tree PLRU | Isam Ilyas | [`2881a80`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2881a80821dbe741ec3e9856f2a3a50bee5d86df) |
| Pipeline and superscalar integration, `rd_valid`, `flush`, miss stall, dual fetch | Yusen Wen (NXGYun) | [`f3d4605`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/f3d460560a8403f49b2f8b8f23ab2f9ec9f2a10b), [`2cc0cab`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2cc0cab82efab2b4ef5be87a4e60221c384895cb), [`354f34b`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/354f34b92b7b379b241e572741d2f49a8e892145) |

### Why did we need a cache?

Data memory is block RAM, and block RAM can only be read on a clock edge. In the branch-prediction superscalar that the cache was added to (`superscalar.sv` before [`2cc0cab`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2cc0cab82efab2b4ef5be87a4e60221c384895cb)), data memory was read on the falling edge so a load could finish in its own stage. That left only half a cycle to compute the address, and that build reached just 34.5 MHz. A cache in front of the block RAM answers hits combinationally, so the block RAM could go back to the rising edge. This works because the caches are small enough (64 B and 256 B of data) to be built from flip-flops and LUTs, which can be read combinationally. Only a miss now waits a cycle for it.

### Why set-associative and write-through?

A direct-mapped cache of the same size would thrash when two hot addresses share an index. Four ways let four lines with the same index live together. Write-through means a line is never dirty, so an eviction never has to write anything back, and memory always holds the latest value. The cost is that every store still goes to memory [1, Ch. 8]. Phalgun's statement gives the same reasoning: "there was no need to keep track of dirty words on replacement" ([Phalgun_Deepanavalli.md §6.3](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/f44cceb8d87aa8c3eadffb763fa21534ea5ef210/docs/Phalgun_Deepanavalli.md)).

---

## 2. Data Cache (L1)

*Designed by Arjun Dangui. Replacement policy by Phalgun Deevanapalli (section 4). `rd_valid` and `flush` added by Yusen Wen.*

Unless stated otherwise, code links in sections 2 and 3 point to commit [`2cc0cab`](https://github.com/Isam-Ilyas29/RISC-V-Team12/tree/2cc0cab82efab2b4ef5be87a4e60221c384895cb). `rtl/cache.sv` has not changed since, so this is also the version on `main`.

### 2.1 Parameters and address split

| Parameter | Default | Meaning |
|---|---|---|
| `BYTE_OFFSET` | 2 | Byte within the word |
| `SET_LENGTH` | 2 | Index bits, so 4 sets |
| `TAG_LENGTH` | 28 | `ADDR_WIDTH − SET_LENGTH − BYTE_OFFSET` |
| `ADDR_WIDTH`, `DATA_WIDTH` | 32, 32 | |
| `WAYS` | 4 | Fixed at 4 by the PLRU (section 4) |

A line holds a single 32-bit word, so there is no word offset. For L1 the address splits into tag `a[31:4]`, index `a[3:2]` and byte offset `a[1:0]`.

```verilog
assign tag      = a[ADDR_WIDTH-1 : BYTE_OFFSET + SET_LENGTH];
assign index    = a[BYTE_OFFSET + SET_LENGTH-1 : BYTE_OFFSET];
assign b_offset = a[BYTE_OFFSET-1 : 0];
assign D_access = mem_access && (we || !hit);
```

*From [cache.sv L54–57](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2cc0cab82efab2b4ef5be87a4e60221c384895cb/rtl/cache.sv#L54-L57).*

### 2.2 Storage and hit detection

Each set has a `WAYS`-bit `valid` vector. Each way stores `{tag, data}` packed into one `TAG_LENGTH + 32`-bit entry, `cache[set][way]`. There are no dirty bits, because the cache is write-through. A combinational loop compares the tag of every valid way in the set and produces `hit` and `hit_match`. The way being used is `current_way = hit ? hit_match : replace`, where `replace` is the PLRU victim.

### 2.3 Loads

On a hit, the word comes straight from the cache in the same cycle. On a miss, the cache asks the level below for the **whole aligned word**, so it can fill the line, and does the byte or halfword selection itself:

```verilog
if (we) begin
    D_a         = a;                // stores: exact address and funct3 (write-through)
    D_data_ctrl = data_ctrl;
end else begin
    D_a         = {a[ADDR_WIDTH-1:BYTE_OFFSET], {BYTE_OFFSET{1'b0}}};  // loads: whole aligned word
    D_data_ctrl = 3'b010;           // so a miss can fill the cache
end
```

*From [cache.sv L101–107](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2cc0cab82efab2b4ef5be87a4e60221c384895cb/rtl/cache.sv#L101-L107).*

`word = hit ? cached data : rd`, and `data_out` then applies `lb`, `lh`, `lbu`, `lhu` or `lw` using `b_offset`. On a miss the line `{tag, rd}` is written into the victim way at the next clock edge, once `rd_valid` says the data below is ready.

### 2.4 Stores

Stores are write-through with no write-allocate. Every store is passed down with its original byte address and `funct3`, so memory does the partial write itself (`D_we = mem_access && we`). If the store also hits, the cached copy is updated in place:

| Store | Cached bits written |
|---|---|
| `sb` | `[8*b_offset +: 8]` |
| `sh` | `[8*b_offset +: 16]` |
| `sw` | whole word |

*From [cache.sv L137–156](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2cc0cab82efab2b4ef5be87a4e60221c384895cb/rtl/cache.sv#L137-L156).* A store miss does not allocate a line and does not touch the PLRU.

### 2.5 Control inputs

| Input | Added in | Purpose |
|---|---|---|
| `mem_access` | [`8ed333f`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/8ed333f2984943551cc332685f0f0c972740a0cb) (Phalgun), adopted by Arjun in [`4157ddc`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4157ddc793bab525af59417f51f2946559eb9c4a) | Only real loads and stores may change state |
| `rd_valid` | [`2cc0cab`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2cc0cab82efab2b4ef5be87a4e60221c384895cb) (Yusen) | Fill and PLRU update only once the level below has returned the data |
| `flush` | [`2cc0cab`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2cc0cab82efab2b4ef5be87a4e60221c384895cb) (Yusen) | Clear every valid bit (asserted during a store that crosses a word) |

---

## 3. L2 Cache

*L2 interface and first L1→L2 chain by Arjun Dangui.*

There is no separate L2 file. L2 is a second instance of the same module with more sets:

```verilog
cache #(.SET_LENGTH(4), .TAG_LENGTH(26)) l_two ( ... );
```

*From [top.sv L253](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/354f34b92b7b379b241e572741d2f49a8e892145/rtl/top.sv#L253).*

That gives 16 sets × 4 ways × 1 word = 256 B, with tag `a[31:6]` and index `a[5:2]`. The one change needed to chain caches was the `D_access` output (section 2.1), added by Arjun in [`239a6af`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/239a6af3cb532240ead21b01036ed9a703220bdf) and [`e336769`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/e336769ad80ed207b51731f88cfa8ca50b3b5cb1). It is high on every store (write-through) and on every load miss. L1's `D_*` outputs drive L2's inputs, L1's `D_access` drives L2's `mem_access`, and L2's `data_out` drives L1's `rd`. Arjun first wired this chain into the single-cycle `top.sv` in [`809b085`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/809b085c48e0fbaf7d7edab7d3a5c2982d7d3b27) ([top.sv L119–149](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/809b085c48e0fbaf7d7edab7d3a5c2982d7d3b27/rtl/top.sv#L119-L149)).

| Access | L1 | L2 | Memory |
|---|---|---|---|
| Load, L1 hit | Returns word | Not accessed (its PLRU does not see the hit) | Not accessed |
| Load, L1 miss, L2 hit | Fills from L2 | Returns word, updates PLRU | Not accessed |
| Load, both miss | Fills | Fills | Returns aligned word |
| Store | Updated if hit | Updated if hit | Always written |

Because L2 is always sent an aligned `lw` on a load, only L1 ever does the byte or halfword extraction. Neither level invalidates the other: an L2 eviction does not remove the line from L1. The two levels can therefore hold different sets of lines. They still agree with memory, because every store writes through every level that holds the word.

---

## 4. Pseudo-LRU Replacement

*Designed by Phalgun Deevanapalli (git author P7D3), replacing Arjun's age-counter LRU.*

### 4.1 From true LRU to PLRU

Arjun's first cache ([`0c277a8`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0c277a897642c32238bb388c538881ae65bea898)) used true LRU with an age counter per way. On each access, every way younger than the one used was aged by one, and the used way was reset to 0:

```verilog
if (hit || !we) begin
    for (int i = 0; i < WAYS; i++)
        if (age[index][i] < age[index][current_way])
            age[index][i] <= age[index][i] + 1'b1;
    age[index][current_way] <= '0;
end
```

*From [cache.sv L136–141 @ 0c277a8](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/0c277a897642c32238bb388c538881ae65bea898/rtl/cache.sv#L136-L141).*

This needs a counter per way and a comparison against every other way on each access. A tree PLRU approximates LRU with far fewer bits [2, App. B]. Phalgun wrote a standalone cache model with a tree PLRU instead ([`8ed333f`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/8ed333f2984943551cc332685f0f0c972740a0cb), 29 Nov). It needs only 3 bits per set and writes 2 of them per access. Two days later Arjun put the same PLRU code into his own `cache.sv` ([`4157ddc`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4157ddc793bab525af59417f51f2946559eb9c4a), "This is with PLRU, confirmed to work with TB"). In [`239a6af`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/239a6af3cb532240ead21b01036ed9a703220bdf) Arjun's packed `{tag, data}` layout replaced Phalgun's separate `tags`/`words` arrays on the main line, keeping Phalgun's PLRU. On 10 Dec Arjun re-added the file unchanged in [`596d4e9`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/596d4e923b5279db52415e0e66c7a07726292a51), so `git blame` on `main` shows Arjun (or NXGYun for the `rd_valid` lines), but the PLRU logic first appears in Phalgun's commit.

### 4.2 How it works

Each set has three bits. Each bit points towards the next victim (0 = left, 1 = right):

```verilog
typedef struct packed {
    logic root;        // pair {0,1} or pair {2,3}
    logic left_pair;   // way 0 or way 1
    logic right_pair;  // way 2 or way 3
} tree_t;
```

*From [cache.sv L28–35 @ 8ed333f](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/8ed333f2984943551cc332685f0f0c972740a0cb/rtl/cache.sv#L28-L35) (comments added here).*

Empty ways are always used first. Only when all four are valid is the tree followed:

```verilog
if      (!valid[index][0]) replace = 0;
else if (!valid[index][1]) replace = 1;
else if (!valid[index][2]) replace = 2;
else if (!valid[index][3]) replace = 3;
else if (plru[index].root) replace = {1'b1, plru[index].right_pair};
else                      replace = {1'b0, plru[index].left_pair};
```

*From [cache.sv L69–76 @ 8ed333f](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/8ed333f2984943551cc332685f0f0c972740a0cb/rtl/cache.sv#L69-L76).*

After a hit or a fill, the root and the bit of the pair just used are set to point away from that way. The other pair's bit is left alone:

```verilog
if (mem_access && (hit || !we)) begin
    plru[index].root <= ~current_way[1];
    if (current_way[1]) plru[index].right_pair <= ~current_way[0];
    else                plru[index].left_pair  <= ~current_way[0];
end
```

*From [cache.sv L119–126 @ 8ed333f](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/8ed333f2984943551cc332685f0f0c972740a0cb/rtl/cache.sv#L119-L126).* On `main` the condition is `mem_access && (hit || (!we && rd_valid))`, added by Yusen so the tree only moves once the fill data has arrived ([cache.sv L163](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2cc0cab82efab2b4ef5be87a4e60221c384895cb/rtl/cache.sv#L163)).

### 4.3 Worked example

Phalgun's statement uses the access order `0, 1, 2, 3, 0` on a full set. The table runs the same order from an empty set with all bits 0, following the update rule above. The last two rows, and the victim, are the same either way.

| Access | root | left_pair | right_pair | Way PLRU would evict next |
|---|---|---|---|---|
| start | 0 | 0 | 0 | (empty ways first) |
| 0 (fill) | 1 | 1 | 0 | (empty ways first) |
| 1 (fill) | 1 | 0 | 0 | (empty ways first) |
| 2 (fill) | 0 | 0 | 1 | (empty way 3 first) |
| 3 (fill) | 0 | 0 | 0 | 0 |
| 0 (hit) | 1 | 1 | 0 | **2** |

True LRU would evict way 1, which was used longest ago. PLRU evicts way 2: the last access to way 0 turned the root towards pair {2,3}, and within that pair way 2 is older. This is the approximation PLRU makes in return for 3 bits instead of four counters. Phalgun notes that the miss counts of the two policies would need to be compared on the same program before drawing conclusions, and we never did this, so we cannot say how much it costs in practice ([Phalgun_Deepanavalli.md §6.2](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/f44cceb8d87aa8c3eadffb763fa21534ea5ef210/docs/Phalgun_Deepanavalli.md)).

Because the struct and the priority chain are written out for exactly four ways, an `initial` block stops elaboration with `$fatal` unless `WAYS == 4`, `DATA_WIDTH == 32`, `BYTE_OFFSET == 2` and the tag width matches ([cache.sv L46–49 @ 8ed333f](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/8ed333f2984943551cc332685f0f0c972740a0cb/rtl/cache.sv#L46-L49)).

---

## 5. Instruction Cache

*Designed by Isam Ilyas in [`2881a80`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2881a80821dbe741ec3e9856f2a3a50bee5d86df), merged through PR #10 ([`e646d3a`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/e646d3aa6147b6fa3cc14d45c5d53cf65d38a286)). Dual-fetch outputs added by Yusen Wen in [`354f34b`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/354f34b92b7b379b241e572741d2f49a8e892145).*

Code links in this section point to [`2881a80`](https://github.com/Isam-Ilyas29/RISC-V-Team12/tree/2881a80821dbe741ec3e9856f2a3a50bee5d86df) unless stated otherwise. Isam's own write-up is in [Isam_Ilyas.md §5](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/f44cceb8d87aa8c3eadffb763fa21534ea5ef210/docs/Isam_Ilyas.md).

### 5.1 How it differs from the data cache

| | Data cache | Instruction cache |
|---|---|---|
| Writes | Write-through stores | None (read-only) |
| Line | 1 word | 4 words, filled at once |
| Miss cost | 1 cycle (L2 miss, superscalar) | 2 stall cycles |
| PLRU | Unrolled for 4 ways | Generic functions for any `WAYS` |
| Reset | Valid bits cleared in an `initial` block only (no reset input) | Synchronous reset of valid bits and trees |

Instructions are read in order, so a 4-word line lets one miss bring in the next three instructions. Instruction memory gained a `rd_block` output that returns all four words of a line, so a line is filled in a single write ([instr_mem.sv L35–42](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2881a80821dbe741ec3e9856f2a3a50bee5d86df/rtl/instr_mem.sv#L35-L42)).

### 5.2 Parameters and storage

With `SET_LENGTH = 2`, `BLOCK_OFFSET_LENGTH = 2`, `BYTE_OFFSET_LENGTH = 2` and `WAYS = 4`, the address splits into tag `addr[31:6]`, set `addr[5:4]`, word `addr[3:2]` and byte `addr[1:0]` (unused, since instructions are word-aligned). Each line is a packed struct `{valid, tag, data[4]}` ([instruction_cache.sv L32–44](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2881a80821dbe741ec3e9856f2a3a50bee5d86df/rtl/instruction_cache.sv#L32-L44)).

### 5.3 Tree PLRU as an array

The tree for each set is a `WAYS`-bit vector used like a heap: node 1 is the root and node `n` has children `2n` and `2n + 1`. The leaves `WAYS … 2·WAYS − 1` are the ways. Isam's statement says Claude suggested this array form in place of his first idea, a recursive struct ([Isam_Ilyas.md §9](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/f44cceb8d87aa8c3eadffb763fa21534ea5ef210/docs/Isam_Ilyas.md#9-ai-usage-declaration)).

```verilog
function automatic logic [WAY_BITS-1:0] plru_get_victim(input logic [WAYS-1:0] tree);
    int node = 1;  // Root
    while (node < WAYS) node = 2 * node + tree[node];  // 0 -> left, 1 -> right
    return node - WAYS;
endfunction

function automatic logic [WAYS-1:0] plru_update(input logic [WAYS-1:0] tree, input logic [WAY_BITS-1:0] way);
    int node = WAYS + way;
    while (node > 1) begin tree[node/2] = ~node[0]; node = node / 2; end
    return tree;
endfunction
```

*Condensed from [instruction_cache.sv L63–87](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2881a80821dbe741ec3e9856f2a3a50bee5d86df/rtl/instruction_cache.sv#L63-L87).*

Both loops run `log2(WAYS)` times, so they unroll in synthesis. For 4 ways this does exactly what Phalgun's unrolled version does, but it also works for 2, 8 or 16 ways. As in the data cache, the lowest-numbered invalid way is chosen before the tree (here with a `for` loop, [L91–97](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2881a80821dbe741ec3e9856f2a3a50bee5d86df/rtl/instruction_cache.sv#L91-L97)), and every hit and every fill updates the tree.

### 5.4 Miss timing

```verilog
memory_ready <= !hit && !memory_ready;
if (memory_ready && !hit) begin  // Update victim
    cache[set][victim] <= {1'b1, tag, rd};
    plru[set] <= plru_update(plru[set], victim);
end else if (hit) begin  // Update PLRU
    plru[set] <= plru_update(plru[set], hit_way);
end
```

*From [instruction_cache.sv L110–117](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2881a80821dbe741ec3e9856f2a3a50bee5d86df/rtl/instruction_cache.sv#L110-L117).*

| Cycle | `hit` | `memory_ready` | `stall` | What happens |
|---|---|---|---|---|
| 1 | 0 | 0 | 1 | Miss. `a` = start of the line goes to instruction memory |
| 2 | 0 | 1 | 1 | Line written into the victim way, tree updated |
| 3 | 1 | 0 | 0 | Hit, instruction returned |

Instruction memory is combinational, so the waiting cycle models memory latency rather than being needed by the current memory. This is our reading of the RTL; the testbench comment says "1 cycle waiting for memory, 1 cycle to fill".

### 5.5 Pipeline integration (single-issue)

Isam added an `ICacheStall` input to the hazard unit:

```verilog
assign StallF  = lwStall | (ICacheStall & ~PCSrcE);
assign FlushD  = PCSrcE | (ICacheStall & ~lwStall);
```

*From [hazard_unit.sv L39–45](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2881a80821dbe741ec3e9856f2a3a50bee5d86df/rtl/hazard_unit.sv#L39-L45).* During a miss the PC holds and a bubble goes into Decode. A taken branch in Execute wins over the miss, and a load-use stall wins over the bubble.

---

## 6. Integration into the CPU

*Integration fixes and final design by Yusen Wen (NXGYun), after Arjun's first pipelined hookup.*

### 6.1 Pipelined CPU

Arjun added L1 and L2 to the five-stage pipelined `top.sv` in [`2453738`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/245373836658fb71121cdb1bb4f53e75a9aac3f9). Loads did not work correctly. Yusen fixed it in [`f3d4605`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/f3d460560a8403f49b2f8b8f23ab2f9ec9f2a10b) (section 9). After that fix data memory was read on the falling edge, so a miss returned within the Memory stage and no stall was needed. The pipelined results in the FPGA summary were measured **without** the cache.

### 6.2 Two-stage superscalar with cache

In [`2cc0cab`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2cc0cab82efab2b4ef5be87a4e60221c384895cb) Yusen put L1 and L2 in front of a **rising-edge** block RAM in Phalgun's two-stage superscalar. This is the version measured on the board (section 1). It added `rd_valid`, a one-cycle `mem_stall` and the cross-word bypass (section 6.3).

### 6.3 Final five-stage dual-issue CPU

[`354f34b`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/354f34b92b7b379b241e572741d2f49a8e892145) combines everything into the `top.sv` on `main`: Isam's instruction cache, L1 and L2. Cache stalls are handled in `top.sv`, not in the hazard unit. Isam's `hazard_unit.sv` was deleted and `hazard_unit_dual.sv` has no cache inputs.

```verilog
assign crosses_word = (lane0_m.data_ctrl[1:0] == 2 && address_m[1:0] != 0) ||
                      (lane0_m.data_ctrl[1:0] == 1 && address_m[1:0] == 3);
assign cache_access = (store_enable || load_enable) && memory_selected && !crosses_word;
assign flush        = store_enable && memory_selected && crosses_word;
...
assign mem_stall = load_enable && memory_selected && (miss_access || crosses_word) && !memory_ready;
always_ff @(posedge clk) memory_ready <= mem_stall;
```

*From [top.sv L226–273 @ 354f34b](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/354f34b92b7b379b241e572741d2f49a8e892145/rtl/top.sv#L226-L273).* L1 gets `rd_valid = !mem_stall` and L2 gets `rd_valid = memory_ready`.

| Access | What happens | Extra cycles |
|---|---|---|
| Load, L1 hit | Word from L1 | 0 |
| Load, L1 miss, L2 hit | L1 fills from L2 in the same cycle | 0 |
| Load, both miss | Cycle 1: every stage holds, block RAM reads. Cycle 2: both caches fill, load completes | 1 |
| Load across two words | Skips both caches, read from block RAM | 1 |
| Store | Written to block RAM, cached copies updated on a hit | 0 |
| Store across two words | Skips the caches and flushes L1 and L2 | 0 |
| Memory-mapped I/O | Never cached | – |

For the instruction cache, Yusen added a second output so two instructions can be fetched per cycle when both sit in the same line:

```verilog
assign out_next   = cache[set][hit_way].data[block_offset + 1'b1];
assign next_valid = hit && !(&block_offset);
```

*From [instruction_cache.sv L64–65 @ 354f34b](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/354f34b92b7b379b241e572741d2f49a8e892145/rtl/instruction_cache.sv#L64-L65).* On an instruction cache miss the PC holds (`if (icache_stall) next_pc_f = pc_f;`) and Decode receives empty slots (`valid0_d <= !icache_stall`), so older instructions keep moving ([top.sv L55–100](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/354f34b92b7b379b241e572741d2f49a8e892145/rtl/top.sv#L55-L100)). This CPU has only been tested in simulation. Its FPGA timing has not been measured.

---

## 7. Schematic

Solid arrows show addresses and data on the load path. Dotted arrows show the store path: every store is written through to data memory, and a store hit also updates L1 and L2. The coral path is the slowest path in the failing 50 MHz build of the two-stage superscalar with cache ([`2cc0cab`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2cc0cab82efab2b4ef5be87a4e60221c384895cb), WNS −1.527 ns), which did not have the instruction cache. It ran from the lane 0 registers "through the ALU and both cache lookups", and back through L1 to the registers. The stall (`mem_stall`, `icache_stall`) and `flush` signals are left out to keep the diagram readable (section 6.3 lists them).

```mermaid
flowchart LR
    PC[PC] --> IC[Instruction cache<br/>4 sets x 4 ways x 4 words]
    IC -- miss: line address --> IMEM[Instruction memory<br/>rd_block]
    IMEM -- 4-word line --> IC
    IC --> DEC[Decode]
    ALU[ALU address] --> L1[L1 data cache<br/>4 sets x 4 ways]
    L1 -- miss: aligned lw --> L2[L2 data cache<br/>16 sets x 4 ways]
    L2 -- miss --> DMEM[Data memory<br/>rising-edge block RAM]
    DMEM --> L2
    L2 --> L1
    L1 --> WB[Writeback]
    ALU -. store .-> DMEM
    ALU -. store .-> L1
    L1 -. store hit .-> L2

    classDef crit fill:#FAECE7,stroke:#D85A30,stroke-width:2px,color:#4A1B0C
    class ALU,L1,L2,WB crit
    linkStyle 4,5,8,9 stroke:#D85A30,stroke-width:3px
```

---

## 8. Testing & Verification

### 8.1 Testbenches

| Test | Author | What it checks |
|---|---|---|
| `instruction_cache_tb.cpp` `MissThenHit` | Isam | `stall` is 1, 1, then 0, and the right word comes out |
| `WholeLine` | Isam | After one miss at `0x100`, `0x104`–`0x10C` all hit |
| `FourWays` | Isam | Four lines with the same set index all fit |
| `PlruEvicts` | Isam | A fifth line in set 0 evicts `0x000` but keeps `0x0C0` (fill order 0-3, so PLRU and true LRU agree here; no test covers a case where they differ) |
| `cache.S` via `TEST_F(Superscalar, Cache)` | Yusen | Fills, evictions, byte stores and cross-word accesses |
| `cache.S` via `Cache` and `ResetRestarts` in `top-superscalar_tb.cpp` | Yusen | Same program on the final five-stage CPU, and after a reset mid-run |

The instruction cache testbench uses a fake memory that returns each word's own address, so a correct fetch always gives `out == addr` ([instruction_cache_tb.cpp L29–89](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2881a80821dbe741ec3e9856f2a3a50bee5d86df/tb/tests/instruction_cache_tb.cpp#L29-L89)).

`tb/asm/cache.S` ([`2cc0cab`](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2cc0cab82efab2b4ef5be87a4e60221c384895cb/tb/asm/cache.S)) writes 256 words once and then reads them all back twice, "more than L1 (16) and L2 (64) hold", so every word is evicted and read again. It also puts several words into the same L1 and L2 set to force PLRU evictions, and checks `sb`, `sh`, `lb`, `lh`, `lhu` and cross-word `sw`, `lw` and `lhu`. It sets `a0 = 0x600D` on a pass and `0xBAD00000 | check` on a failure.

There is no unit testbench for `cache.sv` on any branch. Arjun did not write a dedicated one: he checked his cache by running it inside the CPU under existing testbenches written for other parts of the design, which still passed with the cache in place. That is what "confirmed to work with TB" in [`4157ddc`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4157ddc793bab525af59417f51f2946559eb9c4a) refers to. It showed the cache did not break normal loads and stores, but it did not target hits, misses or evictions directly; `cache.S` (above) was the first test to do that.

### 8.2 Results

| Result | Value |
|---|---|
| Superscalar with cache, testbenches | 16/16 pass |
| Random load/store programs against a software model | 400/400 match (per FPGA Summary) |
| Benchmark cycles, no cache → cache | 94,981,340 → 99,520,167 (+4.8%, misses and cross-word loads) |
| Maximum clock, no cache → cache | 34.5 MHz → 43.5 MHz (WNS +0.134 ns) |
| Benchmark time | 2.75 s\* → 2.29 s\* (−17%) |
| Cycles issuing two instructions | 8.2% (24.8% for the separate 50 MHz uncached 'Superscalar' design, which can pair any instruction with an ALU instruction; FPGA Summary gives no pairing rate for the 34.5 MHz pre-cache build) |

\* Not measured on the board (see section 1). Source: [FPGA Summary.md](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/f44cceb8d87aa8c3eadffb763fa21534ea5ef210/docs/FPGA%20Summary.md). FPGA Summary reports that it needs 32% fewer cycles than the pipelined CPU, but its slower clock makes it about 4% slower overall than the pipeline (2.29 s vs 2.194 s). It is also about 39% slower than the separate 'Superscalar' design (1.652 s), mainly because it only pairs two ALU instructions.

We never measured hit or miss rates.

---

## 9. Mistakes and Fixes

| Problem | Fix | Commit |
|---|---|---|
| The first cache could not compile: the data array had `SET_LENGTH` (2) sets instead of `2**SET_LENGTH`, the LRU array was declared as `time` but used as `age`, `hit_way` and `byte_off` were never declared, and `<=` appeared inside `always_comb`; the valid bits were never initialised; the inner `for` in the `initial` block had no `begin`/`end`; and the way indices were one bit too wide (`[$clog2(WAYS):0]`) | Arjun fixed the declarations, sizes and names | [`0c277a8`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/0c277a897642c32238bb388c538881ae65bea898) → [`dd629a4`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/dd629a4441e391174ad290c63d3d3a1d0bdbf01f) |
| The fill was nested under `if (we)` with no `begin`/`end`, so loads never allocated and the fill line ran on every store. Store hits also wrote the cache without a way index | Fill moved to load misses; stores index `[hit_match]` | [`dd629a4`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/dd629a4441e391174ad290c63d3d3a1d0bdbf01f) |
| Nothing told the cache whether the instruction was really a load, so it filled from whatever address the ALU produced | `mem_access` input from Phalgun's model, wired as `(mem_write \|\| result_src == 3'b001) && !rst && !trigger_address` | [`8ed333f`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/8ed333f2984943551cc332685f0f0c972740a0cb), [`4157ddc`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/4157ddc793bab525af59417f51f2946559eb9c4a), [`6b358c3`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/6b358c3fe3b37cbaa7d47bd8b7e4a2ec9c3b494f) |
| In the pipelined top, `mem_access` used the single-cycle names `mem_write`/`result_src`, which "looked correct, but they were not connected to anything" | Use `mem_write_m`/`result_src_m` | [`2453738`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/245373836658fb71121cdb1bb4f53e75a9aac3f9) → [`f3d4605`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/f3d460560a8403f49b2f8b8f23ab2f9ec9f2a10b) |
| Rising-edge block RAM returned miss data a cycle after the cache needed it, and the cache output was not held into Writeback | Data memory on the falling edge; `memory_data_m` registered into `memory_data_w` | [`f3d4605`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/f3d460560a8403f49b2f8b8f23ab2f9ec9f2a10b) |
| Falling-edge data memory capped the clock (section 1) | Cache in front of a rising-edge block RAM, `rd_valid` so a miss only fills once data is ready, one-cycle `mem_stall` | [`2cc0cab`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2cc0cab82efab2b4ef5be87a4e60221c384895cb) |
| A one-word line cannot hold an access that crosses a word, and such a store would leave a stale cached word | Cross-word accesses skip the caches; a cross-word store flushes L1 and L2 (Yusen calls this "a blunt solution") | [`2cc0cab`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2cc0cab82efab2b4ef5be87a4e60221c384895cb) |
| The instruction cache changed how long the F1 program takes, breaking an exact timing check | Check relaxed to ±16 cycles: "Cache misses add a few cycles" | [`2881a80`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2881a80821dbe741ec3e9856f2a3a50bee5d86df) |

Two problems were never fixed as such:

- **Double driver on `FlushD`.** [`2881a80`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/2881a80821dbe741ec3e9856f2a3a50bee5d86df) kept the old `assign FlushD = PCSrcE;` next to the new line ([hazard_unit.sv L44–45](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2881a80821dbe741ec3e9856f2a3a50bee5d86df/rtl/hazard_unit.sv#L44-L45)). The file was later deleted in [`354f34b`](https://github.com/Isam-Ilyas29/RISC-V-Team12/commit/354f34b92b7b379b241e572741d2f49a8e892145), so the problem went away with it. Our test script builds with `-Wno-fatal`, which may be why it was not caught.
- **Dead code.** The `age` array from the true-LRU version is still declared and initialised in `cache.sv` on `main` but never read ([cache.sv L41](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/2cc0cab82efab2b4ef5be87a4e60221c384895cb/rtl/cache.sv#L41)). A redundant nested `if (hit)` inside `if (mem_access && we && hit)` is also left over. Neither changes behaviour.

---

## 10. Limitations and Future Improvements

- **One word per data line.** The data caches get no benefit from spatial locality. Yusen's statement lists longer data cache lines as future work. Longer lines would also let us handle most cross-word accesses in the cache. Today a cross-word store clears every valid bit in both caches, which is simple but throws away good data; invalidating only the two affected words would be enough.
- **Data cache PLRU fixed at 4 ways.** Isam's heap-indexed functions work for any power-of-two number of ways and could replace the unrolled version.
- **No inclusion policy.** L1 and L2 never invalidate each other. This is safe while every store writes through, but would need rethinking for a write-back cache.
- **No reset for the data caches.** L1 and L2 keep their contents across `rst`. This is safe only because data memory is not reset either.
- **Write-through only.** Every store still goes to memory. A write-back L2 with dirty bits would cut memory traffic.
- **No measurements of hit rate or PLRU versus LRU.** We should count hits and misses in the testbench before choosing sizes or policies.
- **Final CPU not timed on the FPGA.** The combined CPU with the instruction cache, L1 and L2 has only run in simulation.

---

## 11. References

1. S. L. Harris and D. Harris, *Digital Design and Computer Architecture: RISC-V Edition*, Morgan Kaufmann, 2021. Chapter 8 (memory systems and caches).
2. J. L. Hennessy and D. A. Patterson, *Computer Architecture: A Quantitative Approach*, Morgan Kaufmann. Appendix B and Chapter 2 (memory hierarchy design).
