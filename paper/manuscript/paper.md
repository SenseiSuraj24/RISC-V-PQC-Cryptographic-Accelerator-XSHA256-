<!-- generated from paper.tex by scripts/paper_tex_to_md.py, do not edit -->
# How Much Hardware Does SLH-DSA Need? Measuring an Instruction-Set Ladder from Software to a Hash-Chain Engine on a Small RISC-V Core

*Draft. Author names and venue to be added.*

## Abstract
SLH-DSA (FIPS 205) signatures rest only on the security of a hash function, but one signature needs between about $10^5$ and $2\times10^6$ hash calls, which is slow on small processors. We measure how much of that cost each step of hardware support removes. On one PicoRV32 RV32I core, with one FIPS 205 library and one compiler, we compare six levels: software (S0), the standard RISC-V Zbb/Zknh instructions (S1), a SHA-256 compression instruction set (S2), the same with a saved chaining value (S3), hardware assembly of the SLH-DSA hash block (S4), and an engine that runs whole WOTS+ chains (S5). All levels run on a Basys 3 board (Artix-7 XC7A35T) and match known-answer data. For SLH-DSA-SHA2-128f signing, standard instructions give 2.1× over software in clock cycles, the hash instructions 4.4×, the saved chaining value 6.7×, block assembly 40×, and the chain engine 55×. The largest single step comes from building the message block in hardware, not from hashing faster; the engine behind the last two levels adds only 705 LUTs. The complete system uses 4,064 LUTs, meets timing at 90.9 MHz, and signs in 0.39 s (128f) and 7.71 s (128s). It needs 3.7 to 4.5 times the cycles of SLotH, the closest published design, for signing and verification; we show that most of this gap is processor work around each hash call.

**Keywords:** SLH-DSA, FIPS 205, hash-based signatures, SHA-256, RISC-V, instruction-set extension, FPGA

## 1. Introduction
SLH-DSA [1] is the stateless hash-based signature scheme standardised by NIST in 2024. Its security depends only on the hash function, which makes it a conservative choice for firmware signing and roots of trust. The price is computation: with SHA-256, one 128s signature takes about 2.2 million compression calls in our measurements, and one 128f signature about 107,000. On a small RV32I core at 50 MHz, 128s signing in software takes 13.5 minutes.

Hardware support for this problem exists at several sizes, from single instructions to complete accelerators. A designer with a small core needs to know what each step buys. Published designs mostly report one finished accelerator against software, on different cores and with different libraries, so the contribution of each step is hard to separate. We ask: *on one small core, where do the cycles go, and what does each increment of hardware remove?*

This paper is a measurement study. The ideas of caching the public-seed state, fixing the padding in hardware and running hash chains autonomously are known from earlier work on XMSS [3] and SLH-DSA [2], and we do not claim them. Our contributions are:

- **A six-level comparison for complete FIPS 205 operations** (key generation, signing, verification; 128s and 128f) on one core, library and compiler, measured on an FPGA board. It includes the ratified Zbb/Zknh instructions as a baseline, which the closest prior studies do not report.
- **A breakdown of the remaining cycles** by program-counter sampling. It shows that memory copies take 61% of verification once hashing is fast, and that no single cost dominates after the chain engine.
- **A tightly coupled implementation** as custom RISC-V instructions instead of a bus peripheral, with post-route area for each level.
- **Two measurement pitfalls** that changed our own earlier results: speed-ups of an isolated hash call, and an unoptimised C runtime.
- **Open artefacts**: hardware, firmware, proofs, board logs and the scripts that generate every results table here.

## 2. Background
### 2.1 SLH-DSA with SHA-256
An SLH-DSA signature combines a few-time signature (FORS) with a hypertree of Merkle trees whose leaves are WOTS+ one-time keys [1]. Most of the work is in WOTS+ chains, which apply the function $\mathbf{F}$ repeatedly to an $n$-byte value. We use the category 1 sets with $n=16$, where every hash is SHA-256. The functions $\mathbf{F}$, $\mathbf{PRF}$ and $\mathbf{H}$ all have the form

$$\mathrm{Trunc}_n(\mathrm{SHA256}(\mathrm{PK.seed} \,\|\, 0^{48} \,\|\, \mathrm{ADRS}^c \,\|\, M)),$$

