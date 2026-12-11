# Cache test: fills, evictions, byte stores and accesses that cross a word
# t5 = check number; fail a0 = 0xBAD00000|t5, pass a0 = 0x600D
.macro CHK reg, val
    addi t5, t5, 1
    li   t6, \val
    bne  \reg, t6, fail
.endm
.text
_start:
    li   t5, 0
    li   a0, 0
    li   s0, 0x1000
    li   s1, 256            # words, more than L1 (16) and L2 (64) hold
    # write then read 256 words twice, so every word is evicted and read again
    li   t0, 0
1:  slli t1, t0, 2
    add  t1, t1, s0
    xori t2, t0, 0x55
    sw   t2, 0(t1)
    addi t0, t0, 1
    bne  t0, s1, 1b
    li   s2, 2
2:  li   t0, 0
3:  slli t1, t0, 2
    add  t1, t1, s0
    lw   t3, 0(t1)
    xori t2, t0, 0x55
    addi t5, x0, 1
    bne  t3, t2, fail
    addi t0, t0, 1
    bne  t0, s1, 3b
    addi s2, s2, -1
    bnez s2, 2b
    # 8 words in the same L1 set and the same L2 set
    li   t0, 0
    li   t2, 8
4:  slli t1, t0, 6
    add  t1, t1, s0
    sw   t0, 0(t1)
    lw   t3, 0(t1)
    addi t0, t0, 1
    bne  t0, t2, 4b
    lw   a1, 0(s0)
    CHK  a1, 0
    lw   a1, 448(s0)
    CHK  a1, 7
    # stores to a cached word update it
    li   t0, 0x11223344
    sw   t0, 0(s0)
    lw   a1, 0(s0)
    li   t0, 0xAA
    sb   t0, 1(s0)
    lw   a1, 0(s0)
    CHK  a1, 0x1122AA44
    lb   a1, 1(s0)
    CHK  a1, 0xFFFFFFAA
    li   t0, 0x8BCD
    sh   t0, 2(s0)
    lhu  a1, 2(s0)
    CHK  a1, 0x8BCD
    lh   a1, 2(s0)
    CHK  a1, 0xFFFF8BCD
    # a store across two cached words, read back aligned and unaligned
    sw   x0, 4(s0)
    lw   a1, 0(s0)
    lw   a2, 4(s0)
    li   t0, 0x55667788
    sw   t0, 2(s0)
    lw   a1, 0(s0)
    CHK  a1, 0x7788AA44
    lw   a1, 4(s0)
    CHK  a1, 0x00005566
    lw   a1, 2(s0)
    CHK  a1, 0x55667788
    lhu  a1, 3(s0)
    CHK  a1, 0x6677
    li   a0, 0x600D
done:
    j    done
fail:
    li   a0, 0xBAD00000
    or   a0, a0, t5
    j    done
