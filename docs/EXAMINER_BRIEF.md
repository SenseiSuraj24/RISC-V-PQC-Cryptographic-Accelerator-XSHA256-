# Examiner brief: what was built, what was measured, how to defend it

## 1. The 60-second pitch
Post-quantum signatures are replacing RSA/ECDSA. The NIST standard **SLH-DSA (FIPS 205)** is hash-based and spends almost all its time in **SHA-256 compressions** (about 2.2 million for one 128s signature). On a small RISC-V core this is slow. We built a **RISC-V SoC on an Artix-7 FPGA (Basys 3)** with a **custom SHA-256 instruction-set extension**, ran a **real, standard-validated FIPS 205 implementation** on it, and **measured the whole signature scheme on silicon**. A software-only baseline takes **810 s** to sign (128s) at 50 MHz. Our SHA-256 instructions (S3) bring that to **122 s** at the same clock. Our chain engine (S5), in a design that runs at **90.9 MHz**, takes **7.7 s**. Counted in clock cycles, S5 is **58× faster than software and 28× faster than the *standard* RISC-V scalar crypto instructions** (Zbb/Zknh). The numbers are reproducible from the repository.

## 2. The system
* **Core:** PicoRV32 (RV32I, no multiply, no compressed), 128 KB block RAM, UART, cycle and instruction counters.
* **Accelerators attached through PicoRV32's coprocessor interface (PCPI):**
  * **S2 `XSHA256`** (the original design): `init, load, round, getstate, compress` (custom-0 opcode). A 64-round SHA-256 compression runs autonomously in 64 cycles.
  * **S3 (our Phase 2 extension):** `savemid, loadmid` (a saved chaining value), `load2` (two message words per instruction) and a byte-swap flag on `load/load2/getstate`.
  * **S4 and S5 (our Phase 3 engine):** `slh.adrs, slh.msg, slh.go, slh.out` (custom-1 opcode). S4 builds each SLH-DSA hash block in hardware; S5 runs a whole WOTS+ chain with one instruction, at 87 cycles per step.
  * **S1 baseline:** the ratified RISC-V `Zbb/Zknh` instructions (`ror, rev8, sha256sig0/1, sha256sum0/1`) as a fair "what a vendor would ship" comparison.
* **Software:** the NIST-ACVP-validated `slhdsa-c` library (vendored unmodified), a small freestanding runtime, and a **dispatcher** that routes every SHA-256 compression to one of six backends: S0 software, S1 Zbb/Zknh, S2, S3, S4, S5. For S4 and S5 the build adds four hook calls to a patched copy of the library; the vendored files stay unmodified.

## 3. What was done, phase by phase

**Phase 0: make the foundation trustworthy.** The original repo was not reproducible and some headline numbers were unsound. We (a) made PicoRV32 a real git submodule and wrote a bootstrap script/Dockerfile/CI, (b) showed the old "28.98× speed-up" depended on the compiler (29×–47× for identical hardware, Clang vs GCC), so every later result states compiler and flags, (c) found the 128 KB RAM was mapped to logic and could not fit the chip, and rewrote it as block RAM (32 of 50 BRAMs), (d) added Basys 3 pin constraints.

**Phase 1: a faithful workload and honest baselines.** The old benchmark was a toy (4 hash chains, no FIPS 205 structure). We vendored a NIST-validated FIPS 205 library (214/214 ACVP tests pass on the host), ported it to bare-metal RV32I, generated deterministic known-answer data, built the four backends, and added the S1 baseline. We found that S2 cannot restore a saved hash state, so it must **replay** the seed block for 97% of the calls (2 hardware compressions instead of 1). That finding motivated Phase 2.

**Phase 2: new instructions (S3).** `savemid/loadmid` remove the replay; `load2` halves load instructions; the swap flag removes about 40 software instructions per block. A new **proof testbench** (40 random trials against an independent FIPS 180-4 model) was **mutation-tested**: five deliberately planted bugs are all caught (this also exposed and fixed a hole in our own first version of the test). We also **found and fixed our own measurement error**: a PC-sampling profile showed 74% of cycles in our naive `memcpy`, which had hidden half the hardware gain; after fixing the runtime the whole 16-cell matrix was re-run and the earlier numbers were corrected in the documents.

**Phase 2b: real hardware.** A Basys 3 top level (clock generator, reset button, UART, status LEDs), a Vivado batch flow, prebuilt firmware images and a capture script. Run on a real Basys 3 with Vivado 2017.4: **timing closed at 50 MHz and every workload passed on the board**, including full **signing and key generation compared byte-for-byte with the known-answer data**.

