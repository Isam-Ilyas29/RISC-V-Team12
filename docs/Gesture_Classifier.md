The gesture classifier designed used the MAX10 FGPA fabric of a DE10-Lite in tandem with the designed RISC-V CPU.

**Gesture To Prediction**

1. To learn the three reference gestures, the python subtracts an empty background from each labelled "frame" (new image to classify). It divides the resulting image into an 8x8 grid and checks the coverage of each cell by the hand, scoring from 0 to 127 (increasing coverage increases score). Each cell occupies one byte. If the first 4 cells measure 1,2,3,4, python sends the word 0x04030201, where cell 1 is the least significant byte. The next word carries cells 5 to 8 inclusive, and so on.

Python first filters each training frame, and averages samples of the edge map for each gesture – providing 3 centroids (one per gesture). These centroids consist of weights – averages of the edge strengths at each grid point. Python computes one bias per gesture. The bias takes up one signed word and makes the highest score correspond to the closest centroid by squared distance (Mensink et al.; webcam.py L27–40, L185–195).

2. The model (three edge centroids) is then sent before the captured "frames" at the start of each board session. To clarify the difference between a model and a frame, a "frame" is what changes when the webcam "sees" a different shape. The "model" remains constant because it is the reference point between the frame and the three gestures.

Python sends an EDGE command over the USB-Blaster (aka JTAG) and then uploads the 3 centroids and biases in 30 words. The subsequent frames need 16 words as 4 coverage values (scores) fit in one 32-bit word. The RISC-V CPU reads these words from the mailbox and stores them in data RAM (webcam.py L82–91; gesture.s L21–46) – leading me to a standard request/acknowledge handshake.

I used two papers to inform this: namely Mensink et al., section 3, in equations 1-2 define classification by distance to a stored class mean. The transfer counts derive from the three gestures, with 36 generated weights per gesture & 64 coverage values in each cell, per frame. Gemmini provides a larger RISC-V example of software moving operands into local accelerator storage for reuse - Genc et al. (2021). The JTAG source/probe operations used here are specified in the Quartus guide.

The handshake works by using the first 15 words of a frame as an acknowledgement receipt (no interaction). Word 16 is used to complete the grid. Its reply contains the winning ID: 0 for "fist", 1 for "open palm" and 2 for "peace". The next frame overwrites and leaves the model in place. As might be expected , if including the EDGE command, for y predications, we need a 31+16y word payload from host-board. A new classifier session uploads the model again (refer to gesture.s from L21 – 46, L87-98).

The mailbox is a small set of intermediary hardware registers through which the host PC and the RISC-V CPU exchange one word at a time. Python hands a word to Quartus, which drives it into the FPGA over USB-Blaster/JTAG (JTAG handshake in bridge.tcl) and toggles a sequence bit. Firmware polls the pending flag at "0x20200", reads the word at "0x20204" , then uses a separate store instruction to copy it into data RAM. It writes a reply at "0x20208" when the host may proceed. Toggling the bit allows two identical words in a row to count as two transfers.

3. The CPU sends the 64 coverage values to Conv3x3, storing the 36 generated edge values (refer to the Conv3x3 section) in data RAM. The next step is to use Dot4, so we transfer 4 edge values & 4 centroid weights at a time to it. 9 updates cover each centroid (each update is a word), so a complete prediction would finish in 27 Dot4 updates. The RISC-V CPU then applies the biases and returns the winning class in the reply to the last frame word (gesture.s L47-92).

Superscalar was implemented to run the firmware, move data, control the peripherals and select the winning class (gesture_board.sv L38-53).

**How does superscalar work?**

Superscalar is a feature where one CPU can start more than one instruction per clock cycle. This RISC-V core in particular has two execution lanes with one PC and one register file. It works by fetching two consecutive instruction words and decoding both. To decide what lanes would execute these instructions, issue logic was programmed. Pipelining is different, by letting different stages work on different instructions at once, while superscalar allows two instructions to execute together. The current CPU handles both of these features by fetching the next pair while current "lanes" execute (refer to superscalar.sv L23-49 & superscalar.sv L134-155).

1. Fetch: Reset sets the fetch PC to 0xbfc00000 and clears both bits. Instruction memory presents the words at PC & PC+4. The FPGA uses a 2-read firmware ROM & sims use instr_mem.sv.
2. Decode: Two decoders produce an instruction_t per word. It carries its own PC, immediate, source & destination registers as well as control signals. Unused register fields become 0 to prevent any false dependency on a source register by an instruction. (issue_decode.sv L14-17, L42-46).
3. Pair: Both opcodes must be register or immediate integer ALU operations. If the first writes a nonzero register that the second reads, the second would need a value that is still being computed. If both write the same nonzero register, the register file would receive conflicting writes. Either condition splits the pair (superscalar.sv L44-49). A younger instruction may write a register that the older one reads because both read the old value before the write edge.