where $\mathrm{ADRS}^c$ is a 22-byte address and $M$ is 16 or 32 bytes long. Two properties matter for hardware. First, the first 64-byte block is the same for every call under one key, so its result (the *midstate*) can be stored. Second, the rest fits in one block, but the 22-byte address leaves the message unaligned to 32-bit words.

### 2.2 Core and coprocessor interface
PicoRV32 [7] is a small multi-cycle RV32I core. Its Pico Co-Processor Interface (PCPI) passes instructions that the core does not recognise, with two source operands, to an external unit, and stalls until the unit answers. We configure the core without the M extension. The RISC-V scalar cryptography extension [8] includes Zknh, with instructions for the SHA-2 sigma functions; rotations and byte reversal are also in Zbb.

## 3. Related Work
**XMSS on RISC-V.** Wang et al. [3] is the closest study in method. They attach accelerators to a VexRiscv-based system over a peripheral bus and add them step by step: SHA-256, SHA-256 with fixed XMSS padding and an optional stored first block, a WOTS chain unit, and a leaf unit. On a Cyclone V FPGA their key generation speeds up 5.4× with the padded, precomputed hash, 23.9× with the chain unit and 54.1× with the leaf unit, in wall-clock time. They also observe that moving data to the accelerator can cost more than the hash. XMSS is a different, stateful scheme, and standard cryptography instructions are not among their baselines. Our results show the same pattern for SLH-DSA.

**SLotH.** Saarinen [2] describes a memory-mapped SLH-DSA unit beside a small RV32IMC core. It holds the seed state and the address in registers, formats and pads the block, and iterates Winternitz chains with at most two extra cycles per step. It supports all 12 parameter sets and offers side-channel protection for the SHAKE variants. It uses no instruction-set extensions. It is faster than our design (Section 7).

**Standalone accelerators.** SPHINCSLET [4] implements SLH-DSA without a processor and reports 6,767 LUTs for SHA2-128s on Artix-7. Trident [5] targets the XMSS trees with a unit that runs up to three hashes in parallel.

**Instruction-set extensions.** RVSLH [6] adds custom SIMD instructions for Keccak and so covers the SHAKE variants, not the SHA-2 variants studied here. We have read only the abstracts of [5] and [6], and take no numbers from them.

## 4. The Ladder

![Figure 1](../figures/fig_arch.png)

**Figure 1.** The system. Shaded blocks are added by levels S3 to S5.

Fig. 1 shows the system: the core, 128 KB of block RAM, a UART, a coprocessor for the standard instructions and the XSHA256 unit. Table 1 lists what each level adds.

**Table 1.** The six levels. Each XSHA256 level includes the one above it.

| Level | Added in hardware | Work left to software |
|---|---|---|
| S0 | nothing | everything |
| S1 | Zbb/Zknh instructions | rounds, message schedule |
| S2 | load, compress, read state | seed block, block building |
| S3 | save/restore midstate, load two words, byte swap | block building, padding |
| S4 | address registers, block building, padding | chain loop, tree logic |
| S5 | loop over a whole chain | tree logic, multi-block hashes |

**S0** is the unmodified library [9] in C. It already stores the midstate in memory. **S1** replaces rotations, byte reversal and sigma functions with Zbb/Zknh instructions. They run in a PCPI coprocessor, so each one pays the interface handshake; a core with these instructions in its ALU would do better.

**S2** adds an iterative SHA-256 datapath with one round per cycle and a 16-word sliding-window message schedule. Software loads 16 words, starts the compression and reads the state. There is no way to load a chaining value, so nearly every call must first hash the seed block again. For 128s verification, 2,158 of 2,229 calls (97%) do this.

**S3** removes that repetition with two instructions that copy the chaining value to and from a 256-bit register (MID). It also adds a two-word load and a byte-swap option, because the core has no byte-reversal instruction.

**S4** moves block building into hardware. Software writes the compressed address (three instructions) and the message (one instruction per eight bytes), and one instruction then builds the padded block, restores MID and runs the hash. **S5** uses the same engine with a step count: the engine feeds each result back as the next message and increments the hash address. One step takes 87 cycles, of which 64 are SHA-256 rounds.