**Phase 2c: faster clock.** The Vivado reports showed that the slowest path went through the 16:1 multiplexer that read the message schedule. We replaced the indexed schedule with a **sliding window** (the current word is always in the same register). The instructions and cycle counts are unchanged, the SoC is 742 LUTs smaller, and timing now closes at **83.3 MHz**. On the board, the selftest and the 128s verification pass at that clock with exactly the same cycle counts as before. Signing, key generation and 128f were not run on this version.

**Phase 3: block assembler and chain engine (S4, S5).** After S3, most of the time went into copying bytes into hash blocks. The engine builds those blocks in hardware and repeats the hash for a whole chain without the CPU. It reuses the verified SHA-256 core. A seventh proof checks it, and five planted engine bugs were all caught. With the engine the design closes timing at **90.9 MHz**, and on the board signing and key generation on S5 match the known-answer data for 128s and 128f.

## 4. Headline results (measured on the Basys 3, Clang -O2)

**Current design (with the S4/S5 engine), 90.9 MHz:**

| S5 | time | cycles vs S0 software | cycles vs S1 Zbb/Zknh | cycles vs S3 |
|---|---|---|---|---|
| 128s verify | 0.013 s | 34× | 17× | 5.7× |
| 128s sign | **7.71 s** | **58×** | **28×** | 8.7× |
| 128s keygen | 0.83 s | 70× | 34× | 9.8× |
| 128f verify | 0.034 s | 38× | 18× | 5.8× |
| 128f sign | **0.39 s** | **55×** | **27×** | 8.2× |
| 128f keygen | 0.013 s | 69× | 33× | 9.6× |

S4 (block assembler only) signs 128f in 0.54 s, so running the whole chain in hardware saves a further 27% of the cycles.

**Sliding-window design (no engine), 83.3 MHz:**

| SLH-DSA-SHA2-128s | S0 software | S1 Zbb/Zknh | S2 (original) | **S3 (ours)** |
|---|---|---|---|---|
| verify | 0.497 s | 0.245 s | 0.116 s | **0.082 s** |

Sign, keygen and 128f were not run on this design.

**Indexed design (no engine), 50 MHz, all workloads:**

| SLH-DSA-SHA2-128s | S0 software | S1 Zbb/Zknh | S2 (original) | **S3 (ours)** |
|---|---|---|---|---|
| verify | 0.83 s | 0.41 s | 0.19 s | **0.136 s** |
| sign | 810 s | 393 s | 180 s | **122 s** |
| keygen | 105 s | 50.5 s | 22.4 s | **14.8 s** |

| SLH-DSA-SHA2-128f | S0 | S1 | S2 | **S3** |
|---|---|---|---|---|
| verify | 2.34 s | 1.14 s | 0.53 s | **0.364 s** |
| sign | 38.9 s | 18.9 s | 8.83 s | **5.84 s** |
| keygen | 1.65 s | 0.79 s | 0.35 s | **0.231 s** |

Speed-ups of S3 (ratios of cycle counts, so they do not depend on the clock): **6.6× over software and 3.2× over Zbb/Zknh for signing** (both sets), 7.1× / 3.4× for key generation, 6.1× / 3.0× (128s) and 6.4× / 3.1× (128f) for verification. (128f times are cycles / 50 MHz from `experiments/fpga/full_128f_all.csv`.)

**Cost of the whole SoC (Vivado 2017.4, post-route):**

| | Indexed, 50 MHz | Sliding-window, 83.3 MHz | **Current (with engine), 90.9 MHz** |
|---|---|---|---|
| LUTs | 4,106 (19.7%) | 3,364 (16.2%) | **4,064 (19.5%)** |
| FFs | 2,276 (5.5%) | 2,272 (5.5%) | **2,906 (7.0%)** |
| BRAM tiles | 32 (64%) | 32 (64%) | **32 (64%)** |
| DSPs | 0 | 0 | **0** |
| Power (Vivado estimate, not measured) | 0.189 W | 0.194 W | **0.195 W** |

## 5. Why the numbers can be trusted (layers of evidence)
1. **Instruction correctness:** seven RTL proofs against an independent FIPS 180-4 model and NIST vectors; the S3 and S4/S5 proofs are mutation-tested.
2. **Algorithm correctness:** the FIPS 205 library passes NIST ACVP on the host; on the board, verify, sign and keygen outputs equal the known-answer data byte for byte, on S0 to S3 (sign and keygen on the indexed design at 50 MHz) and on S5 (current design at 90.9 MHz). S4 was checked for verify in both sets and for sign and keygen in 128f.
3. **Measurement validity:** the on-chip cycle counters in simulation and on silicon give identical counts for the two images compared (selftest and 128s verify), and S5 counts agree with simulation to within 32 cycles where one exists; wall-clock time measured on the PC agrees with cycles/clock within 5% for every operation longer than 5 s (50 MHz runs).
4. **Own errors found and corrected in the open** (runtime bug, compiler dependence, a hole in our own proof), with the corrections documented.