The pairing logic can be further explained using an example below:

These are 4 consecutive RV32I Instructions with expected register values.

addi x5, x0, 3 # A: x5 = 3

addi x6, x0, 4 # B: x6 = 4

add x7, x5, x6 # C: x7 = 7

sub x8, x7, x5 # D: x8 = 4

| **Execution cycle after the initial fill** | **Lane 0** | **Lane 1**                           | **Explanation**                                                                                                                                                                 |
| ------------------------------------------ | ---------- | ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **1**                                      | A          | B                                    | Both read zero and write different registers. Their results enter x5 and x6 on the same rising edge. (superscalar.sv L139–142)                                                  |
| ---                                        | ---        | ---                                  | ---                                                                                                                                                                             |
| **2**                                      | C          | Idle                                 | C can read those results. D needs the new x7 from C, so the core advances the fetch address by only four bytes for this pair. (superscalar.sv L45–49 · superscalar.sv L149–154) |
| ---                                        | ---        | ---                                  | ---                                                                                                                                                                             |
| **3**                                      | D          | Depends on the following instruction | D now reads x7 = 7 and x5 = 3. It writes 4 to x8. (superscalar.sv L52–62)                                                                                                       |
| ---                                        | ---        | ---                                  | ---                                                                                                                                                                             |

This particular case is an in-order dual issue. If D cannot issue with C, the CPU schedules D as next the program order – it should be noted that it will never search ahead for another instruction to fill the empty lane. Another condition for split is when instructions write the same non-zero register. Lane 1 is designated to handle register and IMM int ALU operations, so loads, stores, jumps or branches execute alone in Lane 0. If a branch is taken the sequential fetch is discarded, and an empty execution cycle is left while the target is fetched (superscalar.sv L144-155).

4. Execute: The core latches the first instruction to L0 and marks L1 valid only if the pair passes the checks stated. Fetch advances by 2 words for a pair or 1 word for a single. On a split, the younger instruction is considered the first on the next fetch (superscalar.sv L144-155).
5. Write-back/redirect: In the case of a writeback/redirect, L0 calculates the ALU value, Load/Store address, branch decision or jump target. JAL writes PC+4 and redirects to PC+ IMM. JALR writes the same and clears bit 0 of the target address (rs1 + immediate) The redirect replaces the fetch PC & clears both valid bits, which discards their sequential work. L1 will write its own ALU result (issue_lane.sv L27–35; superscalar.sv L139–148).

**Purposes of 2 accelerators**

Both accelerators (the Dot4 & Conv3x3) are dedicated hardware circuits in the MAX10 FPGA fabric on the DE10-Lite, alongside the RISC-V CPU. The firmware operates them with RV32I loads and stores. Lane 0 calculates the address, and the RISC-V CPU selects the relevant peripheral. The CPU uses both accelerators, passing the Conv3x3 output to Dot4 through data RAM (superscalar.sv L79–100; gesture.s L47–81).

_Dot4_

Dot4 adds up the edge–weight products for one gesture, then the CPU applies the respective gesture's bias once: 2 × dot product + bias. It repeats this for fist, open palm and peace, and picks the highest final score.

In "Eyeriss" Chen et al. (2016) explain why keeping partial sums close to the dot4 hardware can reduce data movement and keep the algorithms more efficient. This is achieved through 4 products per update (where replacement is every rising clock edge) and using a single cumulative score sum across every 4 pairs until the 9 groups are complete per gesture.

These "pairs" come from comparing two 6x6 grids of what the edges of the hand during a frame, with the model for a gesture. We effectively pair results of the "edge value" and "weight" from each coordinate of the grids together. It should be noted that a "edge value" is a calculated score discussed in Conv3x3 between 0-255, and a "weight" is the average edge strength of that same cell across the training images for a given gesture i.e. "Fist" or "Open Palm".

The dot product multiplies matching entries of the two 36-value lists and adds the products. Dot 4 holds a packed group of 4 edge values and a running sum – and the model, raw frame & edge map are stored in the CPU data RAM (gesture.s L21-46 & L51-81).

