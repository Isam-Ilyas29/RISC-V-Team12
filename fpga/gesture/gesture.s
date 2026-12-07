    .text
    .globl _start
_start:
    li s0, 0x20100              # dot4 mmio base
    li s1, 0x20200              # host mailbox base
    li s2, 0
    li s3, 204                  # 3 classes * (1 bias + 16 weight words) * 4B
    jal ra, receive
    li t1, 0x46494c54          # "FILT" switches to conv3x3 demo
    beq a0, t1, filter_mode
    sw a0, 0(s2)               # first word is class 0 bias
    addi s2, s2, 4
    sw zero, 8(s1)
model:
    jal ra, receive
    sw a0, 0(s2)
    addi s2, s2, 4
    sw zero, 8(s1)
    blt s2, s3, model
frame:
    li s2, 256
    li s3, 320
pixels:
    jal ra, receive
    sw a0, 0(s2)
    addi s2, s2, 4
    beq s2, s3, classify        # reply with class once last word arrives
    sw zero, 8(s1)
    j pixels
classify:
    li s2, 0
    li s4, 0
    li s5, 0x80000000
    li s6, 0
next_class:
    lw s7, 0(s2)
    sw zero, 0(s0)
    addi s2, s2, 4
    li t2, 256
dot:
    lw t0, 0(t2)
    sw t0, 4(s0)
    lw t1, 0(s2)
    sw t1, 8(s0)
    addi s2, s2, 4
    addi t2, t2, 4
    blt t2, s3, dot
    lw t0, 0(s0)
    slli t0, t0, 1
    add t0, t0, s7
    bge s5, t0, skip
    mv s5, t0
    mv s6, s4
skip:
    addi s4, s4, 1
    li t1, 3
    blt s4, t1, next_class
    mv a0, s6
    sw a0, 8(s1)
    j frame
receive:
    lw t0, 0(s1)
    beqz t0, receive
    lw a0, 4(s1)
    ret

filter_mode:
    sw zero, 8(s1)
    li s0, 0x20300
filter_frame:
    mv s2, s0
    addi s3, s0, 12
filter_row:
    jal ra, receive
    sw a0, 0(s2)
    sw zero, 8(s1)
    addi s2, s2, 4
    bne s2, s3, filter_row
    li s2, 64
filter_pixel:
    jal ra, receive
    sw a0, 12(s0)
    lw a0, 12(s0)
    sw a0, 8(s1)
    addi s2, s2, -1
    bnez s2, filter_pixel
    j filter_frame