## 6. Honest limitations (say these before they are asked)
* **Three designs:** S0 to S3 signing times come from the indexed design at 50 MHz, S5 times from the current design at 90.9 MHz. Compare them in cycles. "810 s to 7.7 s" also includes a 1.8× faster clock.
* **Clock:** 90.9 MHz closes timing (+0.315 ns); 100 MHz misses by 0.788 ns. This is the highest clock achieved, not true Fmax. The critical path runs from the round counter through the round adders into the hash state.
* **S4 and S5 support only n = 16** (128s and 128f). Multi-block hashes (`T_l`, `H_msg`, `PRF_msg`) still use the CPU to build their blocks.
* **Tampered signatures were not tested on S4 or S5.** S1 to S3 reject them on the board.
* **Power** is Vivado's estimate (medium confidence), not measured. **Area** of the Zbb/Zknh baseline is included in the SoC numbers.
* **The Zbb/Zknh baseline is pessimistic:** it goes through PicoRV32's slow coprocessor handshake. A core with these in its ALU would be faster, so "3.2× (S3) or 28× (S5) over Zbb/Zknh" is an upper-ish figure. A fairer statement adds "as integrated into this core".
* Only **SHA2-128s/128f** (one message length, one key) were run; 192/256-bit sets and message-size scaling are not.
* The tampered-signature test was skipped for S0 in the board images (S1–S3 reject it; S0 shares the same library code).
* **GCC** results (up to 8.6× S3/S0 for verify) are simulation only.
* **Novelty is not yet established:** the systematic literature comparison is still to be done. SLotH (IACR ePrint 2024/367) already does hash padding and iterated hashing for SLH-DSA in hardware, so do not claim "first" or "best known".
* This is **not side-channel hardened** and is not a production implementation; it is a performance study.

## 7. Questions an examiner will ask, and good answers
**Why not just use the standard Zknh instructions?** We did, as the S1 baseline (2× over software). S3 is 3.2× faster again for signing, because it keeps the hash state in hardware and runs 64 rounds autonomously instead of paying instruction overhead per round. S5 is 28× faster than S1 (128s) because it also removes the byte copying and the CPU work between chain steps.

**Why does the S3 speed-up on silicon (6.6×) differ from the 29–47× in the first report?** That figure timed one isolated compression. A full signature spends most cycles outside the hash (copying bytes into hash blocks, address handling). We measured with a profiler and report the end-to-end figure. After S3, the hash was only about 15–25% of the time, so Phase 3 moved the copying into hardware. That took signing from 6.6× to 58× (128s).

**Is the comparison fair?** Same core, memory, firmware library, compiler and flags for all backends; S0 to S3 differ only in the compression routine. S4 and S5 also replace the code that builds the hash block, through hooks in a patched copy of the library. We also corrected our own runtime bug that had favoured software.

**How do you know the hardware is correct and not just fast?** Four independent checks (section 5), the strongest being that a full signature generated on the FPGA equals the standard known-answer signature byte for byte.

**How did the clock go from 50 to 90.9 MHz?** The first step, to 83.3 MHz, came from the message schedule. The timing report pointed to the multiplexer that selects one of 16 schedule words. In the sliding-window version the words shift by one place each round, so the round logic reads a fixed register. The cycle counts did not change, so the whole gain is in time per cycle (about 1.67×). The design with the engine then closed at 90.9 MHz. Its critical path is still in the round logic; we have not analysed why it places better.

**What is the contribution?** (a) A measured, end-to-end SLH-DSA signer/verifier on a low-cost FPGA with six compared instruction-set levels; (b) the finding that a SHA-256 ISA extension without state restore wastes half its work on SLH-DSA, and the minimal extension that fixes it; (c) a block assembler and chain engine added to a small core as instructions, with their gain measured step by step; (d) a profile-driven methodology showing where the cycles go; (e) a fully reproducible artefact.

**What would you do with more time?** Speed up the CPU work that now dominates (about 334 cycles per hash in 128f signing, against 87 in the engine), starting with multi-block `T_l`; shorten the round-adder path to reach 100 MHz; test tampered signatures on S4 and S5; measure power; run 192/256-bit sets; finish the literature comparison.

## 8. Suggested 5-minute structure
1. Problem (30 s): PQC migration, SLH-DSA is hash-heavy, slow on small cores.
2. Approach (60 s): SoC diagram, S0 to S5 ladder.
3. Method (45 s): how we measured, the four evidence layers.
4. Results (90 s): the signing table; board photo or serial log.
5. Findings (45 s): replay problem, copying as the real bottleneck, our own corrections.
6. Limits and next steps (30 s).

**Live demo (if the board is available):** program `p3_full_128s` (one 128s signature in about 8 s) or `p3_full_128f` (about 1 s), show the serial log ending with `FIPS205 STATUS: ALL PASS` and LEDs done+pass.