The engine handles $\mathbf{F}$, $\mathbf{PRF}$ and $\mathbf{H}$ for $n=16$. The multi-block function $\mathbf{T}_\ell$ and the message hashes use the S3 instructions. The library is hooked at four call sites, and falls back to its own code whenever the engine does not apply.

## 5. Method
**Software.** All levels use the same portable FIPS 205 library [9], which passes the NIST ACVP tests on a host PC (214 of 214). We compile for RV32I with Clang 18 at `-O2`.

**Correctness.** Each hardware instruction has a simulation test against an independent FIPS 180-4 model. For S3 to S5 we also planted bugs in copies of the hardware to check that the tests catch them. On the board, every operation reported here matches known-answer data: signatures and keys are compared byte for byte. Rejection of a tampered signature was checked on the board for S1 to S3 but not for S4 and S5.

**Cycles.** A 64-bit on-chip counter gives cycles and retired instructions. For the two images we simulated with the same firmware, board and simulation agree exactly. The levels S0 to S3 were measured on an earlier build of the hardware at 50 MHz, and S4 and S5 on the final build at 90.9 MHz. Memory is on-chip with fixed latency, so cycle counts do not depend on the clock. The earlier build differs in the internal structure of the message schedule, which does not change cycle counts: repeating the 128s verification and self-test images on both structures gave identical counts. Comparisons between levels therefore use cycles, not time.

**Breakdown.** We sample the program counter in simulation during one 128s verification and group samples by function.

**Implementation.** Area and timing are post-route results from Vivado 2017.4 for the XC7A35T (speed grade −1).

## 6. Results
### 6.1 Cycles

**Table 2.** Clock cycles per operation, measured on the Basys 3 (Clang 18, `-O2`, RV32I). In brackets: speed-up over S0 / over S1.

| Set | Operation | S0 software | S1 Zbb/Zknh | S2 hash | S3 +midstate | S4 +block | S5 +chain |
|---|---|---|---|---|---|---|---|
| 128s | keygen | 5,273,018,489 | 2,525,786,745 | 1,117,840,557 | 738,166,008 | 113,928,814 | 75,364,974 |
|  |  |  | (2.1 / 1.0) | (4.7 / 2.3) | (7.1 / 3.4) | (46.3 / 22.2) | (70.0 / 33.5) |
| 128s | sign | 40,505,051,244 | 19,660,635,241 | 8,978,970,167 | 6,097,128,107 | 971,015,722 | 701,126,100 |
|  |  |  | (2.1 / 1.0) | (4.5 / 2.2) | (6.6 / 3.2) | (41.7 / 20.2) | (57.8 / 28.0) |
| 128s | verify | 41,379,957 | 20,434,044 | 9,686,743 | 6,808,729 | 1,464,382 | 1,200,682 |
|  |  |  | (2.0 / 1.0) | (4.3 / 2.1) | (6.1 / 3.0) | (28.3 / 14.0) | (34.5 / 17.0) |
| 128f | keygen | 82,406,609 | 39,481,113 | 17,715,189 | 11,550,672 | 1,801,870 | 1,199,310 |
|  |  |  | (2.1 / 1.0) | (4.7 / 2.2) | (7.1 / 3.4) | (45.7 / 21.9) | (68.7 / 32.9) |
| 128f | sign | 1,944,568,080 | 943,515,067 | 441,426,257 | 292,135,125 | 48,733,458 | 35,576,802 |
|  |  |  | (2.1 / 1.0) | (4.4 / 2.1) | (6.7 / 3.2) | (39.9 / 19.4) | (54.7 / 26.5) |
| 128f | verify | 117,202,558 | 57,221,507 | 26,440,374 | 18,198,992 | 3,919,296 | 3,112,746 |
|  |  |  | (2.0 / 1.0) | (4.4 / 2.2) | (6.4 / 3.1) | (29.9 / 14.6) | (37.7 / 18.4) |

![Figure 2](../figures/fig_speedup.png)

**Figure 2.** Speed-up over software in clock cycles for 128f, measured on the board. Labels give the values for signing.

Table 2 and Fig. 2 give the main result. The standard instructions halve the cycle count. The hash instructions reach 4.3 to 4.7× over software, and the midstate register 6.1 to 7.1×. Up to this point the three operations behave alike.

