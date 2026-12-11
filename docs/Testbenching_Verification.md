To check how the single-cycle CPU runs a program, I used a0 (register x10) as the output. What I checked depended on the program. For the F1 lights, each change in a0 gives the next light pattern. For the five supplied programs, a0 holds the final answer. For the Gaussian display, each value in a0 gives the count for one bin. All eight compulsory automated cases passed in Verilator on 10 December 2026 (commit 3436ff9).

# How are the F1 lights tested?

The F1 program starts and finishes with the lights off, so reading a0 at the end would give zero even if the lights had stayed off throughout. I therefore checked each pattern as the program ran. Each of the lowest eight bits of a0 corresponds to one LED. For example, 0x03 is 00000011 (two lights on). The next value, 0x07, is 00000111, so the third light comes on while the first two stay on.

To check the order, nextLight() runs the CPU one cycle at a time until a0 changes. If a0 goes from 0x03 straight to 0x0F, the test expects 0x07 and fails at that change. If a0 stays at 0x03, the test fails after 512 cycles (top-f1_tb.cpp L39–72).

| Case                                  | Stimulus and observed result                                                                                                                                                                                                                        |
| ------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| SequenceAndRetrigger<br>Pass          | After 200 idle cycles a0 was still zero. A press produced 01, 03, 07, 0F, 1F, 3F, 7F and FF in order. Changes from the second light through the eighth were 132 CPU cycles apart.                                                                   |
| Final delay and rearming<br>Same test | The first all-on hold lasted 169 cycles. Keeping the button high for 512 more cycles left the lights off. Releasing and pressing again started a second sequence. Releasing during that sequence allowed it to finish, with a 381-cycle final hold. |
| ResetDuringSequence<br>Pass           | Reset was asserted at 07 with the button held. The lights cleared and stayed off through another 200 cycles. After release, a new press restarted the pattern at 01.                                                                                |

Once all eight lights are on, the program keeps them on for a final delay. The delay count is 64 plus the current value of the seven-bit LFSR (pseudo-random shift register). Each count takes two instructions, one to subtract 1 and one to branch back. On the first run the LFSR value was 15. Including the 11 cycles around the loop, this gives 11 + 2 × (64 + 15) = 169 cycles. In the trace, a0 first shows FF at cycle 1145 and returns to 00 at 1314 (1314 − 1145 = 169). On the second run the LFSR value was 121, giving a hold of 381 cycles, from 2776 to 3157.

The Vbuddy test uses the moment the lights go off to start its stopwatch. The next button press gives the reaction time in milliseconds. This interactive test was disabled during the simulation run.

Compulsory verification programs

For each of the five programs, the testbench assembles the instructions, resets the CPU and runs it before reading a0. The last loop in each program keeps its answer in a0, so we can still read it after the calculation finishes. The first four tests read the result after 10,000 cycles. The histogram test allows 1,000,000 cycles (verify.cpp L8–54).

| Program    | Case exercised                                                                                                                                                   | Expected / observed a0 |
| ---------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------- |
| 1_addi_bne | Copy the counter to a0, then increment it. On the last pass a0 receives 254 before the counter reaches 255 and BNE falls through.                                | 254 / 254              |
| 2_li_add   | LI builds −9000 and 10000, two constants too large for one 12-bit immediate. ADD then produces 1000, testing constant construction and addition together.        | 1000 / 1000            |
| 3_lbu_sb   | Store 100 and 200 in adjacent bytes. LBU must read the second byte (0xC8) as positive 200 before ADD produces 300.                                               | 300 / 300              |
| 4_jal_ret  | Start at 50 and call the same increment routine three times. Each JAL saves a different return address, so RET must resume at the correct call site to reach 53. | 53 / 53                |
| 5_pdf      | Preload gaussian.mem, build the histogram, then sum bins 0–254 into a0.                                                                                          | 15363 / 15363          |

[Assertions and cycle counts](https://github.com/Isam-Ilyas29/RISC-V-Team12/blob/3436ff96e1ef056bb936f271ae6b52b3b0723a88/tb/tests/verify.cpp#L8-L54)

## Gaussian reference display

A bin tells us how many times a particular byte value was counted. For example, if one sample belonging to bin 7 went into bin 8, the overall sum would still be 15,363. I therefore checked the individual bins as well. GaussianDisplay waits for the reference program to reach its display loop (PC = 0xBFC00060). Each byte load then copies one bin count into a0. Bins 5 to 8 gave 2, 2, 1 and 0 respectively, and all 255 bins matched their expected counts (top-pdf_tb.cpp L12–42, L55–331).

![](images/image1.png)

Figure 1. Gaussian histogram read from a0 during simulation, plotted from tb/test_out/pdf/display.csv.

# Supporting module cases

To see how a module test relates to a program, consider the second byte in 3_lbu_sb. The program stores 200 (0xC8). If LBU treated this as a signed byte, the CPU would add −56 to 100 and return 44. The data memory test checks this distinction directly. It reads 0x80 twice: LB extends the sign bit to give 0xFFFFFF80 (−128), while LBU fills the upper bits with zeros to give 0x00000080 (128). All 49 module cases in the table passed in the earlier run (data_mem_tb.cpp L85–96).

| Module            | Cases | Coverage                                                                                                                |
| ----------------- | ----- | ----------------------------------------------------------------------------------------------------------------------- |
| ALU               | 11    | Add, subtract, AND, OR, XOR, signed and unsigned less-than, three shifts and unsupported controls.                      |
| Branch            | 7     | All six signed, unsigned and equality branch conditions, plus reserved conditions.                                      |
| Control unit      | 9     | LUI, AUIPC, JAL, JALR, branches, loads, stores, immediate ALU and register ALU decoding.                                |
| Data memory       | 6     | Preload and byte order, write timing, independent words and address limits, byte loads, halfword loads, partial stores. |
| Instruction ROM   | 2     | Counter instruction fetches, byte order and address limits.                                                             |
| Mux               | 3     | Select either input and track changes on each selected input.                                                           |
| PC                | 4     | Reset and increment, relative branches, register jumps, reset priority.                                                 |
| Register file     | 2     | Write enable, both read ports and x0 in one case; rising-edge writes in the other.                                      |
| Immediate decoder | 5     | Immediate, branch, jump, store and upper-immediate formats.                                                             |

## Reproduce the compulsory run

From the repository root in WSL, with Verilator, GoogleTest and the RISC-V tools on PATH:

bash tb/doit.sh tests/top-f1_tb.cpp tests/verify.cpp tests/top-pdf_tb.cpp

To check the final delay in GTKWave, open tb/test_out/f1/SequenceAndRetrigger/waveform.vcd and display trigger, rst and a0. Set a0 to hexadecimal so the light patterns match the table. Find where a0 first reaches FF and where it next reaches 00, then subtract the two cycle numbers in lights.csv. If a check fails, read actual and expected while check_valid is high. The same check_id in the .checks.tsv file gives the source line. Save any traces you need before running the script again, as it clears tb/test_out.