| **Firmware transaction**    | **State immediately after the write edge**                                                                             |
| --------------------------- | ---------------------------------------------------------------------------------------------------------------------- |
| Store 0 at 0x20100          | Running sum becomes 0 for the new class. (dot4.sv L17–26)                                                              |
| ---                         | ---                                                                                                                    |
| Store 0x04030201 at 0x20104 | Edge-value lanes hold 1, 2, 3, 4 in order from least significant byte. (webcam.py L43–46 & dot4.sv L23–26)             |
| ---                         | ---                                                                                                                    |
| Store 0x00020001 at 0x20108 | Weight lanes supply 1, 0, 2, 0. The accumulator becomes 0 + 1×1 + 2×0 + 3×2 + 4×0 = 7. (dot4.sv L12–26)                |
| ---                         | ---                                                                                                                    |
| Load from 0x20100           | The CPU reads 7. In the actual program it waits until all 9 groups have accumulated before reading. (gesture.s L73–83) |
| ---                         | ---                                                                                                                    |

Each signed 8-bit pair produces a signed 16-bit product. Dot4 sums the products in a 32-bit accumulator.

However, we cannot just rely on the dot product to pick the winning ID. A larger dot product can favour a worse match. For example, if in a cell in a frame, the edge value is 3, and two centroids expect 3 & 6. Their dot products would be 9 and 18. Without a bias, the second centroid would be preferred, but with application of a bias, the scores favour the exact match – 2\*9 -9 = 9, 2\*18 -36 =0, which is what we want.

_Conv3x3_

Conv3x3 inspects a small patch from a grayscale 8x8 camera crop output by Python and answers the question: "how much brighter is the right side than the left?" for a given point. This is quantised using a large positive answer which makes the boundary visible in the edge display. Weights are fixed numbers which are assigned to detect the direction of brightness change. The assignments are in terms of grayscale brightness – where 0 means black and 255 means white. (conv3x3.sv L34-57; filter_demo.py L19-37)

Consider this patch:

| **Coverage patch** | **Filter weights** | **Contribution**    |
| ------------------ | ------------------ | ------------------- |
| 10 10 90           | \-1 0 1            | 90 - 10 = 80        |
| ---                | ---                | ---                 |
| 10 10 90           | \-2 0 2            | 2 × (90 - 10) = 160 |
| ---                | ---                | ---                 |
| 10 10 90           | \-1 0 1            | 90 - 10 = 80        |
| ---                | ---                | ---                 |
|                    |                    | **Total = 320**     |
| ---                | ---                | ---                 |

The firmware divides the response of 320 by 4, storing 80. Dot4 compares this value with each model at the same position (gesture.s L51-58). Across each row, the filter finds the difference between the left and right pixel. It counts the middle row twice, so the measurement is centered vertically on the patch. This left-right calculation is a component of the Sobel-Feldman gradient operator.

If every cell had a coverage value of 90, all 3 differences would all be 0, which explains why a uniformly covered patch would have no edge response.

The CPU sends the 8x8 image one pixel at a time, row by row. The FPGA then looks at the 3x3 patch. When the patch moves one column to the right, 2 of its 3 columns stay the same, and the FPGA remembers this, so the CPU does not send any pixels more than once. Shi, Wong, and So show this idea in their paper, in Figure 1a: where a small window shifts across an image while a buffer keeps earlier pixels available.

The initial result is ready at pixel 19, 8 pixels from the 1<sup>st</sup> row, the same for the 2<sup>nd</sup> and 3 from the third. The 3x3 patch fits in 6 positions across the image and also 6 positions down (every position where this patch fits), which means 36 edge values are generated (conv3x3.sv L34-57).

**Python Golden Model**

The Python golden model gives an expected gesture ID for each webcam frame so I am able to check the result returned by the RISC-V CPU. Python first compares the webcam image with an empty background and divides the hand mask into an 8×8 grid. Each cell measures hand coverage from 0 (empty) to 127 (fully covered). It then applies the same 3×3 Sobel X filter as the FPGA. The filter measures how much coverage increases from left to right, counting the middle row twice. Python sets negative responses to zero and divides each positive response by four using integer division. This produces a 6×6 map of 36 edge values. (webcam.py L15–33)

During training, Python filters each example before averaging. For each gesture, it averages the edge strength at each of the 36 positions and rounds the result to an integer. These 36 weights form the gesture's reference template, or centroid. To classify a new frame, Python multiplies each edge value by the matching weight and sums the 36 products. The score is twice this dot product plus the class bias, where the bias is the negative sum of the squared template weights. The highest score identifies the closest template by squared distance. (webcam.py L36–40 & webcam.py L185–195)

To check the hardware, Python sends the original 64 coverage values to the board in 16 packed words. This lets Conv3x3 calculate its own edge map and Dot4 accumulate the products for each gesture. The CPU applies the biases and returns the winning ID: 0 for fist, 1 for open palm or 2 for peace. Python raises an error if the returned ID differs from its own prediction. Agreement checks that both implementations selected the same gesture for that frame. Comparing the prediction with the gesture actually held checks recognition accuracy. (webcam.py L105–128 & gesture.s L47–93)

