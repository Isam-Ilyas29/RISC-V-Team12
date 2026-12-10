# Self-checking dual-issue hazard test. t5 = check number; fail a0 = 0xBAD00000|t5, pass a0 = 0x600D
.macro CHK reg, val
    addi t5, t5, 1
    li   t6, \val
    bne  \reg, t6, fail
.endm
.text
_start:
    li t5, 0
    li a0, 0
    li s0, 0x1000
    li t0, 0x11223344
    sw t0, 0(s0)
    li t0, -2
    sw t0, 4(s0)
    # load, then an ALU pair whose lane 1 reads the loaded register (bypass)
    lw a1, 0(s0)
    addi a2, x0, 5
    addi a3, a1, 1
    CHK a3, 0x11223345
    CHK a2, 5
    # load-use in lane 0 directly after the load
    lw a1, 4(s0)
    add a4, a1, a1
    CHK a4, -4
    # load paired with an ALU op that reads the load's base (allowed pair)
    lw a1, 0(s0)
    addi s1, s0, 4
    CHK s1, 0x1004
    CHK a1, 0x11223344
    # load followed by a write to the same register: younger wins
    lw a1, 0(s0)
    nop
    li a1, 7
    CHK a1, 7
    lw a1, 0(s0)
    li a1, 9
    CHK a1, 9
    # load then store of the loaded value, then reload
    lw a1, 0(s0)
    sw a1, 8(s0)
    lw a5, 8(s0)
    CHK a5, 0x11223344
    # load whose result is used as a branch operand next cycle
    lw a1, 4(s0)
    li t1, -2
    bne a1, t1, fail
    # dependent pair must split: second reads first's result
    li a1, 3
    addi a1, a1, 4
    addi a1, a1, 5
    CHK a1, 12
    # same destination pair must split
    li a2, 1
    li a2, 2
    CHK a2, 2
    # x0 destinations never change anything
    addi x0, x0, 5
    addi a3, x0, 1
    CHK a3, 1
    # lui in lane 1
    addi a4, x0, 1
    lui a5, 0xABCDE
    CHK a5, 0xABCDE000
    CHK a4, 1
    # forward branch taken: the paired ALU op must be cancelled
    li a1, 0
    beq x0, x0, 1f
    addi a1, a1, 1
    addi a1, a1, 2
1:  CHK a1, 0
    # forward branch not taken: paired op runs
    li a1, 0
    bne x0, x0, fail
    addi a1, a1, 1
    CHK a1, 1
    # backward branch: predicted taken, falls through on the last trip
    li a1, 0
    li a2, 5
2:  addi a1, a1, 3
    addi a2, a2, -1
    bnez a2, 2b
    addi a3, x0, 77
    CHK a1, 15
    CHK a3, 77
    # backward branch never taken (wrong guess every time)
    li a1, 0
    j 4f
3:  li a1, 99
    j fail
4:  bnez a1, 3b
    addi a1, a1, 1
    CHK a1, 1
    # jal: link value, and the instruction after is skipped
    li a1, 0
    jal ra, 5f
    li a1, 55
    j 6f
5:  addi a1, a1, 1
    addi a2, ra, 0
    ret
6:  CHK a1, 55
    # jalr with a paired ALU op after it (cancelled), link register used next
    la t0, 7f
    li a1, 0
    jalr s2, 0(t0)
    addi a1, a1, 1
7:  CHK a1, 0
    la t1, 7b
    addi t1, t1, -4
    bne s2, t1, fail
    # branch straight after a load-use: lane 1 op paired with a branch
    lw a1, 0(s0)
    beq a1, x0, fail
    addi a2, x0, 8
    CHK a2, 8
    # stores and loads of each width, misaligned word
    li t0, 0x8899aabb
    sw t0, 16(s0)
    sb t0, 21(s0)
    sh t0, 22(s0)
    lw a1, 20(s0)
    CHK a1, 0xaabbbb00
    lbu a1, 17(s0)
    CHK a1, 0xaa
    lb a1, 19(s0)
    CHK a1, 0xffffff88
    lhu a1, 18(s0)
    CHK a1, 0x8899
    lh a1, 22(s0)
    CHK a1, 0xffffaabb
    lw a1, 18(s0)
    CHK a1, 0xbb008899
    li a0, 0x600D
done: j done
fail:
    li a0, 0xBAD00000
    or a0, a0, t5
    j fail
