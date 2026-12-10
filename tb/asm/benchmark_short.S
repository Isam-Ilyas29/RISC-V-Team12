# benchmark.S cut down to 3 passes so it runs quickly as a regression test.
.equ PASSES, 3
.include "asm/benchmark.S"
