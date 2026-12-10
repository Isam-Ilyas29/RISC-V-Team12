# Self-checking RV32I test. t5 = check number; on failure a0 = 0xBAD00000|t5, on success a0 = 0x600D
.macro CHK reg, val
    addi t5, t5, 1
    li   t6, \val
    bne  \reg, t6, fail
.endm
.text
_start:
    li t5, 0
    li a0, 0
    # U-type
    lui  t0, 0x12345;        CHK t0, 0x12345000
    lui  t0, 0xFFFFF;        CHK t0, 0xFFFFF000
here: auipc t0, 0;           la t1, here;  bne t0, t1, fail
here2: auipc t0, 1;           la t1, here2; li t2, 0x1000; add t1, t1, t2; bne t0, t1, fail
    # I-type ALU
    li t1, -5
    addi t0, t1, 7;          CHK t0, 2
    slti t0, t1, -4;         CHK t0, 1
    slti t0, t1, -5;         CHK t0, 0
    slti t0, t1, 3;          CHK t0, 1
    sltiu t0, t1, 3;         CHK t0, 0
    sltiu t0, x0, 1;         CHK t0, 1        # seqz idiom
    sltiu t0, t1, -1;        CHK t0, 1        # 0xFFFFFFFB < 0xFFFFFFFF
    li t1, 0x0F0F
    xori t0, t1, 0x0FF;      CHK t0, 0x0FF0
    xori t0, t1, -1;         CHK t0, 0xFFFFF0F0
    ori  t0, t1, 0x0F0;      CHK t0, 0x0FFF
    ori  t0, t1, -2048;      CHK t0, 0xFFFFFF0F
    andi t0, t1, 0x0FF;      CHK t0, 0x000F
    andi t0, t1, -16;        CHK t0, 0x0F00
    li t1, 0x80000001
    slli t0, t1, 4;          CHK t0, 0x00000010
    srli t0, t1, 4;          CHK t0, 0x08000000
    srai t0, t1, 4;          CHK t0, 0xF8000000
    # R-type
    li t1, -7
    li t2, 3
    add t0, t1, t2;          CHK t0, -4
    sub t0, t1, t2;          CHK t0, -10
    sll t0, t2, t2;          CHK t0, 24
    slt t0, t1, t2;          CHK t0, 1
    slt t0, t2, t1;          CHK t0, 0
    sltu t0, t1, t2;         CHK t0, 0
    sltu t0, t2, t1;         CHK t0, 1
    xor t0, t1, t2;          CHK t0, -6
    srl t0, t1, t2;          CHK t0, 0x1FFFFFFF
    sra t0, t1, t2;          CHK t0, -1
    or  t0, t1, t2;          CHK t0, -5
    and t0, t1, t2;          CHK t0, 1
    # Loads / stores
    li s0, 0x100
    li t1, 0x8899AABB
    sw t1, 0(s0)
    lw t0, 0(s0);            CHK t0, 0x8899AABB
    lb t0, 0(s0);            CHK t0, 0xFFFFFFBB
    lbu t0, 0(s0);           CHK t0, 0xBB
    lh t0, 2(s0);            CHK t0, 0xFFFF8899
    lhu t0, 2(s0);           CHK t0, 0x8899
    li t1, 0x11
    sb t1, 1(s0)
    lw t0, 0(s0);            CHK t0, 0x889911BB
    li t1, 0x2233
    sh t1, 2(s0)
    lw t0, 0(s0);            CHK t0, 0x223311BB
    sw t1, -4(s0)
    lw t0, -4(s0);           CHK t0, 0x2233
    # Branches: taken and not-taken for each
    li t1, -1
    li t2, 1
    addi t5, t5, 1
    beq t1, t1, 1f;  j fail
1:  beq t1, t2, fail
    bne t1, t2, 1f;  j fail
1:  bne t1, t1, fail
    blt t1, t2, 1f;  j fail
1:  blt t2, t1, fail
    blt t1, t1, fail
    bge t2, t1, 1f;  j fail
1:  bge t1, t1, 1f;  j fail
1:  bge t1, t2, fail
    bltu t2, t1, 1f; j fail
1:  bltu t1, t2, fail
    bgeu t1, t2, 1f; j fail
1:  bgeu t2, t2, 1f; j fail
1:  bgeu t2, t1, fail
    # Backward branch loop
    li t0, 0
    li t1, 5
2:  addi t0, t0, 1
    blt t0, t1, 2b;          CHK t0, 5
    # Jumps
    jal ra, sub1
ret1: CHK a1, 42
    la t0, ret1
    bne ra, t0, fail
    la t1, sub2
    addi t5, t5, 1
jr_site: jalr s1, 5(t1)          # target sub2+5, bit0 cleared -> sub2+4
    j fail
sub1: li a1, 42
    ret
sub2: j fail
    la t0, jr_site
    addi t0, t0, 4
    bne s1, t0, fail
    # x0 must stay zero
    addi x0, x0, 5
    CHK x0, 0
    li a0, 0x600D
done: j done
fail:
    li a0, 0xBAD00000
    or a0, a0, t5
    j done