The next step is the largest. Building the block in hardware (S3 to S4) cuts signing by a further 6.3× (128s) and 6.0× (128f), although the hash datapath is unchanged. The chain engine (S4 to S5) adds 1.4× for signing, 1.5× for key generation and 1.2 to 1.3× for verification. Verification gains least because it walks only part of each chain. Against the standard instructions, which are the fairer baseline for a new design, S5 is 17 to 34× faster.

At 90.9 MHz, S5 signs in 7.71 s (128s) and 0.39 s (128f), and verifies in 13 ms and 34 ms.

### 6.2 Where the cycles go

![Figure 3](../figures/fig_breakdown.png)

**Figure 3.** Cycle breakdown of 128s verification (simulation, program-counter sampling). Totals match the firmware's cycle counter within 40 cycles.

Fig. 3 explains the large step at S4. In software, 87% of the time is SHA-256. With S3 this falls to 21%, and memory copies that assemble the hash input take 61%. Their absolute cost has not changed; it was hidden behind the hash. A faster hash instruction could therefore improve S3 by at most about 1.3×. With S5, copies fall to a sixteenth of their former cost, and the rest is spread over engine calls (41%, including the wait for the engine), copies, division helpers and library code.

**Table 3.** Signing: retired instructions, cycles per instruction (CPI) and cycles per SHA-256 compression.

| Level | 128s sign: Instr. (M) | 128s sign: CPI | 128s sign: Cyc/hash | 128f sign: Instr. (M) | 128f sign: CPI | 128f sign: Cyc/hash |
|---|---|---|---|---|---|---|
| S0 | 10,235.3 | 3.96 | 18,260 | 491.4 | 3.96 | 18,254 |
| S1 | 4,858.4 | 4.05 | 8,863 | 233.1 | 4.05 | 8,857 |
| S2 | 2,180.8 | 4.12 | 4,048 | 107.1 | 4.12 | 4,144 |
| S3 | 1,506.9 | 4.05 | 2,749 | 72.2 | 4.05 | 2,742 |
| S4 | 197.3 | 4.92 | 438 | 10.0 | 4.88 | 457 |
| S5 | 131.1 | 5.35 | 316 | 6.8 | 5.26 | 334 |

Table 3 separates processor work from waiting. S5 retires 78 times fewer instructions than software for 128s signing. Each compression costs 316 cycles in total, against 87 in the engine. If every compression in that signature ran in the engine with no processor overhead, signing would take about 193 million cycles, or 28% of the measured 701 million. The remaining 72% is processor work around the hash.

### 6.3 Area and timing

**Table 4.** Whole-SoC area per level: Vivado 2017.4, post-route, 83.3 MHz target, every build with 32 BRAM tiles and no DSP. Area–time gain: (LUTs × 128f signing cycles) of L0/S0 divided by that of the row, using S1, S3 and S5 for L1, L2 and L5.

| Build | Contents | LUTs | FFs | ΔLUT | Area–time gain |
|---|---|---|---|---|---|
| L0 | CPU, RAM, UART | 1,276 | 846 | – | 1.0× |
| L1 | L0 + Zbb/Zknh unit | 1,875 | 902 | +599 | 1.4× |
| L2 | L0 + XSHA256 (S2, S3) | 2,841 | 2,365 | +1,565 | 3.0× |
| L5 | L2 + engine (S4, S5) | 3,546 | 2,873 | +2,270 | 19.7× |
| Full | L5 + Zbb/Zknh unit | 4,059 | 2,915 | +2,783 | – |

Table 4 gives the area of the whole system with different units left out. S2 and S3 share one build, as do S4 and S5, because each pair uses the same hardware unit. The SHA-256 unit with its midstate register adds 1,565 LUTs to the bare system of 1,276. The engine adds another 705 LUTs, or 25%, and in return cuts 128f signing by 8.2× compared with S3. Measured as area times time, S5 improves on software by almost 20×, against 3.0× for S3 and 1.4× for the standard instructions.

One correction applies to L2: the build switch disables the engine but leaves 138 of its flip-flops in place. The LUT count is not affected. An earlier build of the design from before the engine existed has the same 1,466 LUTs in this unit and 138 fewer flip-flops.

