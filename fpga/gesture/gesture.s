    .equ FRAME_BASE, 256
    .equ EDGE_BASE, FRAME_BASE + 64
    .text
    .globl _start
_start:
    li s0, 0x20100              # dot4 mmio base
    li s1, 0x20200              # host mailbox base
    li s2, 0
    li s3, 204                  # 3 classes * (1 bias + 16 weight words) * 4B
    li s8, FRAME_BASE          # Dot4 reads coverage here in baseline mode.
    jal ra, receive
    li t1, 0x46494c54          # "FILT" switches to conv3x3 demo
    beq a0, t1, filter_mode
    li t1, 0x45444745          # "EDGE" selects Conv3x3 followed by Dot4.
    beq a0, t1, edge_model
    sw a0, 0(s2)               # first word is class 0 bias
    addi s2, s2, 4
    sw zero, 8(s1)
    j model

edge_model:
    li s8, EDGE_BASE           # 36 edge bytes, immediately after the raw frame
    li s3, 120                 # 3 classes * (1 bias + 9 weight words) * 4B
    li s9, 0x20300
    li t0, 0x0100ff            # Sobel X kernel rows, low byte first
    sw t0, 0(s9)
    li t1, 0x0200fe
    sw t1, 4(s9)               # Middle row is [-2, 0, 2]. Outer rows are [-1, 0, 1].
    sw t0, 8(s9)
    sw a0, 8(s1)               # Echo EDGE so the host can detect old firmware.
model:
    jal ra, receive
    sw a0, 0(s2)
    addi s2, s2, 4
    sw zero, 8(s1)
    blt s2, s3, model
frame:
    li s2, FRAME_BASE
    li s3, EDGE_BASE
pixels:
    jal ra, receive
    sw a0, 0(s2)
    addi s2, s2, 4
    beq s2, s3, frame_ready        # reply with class once last word arrives
    sw zero, 8(s1)
    j pixels
frame_ready:
    bne s8, s3, classify       # Coverage mode already has its Dot4 input.
    li t0, FRAME_BASE
    mv t1, s8
filter_coverage:
    lbu t2, 0(t0)
    sw t2, 12(s9)
    lw t3, 12(s9)
    bgez t3, next_pixel        # Bit 31 is set only for a complete 3x3 window.
    srli t3, t3, 2             # Max positive sum is 4*127. sb drops the valid bit.
    sb t3, 0(t1)
    addi t1, t1, 1
next_pixel:
    addi t0, t0, 1
    blt t0, s8, filter_coverage
    mv s3, t1                  # End of the compact 6x6 edge map.
classify:
    li s2, 0
    li s4, 0
    li s5, 0x80000000          # Scores are signed. Start with the smallest possible value.
    li s6, 0
next_class:
    lw s7, 0(s2)
    sw zero, 0(s0)
    addi s2, s2, 4
    mv t2, s8
dot:
    lw t0, 0(t2)
    sw t0, 4(s0)
    lw t1, 0(s2)
    sw t1, 8(s0)               # Writing the four weights adds four products to the running sum.
    addi s2, s2, 4
    addi t2, t2, 4
    blt t2, s3, dot
    lw t0, 0(s0)
    slli t0, t0, 1
    add t0, t0, s7
    bge s5, t0, skip           # Equal scores keep the earlier class, matching Python's argmax.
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
    # The display sends three kernel rows, then reads one filter reply per pixel.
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
