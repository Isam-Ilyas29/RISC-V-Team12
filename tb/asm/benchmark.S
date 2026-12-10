# Benchmark using all 37 RV32I instructions
# Each pass: fill, sort, check, checksum, multiply, jump table
# Waits for the trigger, a0 = passes done, 0xFFFF when finished, 0x555x on error

.ifndef PASSES
.equ PASSES, 2257           # number of passes
.endif
.equ N, 128                 # numbers sorted each pass
.equ EXPECTED, 0x4252697d   # result of one pass
.equ ARRAY, 0x1000          # N words
.equ HALVES, 0x2000         # N halfwords
.equ BYTES, 0x3000          # N bytes

.text
main:
    li   a0, 0
    lui  s8, 0x20           # s8 = 0x20000, the trigger button
wait_press:
    lbu  t0, 0(s8)
    beq  t0, zero, wait_press

    li   s0, PASSES         # passes left
    li   s1, 0              # passes done
pass:
    la   t0, fill
    jalr ra, 0(t0)          # call through a pointer
    jal  ra, sort
    jal  ra, check_sorted
    jal  ra, checksum
    jal  ra, products
    jal  ra, dispatch

    # Combine the pass results and compare with the expected value.
    xor  t0, s4, s5
    add  t0, t0, s6
    sub  t0, t0, s7
    li   t1, EXPECTED
    li   a1, 6
    bne  t0, t1, fail

    addi s1, s1, 1
    addi a0, s1, 0          # show progress on the LEDs
    addi s0, s0, -1
    bne  s0, zero, pass

    li   a0, 0xFFFF         # finished, all correct
done:
    j    done

fail:                       # a1 = stage that failed
    li   a0, 0x5550
    or   a0, a0, a1
    j    done


# 1. Fill: xorshift32 from a fixed seed.
#    word i = x, halfword i = low 16 bits of x >> 8 (arithmetic), byte i = its low 8 bits
fill:
    li   t0, 0x2545F491     # seed
    li   t1, ARRAY
    li   t2, HALVES
    li   t3, BYTES
    li   t4, N
fill_loop:
    slli t5, t0, 13
    xor  t0, t0, t5
    srli t5, t0, 17
    xor  t0, t0, t5
    slli t5, t0, 5
    xor  t0, t0, t5
    sw   t0, 0(t1)
    srai t5, t0, 8
    sh   t5, 0(t2)
    sb   t5, 0(t3)
    addi t1, t1, 4
    addi t2, t2, 2
    addi t3, t3, 1
    addi t4, t4, -1
    bne  t4, zero, fill_loop
    ret


# 2. Insertion sort, ascending, signed.
sort:
    li   t0, ARRAY          # &a[0]
    li   t1, 4              # byte offset of a[i], starting at i = 1
    li   t6, N*4
sort_outer:
    add  t2, t0, t1         # &a[i]
    lw   t3, 0(t2)          # key = a[i]
    addi t4, t2, -4         # p = &a[i-1]
sort_inner:
    blt  t4, t0, sort_place # ran off the start of the array
    lw   t5, 0(t4)
    bge  t3, t5, sort_place # key >= a[j]: found its place
    sw   t5, 4(t4)          # move a[j] up one
    addi t4, t4, -4
    j    sort_inner
sort_place:
    sw   t3, 4(t4)
    addi t1, t1, 4
    blt  t1, t6, sort_outer
    ret


# 3. Check the words are in order.
check_sorted:
    li   t0, ARRAY
    li   t1, N-1
cs_loop:
    lw   t2, 0(t0)
    lw   t3, 4(t0)
    blt  t3, t2, cs_fail
    addi t0, t0, 4
    addi t1, t1, -1
    bne  t1, zero, cs_loop
    ret
cs_fail:
    li   a1, 2
    j    fail


# 4. Checksum over the halfwords and bytes.
#    s4 = mixed value, s7 = sum of comparison results and masks
checksum:
    li   s4, 0
    li   s7, 0
    li   t0, HALVES
    li   t1, BYTES
    li   t2, N
ck_loop:
    lh   t3, 0(t0)          # signed halfword
    lhu  t4, 0(t0)          # same halfword, unsigned
    lb   t5, 0(t1)          # signed byte
    lbu  t6, 0(t1)          # same byte, unsigned
    andi a1, t6, 31
    sll  a2, s4, a1         # rotate s4 left by (byte & 31)
    sub  a3, zero, a1
    srl  a3, s4, a3
    or   s4, a2, a3
    xor  s4, s4, t3
    add  s4, s4, t4
    andi a5, t6, 15
    sra  a4, t3, a5
    sub  s4, s4, a4
    slti a6, t5, 0          # byte is negative
    add  s7, s7, a6
    sltiu a6, t6, 100       # byte < 100 (unsigned)
    add  s7, s7, a6
    slt  a6, t3, t5         # halfword < byte (signed)
    add  s7, s7, a6
    sltu a6, t6, t4         # byte < halfword (unsigned)
    add  s7, s7, a6
    and  a7, t4, t6
    add  s7, s7, a7
    addi t0, t0, 2
    addi t1, t1, 1
    addi t2, t2, -1
    bne  t2, zero, ck_loop
    ret


# 5. Multiply the low halves of neighbouring words with a software multiply.
#    s6 = sum of products, +1 for each pair where the first is smaller (unsigned)
products:
    li   s6, 0
    li   t0, ARRAY
    li   t1, ARRAY + 4*(N-1)
pr_loop:
    lhu  a1, 0(t0)
    lhu  a2, 4(t0)
    jal  t6, mul16          # a3 = a1 * a2, return address in t6
    add  s6, s6, a3
    bgeu a1, a2, pr_next
    addi s6, s6, 1
pr_next:
    addi t0, t0, 4
    bltu t0, t1, pr_loop
    ret

# a3 = a1 * a2 by shift and add. Uses a4, a5, a6.
mul16:
    li   a3, 0
    addi a4, a1, 0
    addi a5, a2, 0
mul_loop:
    andi a6, a5, 1
    beq  a6, zero, mul_skip
    add  a3, a3, a4
mul_skip:
    slli a4, a4, 1
    srli a5, a5, 1
    bne  a5, zero, mul_loop
    jalr zero, 0(t6)


# 6. Jump table: 64 rounds, case = round & 3, address worked out with AUIPC.
#    s5 = result
dispatch:
    li   s5, 0x1234
    li   t2, 64
dp_loop:
    andi a1, t2, 3
    slli a3, a1, 3          # each case is 2 instructions (8 bytes)
    auipc a2, 0             # a2 = address of this instruction
    add  a2, a2, a3
    jalr t5, 12(a2)         # case 0 starts 12 bytes after the auipc
case0:
    ori  s5, s5, 0x135
    j    dp_next
case1:
    xori s5, s5, 0x2A5
    j    dp_next
case2:
    srai s5, s5, 1
    j    dp_next
case3:
    add  s5, s5, t2
    j    dp_next
dp_next:
    addi t2, t2, -1
    bne  t2, zero, dp_loop
    ret