The board measurements of S4 and S5 use the complete design, with both coprocessors. At 90.9 MHz it takes 4,064 LUTs (19.5% of the device), 2,906 flip-flops, 32 BRAM tiles (64%) and no DSP blocks, with a setup slack of 0.315 ns. At 100 MHz it fails by 0.788 ns. The slowest path runs from the round counter to the hash state in the SHA-256 core, not through the engine. The margin at 90.9 MHz depends on placement. A later version of the source, with the build switches used for Table 4, missed that clock by 0.160 ns after routing, and meets it by 0.222 ns with one extra post-route optimisation pass. Its cycle counts on the board are identical.

### 6.4 Two pitfalls
**Isolated hash calls overstate the gain.** An early version of this work reported a 29× speed-up for one compression. The same hardware gave 29 to 47× depending only on the compiler and its options. On complete FIPS 205 verification, the same instructions (S2) give 4.3 to 4.4×.

**The C runtime matters.** Our first end-to-end runs used a simple byte-wise `memcpy`, `memset` and software multiply. Profiling showed that these took 74% of all cycles in the profiled build. The cost was the same at every level, which hid part of the hardware gain. All results here use word-wise versions. The compiler also matters: in simulation, GCC 13.3 instead of Clang changes the S3 verification speed-up from 6.1× to 8.2× for 128s, mainly because its software baseline is slower.

## 7. Comparison with Published Designs

**Table 5.** SLH-DSA-SHA2 at security category 1 on Artix-7. Figures for other designs are as published; our simulation of SLotH gives signing cycles within 0.4% of these. LUT counts follow different rules (see text).

| Design | Hash hardware | Device | MHz | LUTs | 128s (cycles): sign | 128s (cycles): verify | 128f (cycles): sign | 128f (cycles): verify |
|---|---|---|---|---|---|---|---|---|
| SLotH [2] | bus peripheral, RV32IMC | XC7A100T | 100 | 5,486 | 190,085,952 | 268,445 | 9,127,150 | 691,186 |
| SPHINCSLET [4] | standalone, no CPU | XC7A200T | 110 | 6,767–6,787 | 93,893,056 | 179,919 | 5,030,577 | 536,769 |
| This work, S5 | custom instructions, RV32I | XC7A35T | 90.9 | 4,064 | 701,126,100 | 1,200,682 | 35,576,802 | 3,112,746 |
| S5 cycles relative to SLotH [2] |  |  |  |  | 3.7× | 4.5× | 3.9× | 4.5× |
| S5 cycles relative to SPHINCSLET [4] |  |  |  |  | 7.5× | 6.7× | 7.1× | 5.8× |

Table 5 compares S5 with two published SHA-2 designs. Both need fewer cycles. SLotH signs with 3.7 to 3.9 times fewer cycles and verifies with 4.5 times fewer; SPHINCSLET, which has two hash units and no processor, signs with 7.1 to 7.5 times fewer.

The comparison with SLotH is instructive because both designs use one 64-cycle SHA-256 datapath, a stored midstate, automatic padding and autonomous chains. SLotH reports 87 cycles per hash for signing with all processor work included. That is what one step of our engine takes on its own.

To find where the gap comes from, we ran SLotH's public source in simulation, with the compiler version and flags its paper names, and counted instructions. Its signing cycles came out within 0.4% of the published values, and its known-answer tests pass. For one 128f signature its processor executes 2.80 million instructions, but 2.06 million of them only poll the hash unit. The remaining 0.73 million compare with 6.76 million for S5, 9.2 times as many (8.5 times for 128s). The instruction count alone is enough to put S5 behind: at one cycle per instruction, S5's instructions and its 106,529 compressions of 64 cycles each would still add up to 13.6 million cycles, against 9.2 million for SLotH. Two interface differences plausibly account for much of this, though we have not measured them separately. SLotH keeps the address in the unit and updates it in place, while we send it again for every call, and its unit also holds SK.seed for $\mathbf{PRF}$. The instruction sets differ too: its core has multiplication and compressed instructions, while ours divides in software.