**Accelerator integration & Verification**

Six successive synthetic gestures passed in each classifier mode in simulation. We also compared the two modes using one recorded training example per class and a separate recording of five fists, five open palms and one peace sign. Both modes classified all 11 poses correctly, so this recording showed no accuracy gain. Quartus compiled the integrated design. The updated firmware still needs a physical-board test.

**Build and run the DE10-Lite gesture project**

These commands run the current implementation. Dot4 classifies gestures, and Conv3x3 runs as a separate edge-display demo. The proposed combined classifier would require new firmware and retraining.

1\. Build and program the FPGA

Connect the DE10-Lite using USB-Blaster. Open Windows PowerShell and paste this block. The paths match the setup used for the board tests.

\$project = "\$env:USERPROFILE\\.codex\\worktrees\\de10-gesture\\RISC-V-Team12"

\$python = "\$env:LOCALAPPDATA\\Team12GesturePython\\python.exe"

\$env:Path = "C:\\altera_lite\\25.1std\\quartus\\bin64;\$env:Path"

Set-Location "\$project\\fpga\\gesture" -ErrorAction Stop

\# Compile the FPGA design using the program.hex included in the repository.

quartus_sh --flow compile gesture

if (\$LASTEXITCODE -ne 0) { throw "Quartus compilation failed." }

\# Confirm the board is visible, then load the design into FPGA SRAM.

jtagconfig

quartus_pgm -c 'USB-Blaster \[USB-0\]' -m JTAG -o 'p;output_files/gesture.sof@1'

if (\$LASTEXITCODE -ne 0) { throw "FPGA programming failed." }

2\. Run gesture recognition

Paste this into the same PowerShell window. It starts training if this checkout has no saved model, then opens the live FPGA classifier.

if (-not (Test-Path .\\gestures_edges.npz)) {

& \$python .\\webcam.py train --device 0

if (-not (Test-Path .\\gestures_edges.npz)) { throw "Training ended before the model was saved." }

}

& \$python .\\webcam.py board --device 0

- Training: Empty the green box and press B. Show a fist and press 1, an open palm and press 2, or a peace sign and press 3. Capture at least five examples per gesture, then press S to save.
- Live classification: Press B again with the box empty. Show a gesture to see the board's prediction. Press Q to close.

3\. Run the Conv3x3 edge display

Close the classifier with Q, then run:

& \$python -c "import sys, runpy; sys.path.insert(0, '.'); runpy.run_path('filter_demo.py', run_name='\__main_\_')" --device 0

The demo shows the webcam crop and the FPGA's edge response. Both accelerators are in the same programmed design, so switching demos requires no Quartus rebuild.

4\. Rebuild the firmware and run the simulation tests

If you edit gesture.s, run this block before step 1 so Quartus picks up the rebuilt firmware. Run it from the same fpga\\gesture directory in PowerShell:

wsl env PATH=/opt/riscv/bin:/usr/local/bin:/usr/bin:/bin bash test.sh

if (\$LASTEXITCODE -ne 0) { throw "Firmware build or simulation tests failed." }

The script rebuilds program.hex, runs four CPU classification cases and checks the convolution output against Python at all 256 positions.

**References:**

\- Smith and Sohi (1995). \[The Microarchitecture of Superscalar Processors\](<https://doi.org/10.1109/5.476078>). Proceedings of the IEEE.

\- Piccardi (2004). \[Background Subtraction Techniques: A Review\](<https://doi.org/10.1109/ICSMC.2004.1400815>). IEEE International Conference on Systems, Man and Cybernetics.

\- Mensink et al. (2013). \[Distance-Based Image Classification: Generalizing to New Classes at Near-Zero Cost\](<https://inria.hal.science/hal-00817211/preview/mensink13pami.pdf>). IEEE Transactions on Pattern Analysis and Machine Intelligence.

\- Genc et al. (2021). \[Gemmini: Enabling Systematic Deep-Learning Architecture Evaluation via Full-Stack Integration\](<https://people.eecs.berkeley.edu/~ysshao/assets/papers/genc2021-dac.pdf>). Design Automation Conference.

\- Chen et al. (2016). \[Eyeriss: A Spatial Architecture for Energy-Efficient Dataflow for Convolutional Neural Networks\](<https://www.cs.cmu.edu/afs/cs/academic/class/15740-f19/www/papers/isca16-chen-eyeriss.pdf>). International Symposium on Computer Architecture.

\- Shi, Wong and So (2019). \[High-Throughput Line Buffer Microarchitecture for Arbitrary Sized Streaming Image Processing\](<https://doi.org/10.3390/jimaging5030034>). Journal of Imaging.
