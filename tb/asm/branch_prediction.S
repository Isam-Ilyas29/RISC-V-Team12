# Branch prediction test: a 100-trip loop, then a run of jumps and forward branches
.text
_start:
    li   a0, 0
    li   t0, 100
    li   t1, 0
    li   a0, 1              # loop starts
loop:
    addi t1, t1, 1
    bne  t1, t0, loop       # predicted taken, wrong only on the last trip
    li   a0, 2              # loop finished
    bne  x0, x0, fail       # forward, predicted not taken
    beq  t1, t0, 1f         # forward and taken, so predicted wrong
    j    fail
1:  jal  ra, sub            # jal is always predicted
    addi t1, t1, 1
    li   t2, 111
    bne  t1, t2, fail
    li   a0, 0x600D
done:
    j    done
sub:
    addi t1, t1, 10
    ret                     # jalr always redirects
    li   t1, 0              # must be flushed
fail:
    li   a0, 0xBAD
    j    done