Areas cannot be compared directly. The SLotH figure is the published sum of its processor (3,023 LUTs) and SHA2-256 unit (2,463 LUTs), with a newer Vivado version. Ours is the complete system after routing, and includes the Zbb/Zknh unit, which S5 does not need; without it the system takes 3,546 LUTs (L5 in Table 4). The processors also differ. We conclude only that our system is not larger. SLotH and SPHINCSLET also support all parameter sets, with additional SHA-512 hardware for categories 3 and 5.

## 8. Discussion and Limitations
**What to build.** If only standard instructions are available, expect about 2×. A custom hash instruction set adds another 2.1 to 3.4×, and the upper end needs a way to restore the chaining value. The large gain comes only when the block is also built in hardware. Our engine then needs just a step counter and an address adder to run whole chains.

**What limits S5.** The next gains are in the interface, not the hash: keep the address in the unit and update one field per call, hold SK.seed for $\mathbf{PRF}$, and support $\mathbf{T}_\ell$.

**Limitations.**

- Only $n=16$ is accelerated. Categories 3 and 5 use SHA-512 for $\mathbf{H}$ and $\mathbf{T}_\ell$ and need a second datapath.
- The design has no side-channel protection. SK.seed passes through processor registers at every level, and Saarinen [2] shows that SLH-DSA with hashing on the processor leaks it quickly.
- Power was not measured. Vivado estimates 0.195 W for the final system at 90.9 MHz, without switching activity from simulation.
- S1 is penalised by the coprocessor handshake, so our gains over standard instructions are upper estimates for cores that execute them in the ALU.
- 90.9 MHz is the fastest clock we tried that met timing. It is not a maximum frequency.
- Results are for one core. The instruction counts in Table 3 are a better guide than cycles for other cores.

## 9. Conclusion
On a small RISC-V core, making SHA-256 itself faster improves SLH-DSA by 6 to 7× and then stops helping, because assembling hash inputs dominates. Moving block assembly and chain iteration into the same unit raises this to 34 to 70× over software and 17 to 34× over the standard cryptography instructions, in a system of 4,064 LUTs. The remaining distance to the best published design is mainly processor work around each hash call, which points to the interface as the next thing to improve.

## Artefacts
Hardware, firmware, tests, board logs, Vivado reports and table scripts: <https://github.com/SenseiSuraj24/RISC-V-PQC-Cryptographic-Accelerator-XSHA256->.

## References

1. NIST, “Stateless Hash-Based Digital Signature Standard,” FIPS 205, Aug. 2024.
2. M.-J. O. Saarinen, “Accelerating SLH-DSA by Two Orders of Magnitude with a Single Hash Unit,” in *Advances in Cryptology – CRYPTO 2024*, LNCS 14920, Springer, 2024, pp. 276–304. IACR ePrint 2024/367.
3. W. Wang, B. Jungk, J. Wälde, S. Deng, N. Gupta, J. Szefer, and R. Niederhagen, “XMSS and Embedded Systems: XMSS Hardware Accelerators for RISC-V,” in *Selected Areas in Cryptography – SAC 2019*, Springer. IACR ePrint 2018/1225.
4. S. Deshpande, Y. Lee, C. Karakuzu, J. Szefer, and Y. Paek, “SPHINCSLET: An Area-Efficient Accelerator for the Full SPHINCS+ Digital Signature Algorithm,” *ACM Trans. Embedded Computing Systems*, 2025, doi: 10.1145/3728469.
5. T. Bao, J. Ennis, K. Morozov, and J. Xie, “Trident: Efficient FPGA Acceleration of XMSS Tree in Post-Quantum Signature Scheme SLH-DSA,” IACR ePrint 2026/837, 2026.
6. Z. Ye *et al.*, “RVSLH: Acceleration of Postquantum Standard SLH-DSA With Customized RISC-V Processor,” *IEEE Trans. VLSI Systems*, vol. 33, no. 7, pp. 1999–2003, 2025, doi: 10.1109/TVLSI.2025.3543352.
7. C. Wolf, “PicoRV32: A Size-Optimized RISC-V CPU,” YosysHQ. <https://github.com/YosysHQ/picorv32>
8. RISC-V International, “RISC-V Cryptography Extensions Volume I: Scalar & Entropy Source Instructions,” version 1.0.1.
9. pq-code-package, “slhdsa-c.” <https://github.com/pq-code-package/slhdsa-c> (commit 4d41884).
