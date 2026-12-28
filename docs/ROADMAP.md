# XSHA256 → Research-Grade SLH-DSA Instruction Extension
## Complete Roadmap: Concepts, Current Status, Implementation Plan and Paper Plan

*Status snapshot verified on 2026-12-22. Everything marked "verified" was run in a fresh container for this document; everything marked "estimate" is derived arithmetic or judgement and must be confirmed by measurement.*

> **Parts 2 and 9 describe the project as it was on that date.** Phases 0 to 3 and the FPGA work have been done since, apart from the literature check (0.7). For the current state read the status updates at the end of this file and `docs/FPGA_RUNBOOK.md`.

---

## Part 0 — How to read this document

| If you want… | Read |
|---|---|
| the background from first principles | Part 1 |
| what exists today and what is broken | Part 2 |
| the research idea and why it is publishable | Part 3 |
| the exact hardware/ISA design to build | Part 4 |
| the step-by-step plan, with acceptance tests | Part 5 |
| how to measure and what to claim | Part 6 |
| how to write the paper | Part 7 |
| risks, decision gates and the next two weeks | Parts 8–9 |
| the reference list (PDFs are in `paper/references/`) | Part 10 |

---

# Part 1 — Concepts from scratch

## 1.1 Why the world is moving to post-quantum cryptography (PQC)

* Today's internet security rests on two kinds of cryptography. **Symmetric** primitives (AES, SHA-2) protect bulk data and integrity. **Public-key** primitives (RSA, Diffie-Hellman, ECDSA/ECDH) establish keys and create digital signatures.
* **Shor's algorithm** (1994) lets a large quantum computer factor integers and compute discrete logarithms in polynomial time. That breaks RSA, DH and elliptic-curve schemes completely.
* **Grover's algorithm** gives only a quadratic speed-up for brute-force search, so symmetric primitives survive with larger parameters (e.g. 128-bit security becomes about 64-bit work against a quantum adversary, which is why 256-bit hashes/keys are preferred for long-term security).
* No quantum computer today can run Shor at cryptographic size. The urgency comes from two facts: **"harvest now, decrypt later"** (data recorded today can be decrypted later) and **long device lifetimes** (a signature key burned into a chip today may still be trusted in 15 years). Mosca's inequality captures this: if (time your data must stay secret) + (time to migrate) exceeds (time until a capable quantum computer exists), you are already late.
* NIST responded with a standardization process and in August 2024 published three standards:
  * **FIPS 203 (ML-KEM)** – key encapsulation, lattice-based.
  * **FIPS 204 (ML-DSA)** – digital signatures, lattice-based.
  * **FIPS 205 (SLH-DSA)** – digital signatures, hash-based (the standardized form of SPHINCS+).
* NIST's transition guidance (NIST IR 8547) plans to deprecate and then disallow RSA/ECC-based signatures on a published schedule, so firmware, secure boot, certificates and IoT devices must all change.

## 1.2 Why SLH-DSA matters even though it is slow

* ML-DSA is faster and smaller, but its security relies on structured-lattice problems that are relatively young. **SLH-DSA relies only on the security of the hash function.** That is the most conservative assumption in cryptography and is the reason NIST standardized it as a hedge.
* Its costs are large signatures (about 8–50 KB depending on parameters) and slow signing. **Verification is comparatively cheap**, which is why it is a natural fit for **firmware signing and secure boot**: sign once on a server, verify on every boot on a small device.
* That device is often a tiny RISC-V or ARM microcontroller. The question this project answers is: *what is the cheapest hardware help that makes SLH-DSA practical on such a core?*

## 1.3 SHA-256 in detail

SHA-256 (FIPS 180-4) hashes a message in 512-bit (64-byte) blocks.

1. **Padding.** Append a `1` bit, then zeros, then the 64-bit message length so the total is a multiple of 512 bits.
2. **State.** Eight 32-bit words `H0..H7`, initialised to a fixed IV.
3. **Message schedule.** The 16 words of a block `W[0..15]` are expanded to 64 words:
   `W[t] = σ1(W[t-2]) + W[t-7] + σ0(W[t-15]) + W[t-16]`.
4. **Compression, 64 rounds.** Working variables `a..h` start as `H0..H7`. Each round computes
   `T1 = h + Σ1(e) + Ch(e,f,g) + K[t] + W[t]`, `T2 = Σ0(a) + Maj(a,b,c)`, then shifts the registers and sets `e = d + T1`, `a = T1 + T2`.
5. **Feed-forward.** After round 63, add `a..h` back into `H0..H7`. The result is the new chaining state. After the last block, `H0..H7` is the digest.

Key property for this project: the **chaining state after block *k* is a complete summary of the first *k* blocks**. If many hashes share the same first block, that state (the *midstate*) can be computed once and reused.

## 1.4 How SLH-DSA is built (the part most people skip)

SLH-DSA is a stack of small ideas. Understanding the stack tells you exactly where the hash calls come from.

1. **WOTS+ (one-time signature).** A private value is hashed repeatedly to build a *chain* of `w` positions (here `w = 16`, so 15 hash steps). To sign a 4-bit digit `d`, reveal the chain value at step `d`. A verifier hashes the remaining `15 − d` steps and compares with the public end of the chain. A message digest is split into `len1 = 32` four-bit digits plus a `len2 = 3` digit checksum, so a WOTS+ key has **`len = 35` chains**. The 35 chain ends are compressed with one hash `T_len` into the WOTS+ public key.
2. **Merkle tree (many-time from one-time).** `2^h'` WOTS+ public keys are the leaves of a binary tree. The root is the tree's public key. A signature includes the leaf's WOTS+ signature plus the `h'` sibling hashes (the *authentication path*).
3. **Hypertree.** `d` layers of such trees. The WOTS+ key at layer *i* signs the root of the tree at layer *i−1*. For SLH-DSA-SHA2-128s this is **`d = 7` layers of height `h' = 9`** (total height 63).
4. **FORS (few-time signature).** Instead of signing the message directly with the hypertree, a message-derived index selects `k = 14` FORS trees of height `a = 12`; one leaf secret is revealed per tree with its authentication path. The FORS public key is signed by the hypertree.
5. **Randomised message hash.** `H_msg` derives the FORS indices and tree/leaf address from the message and randomness.

### The five hash functions (SHA-2 instantiation, security category 1)

All inputs are tied to an **address** (`ADRS`, 32 bytes; compressed to **22 bytes** for SHA-2) that says where in the structure the call happens. For SHA2-128s/f (`n = 16`):

| Function | Computation (FIPS 205 §11.2) | Blocks after midstate |
|---|---|---|
| `F(PK.seed, ADRS, M1)` | `Trunc_16( SHA-256( PK.seed ‖ 0^48 ‖ ADRSc ‖ M1 ) )` | **1** (38 data bytes + padding) |
| `H(PK.seed, ADRS, M1‖M2)` | same with 32-byte payload | **1** (54 data bytes + padding) |
| `T_l(PK.seed, ADRS, M)` | same with `l·16` byte payload | `⌈(22+16l+9)/64⌉` (35 chains → **10**) |
| `PRF(PK.seed, SK.seed, ADRS)` | `Trunc_16( SHA-256( PK.seed ‖ 0^48 ‖ ADRSc ‖ SK.seed ) )` | **1** |
| `H_msg`, `PRF_msg` | MGF1-SHA-256 and HMAC-SHA-256 | a few |

**Crucial observation.** `PK.seed ‖ 0^48` is exactly **one 64-byte block** and is identical for every call under a given public key. Its SHA-256 state (the midstate) can be computed once. Every `F`, `H`, `PRF` call then costs **one** compression instead of two. The SPHINCS+ reference code already does this in software, so **software midstate caching is a baseline, not a contribution**. The contribution is making the *hardware* aware of it and removing the I/O around it.

### Parameter sets used here

| Set | n | h | d | h' | a | k | w | len | Signature |
|---|---|---|---|---|---|---|---|---|---|
| SLH-DSA-SHA2-128s | 16 | 63 | 7 | 9 | 12 | 14 | 16 | 35 | 7,856 B |
| SLH-DSA-SHA2-128f | 16 | 66 | 22 | 3 | 6 | 33 | 16 | 35 | 17,088 B |

(`s` = small signature, slow signing; `f` = fast signing, bigger signature.)

### How many compressions does a real operation need? (measured)

Measured on the host with the ACVP-validated library (`sha2_256_compress_count`, midstate caching on); my pre-measurement estimates were within about 10%.

| Parameter set | KeyGen | Sign | Verify |
|---|---|---|---|
| SLH-DSA-SHA2-128s | 292,352 | 2,218,139 | 2,304 |
| SLH-DSA-SHA2-128f | 4,568 | 106,514 | 6,443 |
| SLH-DSA-SHA2-192s | 423,425 | 3,799,132 | 3,097 |
| SLH-DSA-SHA2-256s | 279,297 | 3,315,177 | 4,495 |

(Verify counts vary slightly per signature because chain lengths depend on the message digest; the table shows one sample.)

Two lessons: **verification is small**, so for secure boot the device-side cost is thousands of hashes; **signing is millions**, so a fast hash path matters enormously for signing and key generation, and full signing can only be run on the FPGA board, not in an RTL simulator (see Part 6).

## 1.5 RISC-V, PicoRV32, PCPI and custom instructions

* **RISC-V** is an open instruction set. The base integer set `RV32I` has 47 instructions; everything else is an optional extension. Four 7-bit opcode regions (`custom-0..3`) are reserved so anyone can add instructions without clashing with the standard.
* **PicoRV32** (YosysHQ) is a small, multi-cycle RV32I core (CPI ≈ 4). It is popular in FPGA research because it is tiny and readable.
* **PCPI (Pico Co-Processor Interface).** When PicoRV32 decodes an instruction it does not recognise, it raises `pcpi_valid` and exposes the instruction word `pcpi_insn` and operand values `pcpi_rs1`, `pcpi_rs2`. A co-processor either answers in one step (`pcpi_ready`, optional `pcpi_wr` + `pcpi_rd` to write a destination register) or holds the CPU with `pcpi_wait` for multi-cycle work. There is a documented timeout that traps if nobody responds, so a design must assert `pcpi_wait` for long operations.
* **Why this is attractive:** an instruction sits in the pipeline like any other, with no bus arbitration, no DMA descriptors and no interrupt handling. The cost is that PCPI only provides **two source registers and one destination** per instruction, which constrains how much data one instruction can move.
* **Ratified RISC-V crypto extensions** that compete with a custom design: `Zknh` (SHA-2 helper instructions such as `sha256sig0/1`, `sha256sum0/1`), `Zbb`/`Zbkb` (rotate and bit manipulation) and the vector-crypto `Zvknha`. A credible comparison must use these, not a C imitation.

## 1.6 Why "I/O overhead" is the real enemy

A SHA-256 block costs 64 clock cycles in a one-round-per-cycle datapath. In this project the same block takes hundreds of cycles because the CPU must send 16 message words, trigger the hash and read 8 state words, **26 custom instructions at about 4–5 cycles each**, plus loop code. The hardware is idle most of the time. This matches the 2024 finding of Karl, Schupp and Sigl that data transfer, not hashing speed, determines the performance of hash-accelerated SPHINCS+. **The research opportunity is to remove that overhead with SLH-DSA-aware instructions.**

---

# Part 2 — Current status of the repository

## 2.1 What exists

| Component | Files | Description |
|---|---|---|
| SHA-256 round datapath | `rtl/sha256/sha256_round.sv` | Combinational T1/T2 and register shift, one round per cycle |
| Rolling schedule | `rtl/sha256/sha256_schedule.sv` | 16-word circular buffer, computes `W[t]` on the fly (saves 1,536 flip-flops against a 64-word buffer) |
| Core FSM | `rtl/sha256/sha256_core.sv` | Working registers `a..h`, persistent `H0..H7`, step mode and autonomous 64-round mode |
| PCPI wrapper | `rtl/pcpi/xsha256_pcpi.sv` | Decodes five `custom-0` instructions and the `pcpi_wait/ready` handshake |
| SoC | `rtl/soc/riscv_soc.sv`, `rtl/cpu/picorv32_wrapper.v` | PicoRV32 + 128 KB RAM + cycle/instruction counters + simulation MMIO |
| ISA | `docs/XSHA256_ISA.md`, `software/sha256_rv32/xsha256_isa.h` | `init`, `load`, `round`, `getstate`, `compress` |
| Verification | `testbench/proof/*`, `testbench/pcpi`, `testbench/sha256`, `testbench/soc` | Per-instruction proofs vs a FIPS 180-4 golden model, PCPI handshake, standalone core, full SoC |
| Software | `software/sha256_rv32`, `software/zknh`, `software/slh_dsa` | RV32I C baseline, "Zknh" version, WOTS+ micro-benchmark |
| Results | `experiments/*`, `paper/*` | CSV/JSON, plots, LaTeX tables, manuscript draft; course report (PDF) |
| FPGA | `fpga/artix7/*` | Arty A7 XDC and a Vivado batch script (never run to completion) |

## 2.2 What I re-ran for this document (verified, 2026-12-22)

| Check | Result |
|---|---|
| Per-instruction proof suite (`make proof`) | **5/5 pass** (768/768 rounds bit-exact; compress equivalence; handshake) |
| `tb_sha256_core`, `tb_xsha256_pcpi` | **Pass** (NIST "abc" digest, autonomous compress, PCPI decode) |
| Full SoC simulation with firmware | **Runs and passes**: C1–C4 digests all equal the NIST "abc" digest; toy WOTS+ keygen/sign/verify and negative test pass |
| Yosys 0.33 synthesis of the SoC | Runs; see finding F3 |

## 2.3 Findings that change the plan (read these)

**F1 — The reported speedups depend on the compiler (resolved in Phase 0: now measured).**
I first built the sources with Clang 18 and got very different accelerated numbers than the course report. In Phase 0 I added GCC 13.3 and ran an 8-way matrix (`experiments/cycle_counts/toolchain_matrix.csv`, `scripts/toolchain_matrix.sh`). The RTL is identical in every row:

| Compiler / flags | C1 SW | C3 round (cycles / insns) | C4 block (cycles / insns) | C4 speed-up |
|---|---|---|---|---|
| GCC 13.3 `-O2` (closest to the report's toolchain) | 21,153 | 1,672 / 359 | 722 / 168 | 29.3× |
| GCC 13.3 `-O3` | 18,944 | 1,402 / 308 | 433 / 113 | 43.8× |
| Clang 18 `-O2` | 20,594 | 693 / 177 | 439 / 116 | 46.9× |
| Clang 18 `-Os` | 20,842 | 1,664 / 356 | 719 / 163 | 29.0× |

GCC `-O2` reproduces the report's C3 exactly (1,672 cycles, 359 instructions) and C4 within 2% (722 vs 736), so the report's numbers are real but they describe *one compiler's loop code*. The accelerated paths are dominated by the 16-load and 8-read loops: when the compiler unrolls them (Clang `-O2`, GCC `-O3`), C4 drops by about 40%. **Consequence:** the headline "28.98×" is a property of GCC `-O2` code generation, not of the hardware. From here on the firmware uses explicit unrolled instruction sequences and every result states compiler and flags.

**F2 — "C2 (Zknh)" is not Zknh.** `software/zknh/benchmark.c` is ordinary C that emulates the four SHA-2 helper functions with shifts, so it produces exactly the C1 result (20,594 cycles in both runs). There is no real baseline from the ratified standard. A reviewer will see this immediately.

**F3 (fixed in Phase 0: RAM now maps to 32 RAMB36E1) — The reported SoC resource figure omits the RAM, and the 128 KB RAM as written does not fit.**
In the Yosys run the 128 KB RAM maps to **4,096 `RAM256X1S` distributed-RAM primitives**, each using about four LUTs as memory (≈ 16,000 LUTs as memory). The XC7A35T has only about 9,600 LUTs that can act as memory, so this configuration cannot be placed. This explains the "0 BRAM, 7,170 LUT" figure: it counts the logic but not the memory. The fix is to write the RAM in a form that infers **Block RAM** (128 KB ≈ 32 of the 50 available BRAM36), then re-synthesize. (This is my reading of the Yosys output; Vivado may infer BRAM differently, which is exactly why Phase 0 requires a real Vivado run.) The standalone accelerator figure (2,582 LUTs / 1,078 FFs) is unaffected.

**F4 — The workload is a toy, not SLH-DSA.** `software/slh_dsa/benchmark.c` runs **4 WOTS+ chains** (`SLH_WOTS_LEN = 4`; the standard requires 35), with an invented block layout, no `ADRS`, no `T_len`, no Merkle tree, no FORS, no `H_msg`, and a made-up "public key" (XOR of chain ends). It is useful as a smoke test but it cannot support the claims "SLH-DSA-SHA2-128s keygen/sign/verify speed-up" made in the report and README. The integration notes also predicted 3–8× while the toy measured ≈ 19×; the 95%/5% Amdahl split in the report is asserted, not measured.

**F5 — Reproducibility gaps.**
* `external/picorv32` is an empty directory with no `.gitmodules` entry, so a fresh clone cannot simulate the SoC.
* The Makefile requires `tools/oss-cad-suite` and `tools/riscv-toolchain`, which are not in the repository.
* The testbenches need **Icarus Verilog 14 (development)**; the packaged Icarus 12 fails to compile them (unsupported SystemVerilog constructs). I built 14 from source to run them.
* `docs` and README say 128 KB RAM; `rtl/soc/data_memory.sv` (unused by the SoC) defaults to 64 KB.
* No Fmax, power, or place-and-route result exists anywhere. The XDC is for the Arty A7, not the Basys 3.

**F6 — Cycle accounting confirms the opportunity.** In C4 the autonomous compression itself is about 64 cycles; of the 439 cycles measured here, **roughly 85% is spent issuing 26 custom instructions and loop code**. Hardware speed is not the bottleneck; I/O is.

## 2.4 Implementation progress (22 December 2026 snapshot, now out of date)

| Workstream | Weight | Done | Notes |
|---|---|---|---|
| A. Baseline accelerator RTL (`init/load/round/getstate/compress`) | 15% | 90% | Functionally correct and verified; not yet timing-closed or BRAM-fit |
| B. Verification of baseline instructions | 10% | 85% | Strong proof suite; no FIPS 205 vectors, no randomised/formal checks |
| C. Software baseline & benchmark harness | 10% | 40% | Toolchain-dependent, fake Zknh, no instruction mix, no statistics |
| D. Faithful FIPS 205 workload | 15% | 5% | Toy WOTS+ only |
| E. **Novel instructions** (midstate, auto-pad, chain, tree-hash) | 25% | 0% | This is the research contribution |
| F. FPGA implementation & on-board validation | 10% | 10% | Scripts exist, never run; wrong board |
| G. Cost model & projections | 5% | 0% | |
| H. Paper | 10% | 25% | Draft covers the baseline only |
| **Weighted total** | 100% | **≈ 27%** | Strong foundation; the publishable part is still ahead |

---

# Part 3 — The research idea

## 3.1 Gap

Published hash-accelerated SPHINCS+/SLH-DSA work falls into two groups: **large standalone engines** (SLotH, SPHINCSLET, Amiet et al.) and **co-designs on mid-size cores** with bus-attached accelerators (Karl et al., Fraunhofer on OpenTitan, Wang et al. for XMSS). I found no controlled study, on one minimal core with one methodology, that asks **how application-specific a hash instruction extension should be**, and in particular none of an SLH-DSA-aware instruction that keeps the midstate, pads and iterates WOTS+ chains inside the accelerator. (This is based on a limited literature search; Phase 0 includes a systematic check.)

## 3.2 Thesis

> The performance of SHA-2-based SLH-DSA on a minimal RISC-V core is limited by **instruction and data-movement overhead**, not by hashing throughput. A graded family of instruction extensions, from generic SHA-256 round instructions to SLH-DSA-aware midstate, padding and WOTS+-chain instructions, recovers most of that overhead for a small area cost, and the trade-off can be predicted by a simple analytical model.

## 3.3 Contributions (what the paper will claim)

1. **A graded ISE family (S2→S6)** implemented on one core, with measured cycles, instructions, area, Fmax and energy at each level.
2. **A faithful FIPS 205 SHA2-128s/f workload** validated against official test vectors, replacing the toy loop.
3. **Fair baselines**: software with midstate caching, and real `Zknh`/`Zbb` software.
4. **A predictive cost model** from the hash-call profile of each parameter set, validated against cycle-accurate simulation and the FPGA.
5. **A verified implementation**: instruction-level proof suite extended to every new instruction, plus FIPS 205 known-answer tests.
6. *(Stretch)* a fault-detection option with measured cost, linking to published fault attacks on SPHINCS+.

## 3.4 What *not* to claim

* Not "fastest SLH-DSA hardware": dedicated engines will beat a PCPI design on raw throughput.
* Not "19×" or "28.98×" from the toy workload.
* Argue instead: **smallest area for a given speed-up, minimal integration cost, and a quantified specificity trade-off.**

---

# Part 4 — Design: the instruction ladder

## 4.1 The ladder

| Level | Adds | Removes | Software changes |
|---|---|---|---|
| **S0** | Pure RV32I software with midstate caching | – | baseline |
| **S1** | Real `Zbb`/`Zknh` software (needs a core or model that implements them) | rotate/shift cost | compiled with `-march=rv32i_zbb_zknh` |
| **S2** | Current XSHA256 (`init/load/round/getstate/compress`) | schedule + round loop | exists |
| **S3** | **Midstate register** and **two-word load** | per-call state reload and half of the loads | add `savemid/loadmid/load2` |
| **S4** | **Auto-padding / block assembler** | software padding and constant words | length register, `finalize` |
| **S5** | **`slh.chain`** WOTS+ chain engine | the per-step CPU round trip | set address/node once per chain |
| **S6** | **`slh.hnode`** tree-hash node; optional 2 hash lanes | remaining per-node overhead | optional |

## 4.2 Proposed encodings (to be finalised)

All stay in `custom-0` (`0x0B`). `funct3` 000–100 are taken; use 101–111 and `funct7` as a sub-opcode.

| Instruction | funct3 / funct7 | rs1 | rs2 | rd | Action |
|---|---|---|---|---|---|
| `xsha.savemid` | 101 / 0000000 | – | – | – | latch current `H0..H7` into the **MID** register |
| `xsha.loadmid` | 101 / 0000001 | – | – | – | `H ← MID`, clear schedule index |
| `xsha.load2` | 110 / 0000000 | word *i* | word *i+1* | – | write two schedule words (halves the load instructions) |
| `slh.setadrs` | 111 / 0000000 | word index | value | – | write one word of the 22-byte compressed address register |
| `slh.setnode` | 111 / 0000001 | word index | value | – | write a word of the 16-byte node register |
| `slh.hash` | 111 / 0000010 | payload length | mode (F/H/PRF/T) | – | auto-pad, compress from MID, truncate to `n` |
| `slh.chain` | 111 / 0000011 | start step | step count | – | run up to 15 `F` steps autonomously, incrementing the hash-address field and feeding the output back |
| `slh.getnode` | 111 / 0000100 | word index | – | word | read the 16-byte result |
| `slh.hnode` *(S6)* | 111 / 0000101 | – | – | – | `H(left ‖ right)` into the node register |

Long operations use the existing `pcpi_wait` mechanism, so the CPU side needs no change.

## 4.3 Microarchitecture for S3–S5

* **MID register** (256 bits) and a mux so `H` can load from `IV` or `MID`.
* **ADRS register** (22 bytes), **NODE register** (16 bytes), **LEN register**.
* **Block assembler.** For an `F` call after the midstate, the block is `ADRSc(22 B) ‖ M1(16 B) ‖ 0x80 ‖ 0… ‖ length`, where the length is the fixed value for `64 + 38 = 102` bytes = 816 bits. The 22-byte offset is not word aligned, so the assembler needs byte shifting; budget for that logic. Other modes use different lengths and payload sizes.
* **Chain controller.** Loop `i = start … start+count−1`: set the hash-address field to `i`, run the compression (reusing the existing 64-cycle core), truncate the digest to 16 bytes, write it back into NODE, repeat. Expected cost per step ≈ 64 cycles + a few control cycles (estimate); a 15-step chain is then ≈ 1 thousand cycles with **no CPU involvement** versus about 15 × 20 thousand in software.
* **Verification:** each new unit gets its own proof testbench (exact digest vs a software golden model for random inputs, length boundaries, back-to-back operation, abort/reset) plus end-to-end FIPS 205 known-answer tests.

## 4.4 Parallel lanes and fault detection (stretch, S6)

* **Lanes.** WOTS+ chains are independent, so two or four round datapaths can run chains concurrently. Each lane costs roughly one accelerator's worth of logic (≈ 2.5 thousand LUTs, from the current figure); report a LUT-versus-throughput Pareto curve.
* **Fault detection.** Duplicate the round datapath (or recompute and compare) and raise an error on mismatch. Motivation: published fault attacks on SPHINCS+ hardware and the observation that sign-then-verify does not catch all faults. Report the area and cycle cost honestly.

## 4.5 Software architecture

```
software/
  fips205/            # faithful SLH-DSA-SHA2 implementation (portable C)
    params.h          # 128s, 128f (later 192/256)
    adrs.c/h          # 22-byte compressed addresses
    hash.c/h          # F, H, T_l, PRF, PRF_msg, H_msg with a backend interface
    wots.c fors.c xmss.c hypertree.c sign.c verify.c keygen.c
  backends/
    sha256_sw.c       # S0: software (+ midstate)
    sha256_zk.c       # S1: real Zbb/Zknh
    sha256_xsha_v2.c  # S2
    sha256_xsha_v3.c  # S3..S6 using new instructions
  tests/              # KATs from the NIST ACVP / reference implementation
```

The hash backend is selected at compile time so that **only the hash layer changes between ladder levels**; the SLH-DSA logic is the same code in every measurement.

---

# Part 5 — Implementation plan

Effort assumes three people working part-time; "w" = calendar weeks. Phases 0–3 are the minimum publishable paper; Phases 4–5 raise it.

## Phase 0 — Make the foundation trustworthy (≈ 1.5 w)

| # | Task | Acceptance |
|---|---|---|
| 0.1 | Add PicoRV32 as a real submodule or vendored copy with license | fresh clone builds the SoC |
| 0.2 | Container/devcontainer (Dockerfile) with pinned Icarus 14, RISC-V GCC, Yosys, Verilator; GitHub Actions CI running `make test` | green CI badge |
| 0.3 | Pin and document the toolchain; build with **both** GCC and Clang at `-O2`/`-O3`/`-Os` | results table per compiler (explains F1) |
| 0.4 | Rewrite the RAM for BRAM inference, set a single RAM size, re-synthesize | Vivado reports BRAM, no LUT-RAM overflow |
| 0.5 | Basys 3 XDC (take pins from Digilent's master XDC) + UART output | bitstream builds |
| 0.6 | Vivado place-and-route on the XC7A35T: LUT/FF/BRAM, **Fmax**, power estimate | timing report committed |
| 0.7 | Systematic literature check (IEEE Xplore, Scopus, ePrint, arXiv) and a related-work table | gap statement confirmed or adjusted |

**Gate G0:** if the pinned toolchain still gives wildly different speed-ups, fix the benchmark harness before proceeding.

## Phase 1 — Faithful SLH-DSA workload and real baselines (≈ 3 w)

| # | Task | Acceptance |
|---|---|---|
| 1.1 | Port the FIPS 205 / SPHINCS+ reference (SHA2 *simple*) to bare-metal RV32 | host and RV32 outputs identical |
| 1.2 | Validate keygen, sign, verify for 128s and 128f against official known-answer vectors | 100% pass, including negative tests |
| 1.3 | Hash-backend interface; software backend with midstate caching | S0 result |
| 1.4 | Instrument call counts (F, H, T, PRF, H_msg, compressions) per operation | counts match the Part 1 formulas |
| 1.5 | Real `Zknh`/`Zbb`: either add the four `Zknh` operations as PCPI instructions, or run on a core/simulator that implements them | S1 result, instruction mix shows the new opcodes |
| 1.6 | Port the XSHA256 v2 backend (S2) | same KAT pass, S2 result |
| 1.7 | Run reduced workloads in RTL simulation (single WOTS+ keygen, verify) and full ones on the board or Verilator | cycle counts reproducible |

**Gate G1:** S0, S1 and S2 all pass the KATs. Until then, no new-hardware claims.

## Phase 2 — First new instructions: S3 (≈ 2 w)

* Implement `savemid/loadmid/load2` in RTL and the PCPI decoder.
* Proofs: MID latch/restore exactness, `load2` ordering, interaction with `init/compress`.
* New backend `sha256_xsha_v3`; re-measure `F/H/PRF` call cost and end-to-end verify.
* **Deliverable:** cycles per `F` call at S2 vs S3, and the verify improvement.

## Phase 3 — SLH-DSA-aware instructions: S4 and S5 (≈ 4 w)

> **Done** for n = 16 (128s and 128f). See the Phase 3 status update at the end of this file.

* Block assembler and auto-padding (S4), then chain controller and `slh.chain` (S5).
* Proofs: digest equals the software `F` for random addresses/nodes; every step count 0–15; boundaries on the hash-address field; reset during a chain.
* Re-run the whole workload; produce the **ladder table** (S0…S5 × keygen/sign/verify × 128s/128f).
* Run Vivado for each level to get the area/Fmax cost of each feature.

**Gate G3:** if S5 area exceeds about 1.5× S2 for less than 2× extra speed, rethink the chain unit (e.g. share the round datapath more aggressively) before adding lanes.

## Phase 4 — Model, ablations, projections (≈ 2 w)

* **Cost model.** `cycles ≈ Σ_f (calls_f × cost_f) + overhead`, with `cost_f` measured per ladder level. Validate against measurements; report the error per operation and parameter set.
* **Ablations.** Midstate only, padding only, chain only, all pairs, to isolate each feature.
* **Projection.** Use the model for the parameter sets not run on hardware and for a hypothetical bus-attached or parallel-lane design.
* **Statistics.** Cycle counts are deterministic on this platform, so report exact counts plus the compiler/flags; for wall-clock on the board, report mean ± standard deviation over repeated runs.

## Phase 5 — Stretch (≈ 3 w, optional)

* `slh.hnode` / tree-hash (S6), 2-lane parallelism, area-throughput Pareto curve.
* Fault detection by duplication, with measured cost.
* SHA-512 datapath for the 192/256-bit parameter sets.
* Formal equivalence of the round datapath (e.g. with SymbiYosys) if time allows.

## Phase 6 — Paper and artifact (≈ 3 w, overlapping Phases 4–5)

See Part 7. Package the artifact: container, scripts, raw CSV, one-command reproduction.

**Total:** about 14–16 weeks for the full plan; about 10 weeks for the minimum viable paper (Phases 0–4 without stretch items).

## Suggested split for three people

| Person | Focus |
|---|---|
| RTL / ISA lead | Phases 2–3 hardware, proofs, Vivado, timing |
| Software / modelling lead | Phase 1 port, KATs, instrumentation, cost model |
| Verification / benchmarking / writing lead | Phase 0 infrastructure, CI, measurement harness, board bring-up, paper figures |

---

# Part 6 — Evaluation methodology

## 6.1 Platforms

| Platform | Use | Notes |
|---|---|---|
| Icarus Verilog 14 | unit tests, proofs, short cycle-accurate runs | slow: roughly tens of thousands of simulated cycles per second, so only small workloads |
| Verilator | long cycle-accurate runs (full verify, WOTS+ keygen) | much faster; needs a C++ testbench wrapper |
| Basys 3 (XC7A35T) | full signing/keygen, Fmax, power | same die as Arty A7-35T; no DDR is needed |

Full SLH-DSA-128s signing is ≈ 2 million compressions (estimate). At about 20 thousand cycles per compression in software that is ≈ 40 billion cycles, hours in any RTL simulator but minutes on a 100 MHz FPGA. Plan accordingly.

## 6.2 Metrics

* Cycles and retired instructions (hardware counters), CPI.
* Hash calls and compressions per operation (instrumented).
* Resources: LUT, FF, CARRY4, BRAM, DSP, **post-route** Fmax, power estimate, energy per operation = power × time.
* Code size and stack usage (secure-boot relevant).
* Derived: area-delay product, speed-up per extra LUT.

## 6.3 Baselines and fairness rules

1. Software with midstate caching (not the naive double-block version).
2. Real `Zknh`/`Zbb` software.
3. S2 (existing XSHA256) as the "generic accelerator" point.
4. Same SLH-DSA code, only the hash backend differs.
5. Same compiler and flags per comparison; publish results for more than one compiler.
6. When comparing with SPHINCSLET, SLotH or Karl et al., state device, parameter set and what is included. Do not compare raw numbers across different devices without saying so.

## 6.4 Threats to validity

* **Compiler dependence** (finding F1): report flags and multiple compilers.
* **Core dependence**: PicoRV32's CPI ≈ 4 inflates instruction overhead relative to pipelined cores; state this and, if time allows, validate the model on a second core.
* **FPGA vs ASIC**: LUT counts do not translate to gate counts.
* **Constant-latency claim**: the design's latency is data-independent, but that is not a side-channel proof; say so.

---

# Part 7 — Paper plan

## 7.1 Working title

*From Generic to SLH-DSA-Aware: A Graded SHA-256 Instruction Extension Study for Post-Quantum Signatures on a Minimal RISC-V Core*

## 7.2 Research questions

* **RQ1** How is the cost of SLH-DSA-SHA2 split between hashing, data movement and other software, on a minimal RV32 core?
* **RQ2** How much does each step of the ladder (generic round/compress → midstate → auto-padding → chain) recover, and at what area cost?
* **RQ3** How do standard RISC-V extensions (`Zbb`, `Zknh`) compare with custom instructions?
* **RQ4** Can a simple call-count model predict end-to-end cost, and how far does it generalise to other parameter sets?

## 7.3 Outline

1. **Introduction**: PQC transition, secure boot, why SLH-DSA, gap, contributions.
2. **Background**: SHA-256, SLH-DSA structure and call profile (reuse Part 1.4).
3. **Related work**: SLH-DSA hardware, hash-based signatures on RISC-V, RISC-V crypto ISEs, SPHINCS+ implementation security.
4. **Design**: ISA ladder, microarchitecture, verification method.
5. **Experimental setup**: platforms, toolchains, workloads, baselines, metrics.
6. **Results**: ladder table, area/Fmax, ablations, model validation, parameter-set projection, comparison discussion.
7. **Discussion**: where the remaining time goes, limits of PCPI, generality vs specificity, threats to validity.
8. **Conclusion and future work.**
9. **Artifact appendix.**

## 7.4 Figures and tables to prepare

* Fig. 1 SLH-DSA call-tree with hash-call counts.
* Fig. 2 Ladder architecture diagram.
* Fig. 3 Cycle breakdown (hashing vs I/O vs other) per ladder level.
* Fig. 4 End-to-end speed-up per operation and parameter set.
* Fig. 5 Area/Fmax per level, and the area-versus-speed Pareto.
* Fig. 6 Model prediction vs measurement.
* Table: related-work comparison. Table: encoding. Table: resources.

## 7.5 Venues

Decide after Phase 3 results. For a compact ISE-and-benchmarking paper, plausible directions are IEEE embedded-systems journals/letters or IEEE Access; the CHES/TCHES community values the verification and the artifact and sets a higher bar (it would want the fault-detection or multi-core evidence). Verify each venue's scope, indexing (Scopus/IEEE Xplore) and deadlines yourself before committing.

## 7.6 Writing hygiene

* State every number's provenance (simulation, board, model).
* Report negative or modest results with explanations.
* Cite the standards and the competing designs accurately; mention the SPHINCS+ reference midstate trick as prior art.

---

# Part 8 — Risks and decision gates

| Risk | Likelihood | Mitigation / gate |
|---|---|---|
| Real `Zknh` shrinks the S2 advantage | medium | expected; the ladder's value is in S3–S5; report honestly |
| S5 chain unit costs too much area | medium | Gate G3; reuse the single round datapath, keep lanes optional |
| Timing does not close at 100 MHz | medium | run at 50–75 MHz, report cycles and time separately |
| FIPS 205 port takes longer than planned | medium | start from the reference code; validate early with KATs |
| Full signing too long to simulate | high | use Verilator and the board; sample sub-operations |
| Reviewer says "just a SHA accelerator" | medium | lead with the SLH-DSA-aware instructions and the specificity study |
| Some references behind bot-checks or paywalls | known | `paper/references/INDEX.md` lists manual-download links |

---

# Part 9 — Next two weeks (concrete checklist)

*Updated 27 December 2026.*

**Week 1**
- [x] Add PicoRV32 properly; add Dockerfile and CI (0.1, 0.2). CI passes; the Dockerfile has not been run.
- [x] Pin toolchain; run C1–C4 on GCC and Clang, `-O2/-O3/-Os`; tabulate (0.3).
- [x] Rewrite RAM for BRAM; re-synthesize in Yosys, then run Vivado P&R on the Basys 3 part (0.4–0.6).
- [ ] Read the core references: FIPS 205, SPHINCS+ spec, Karl et al., SLotH, SPHINCSLET.

**Week 2**
- [x] Start the FIPS 205 port; get `F/H/PRF/T` and WOTS+ matching reference outputs.
- [x] Add real `Zknh` as PCPI ops or select a simulator that supports it.
- [ ] Draft the related-work table and the gap statement (0.7).
- [x] Write the S3 instruction spec and its proof testbench skeleton.

---

# Part 10 — References

22 PDFs are in `paper/references/` (kept out of git for licence reasons); `paper/references/INDEX.md` lists each file and gives the links for the papers that could not be fetched automatically. Venue labels come from search results and should be verified in IEEE Xplore/Scopus before citing.

**Standards and specifications**
1. NIST, *FIPS 205: Stateless Hash-Based Digital Signature Standard*, 2024.
2. NIST, *FIPS 180-4: Secure Hash Standard*, 2015.
3. NIST, *FIPS 203 (ML-KEM)* and *FIPS 204 (ML-DSA)*, 2024.
4. NIST, *IR 8547 (initial public draft): Transition to Post-Quantum Cryptography Standards*, 2024 (the downloaded file is marked withdrawn by NIST; check the current version).
5. NIST, *SP 800-208: Stateful Hash-Based Signature Schemes*, 2020.
6. Bernstein et al., *SPHINCS+ specification (round 3.1)* and *The SPHINCS+ Signature Framework*, CCS 2019.
7. RISC-V International, *RISC-V Cryptography Extensions, Volume I: Scalar & Entropy Source Instructions*, v1.0.1; and the RISC-V Unprivileged ISA manual.
8. C. Wolf, *PicoRV32* (GitHub, YosysHQ) and its PCPI documentation.

**SLH-DSA / SPHINCS+ hardware and co-design**
9. Deshpande et al., *SPHINCSLET: An Area-Efficient Accelerator for the Full SPHINCS+ Digital Signature Algorithm*, ACM TECS 2025 (reported).
10. M.-J. Saarinen, *Accelerating SLH-DSA by Two Orders of Magnitude with a Single Hash Unit* (SLotH), ePrint 2024/367 and NIST PQC conference 2024.
11. Karl, Schupp, Sigl, *The Impact of Hash Primitives and Communication Overhead for Hardware-Accelerated SPHINCS+*, COSADE 2024; ePrint 2023/1767; extended in ACM TECS.
12. Amiet, Curiger, Zbinden, *FPGA-based Accelerator for Post-Quantum Signature Scheme SPHINCS-256*, TCHES 2018.
13. Amiet, Leuenberger, Curiger, Zbinden, *FPGA-based SPHINCS+ Implementations: Mind the Glitch*, IEEE DSD 2020.
14. Fraunhofer AISEC, *To Be, or Not to Be Stateful: Post-Quantum Secure Boot using Hash-Based Signatures*, ePrint 2022/1198 (ASHES 2022).
15. Wang et al., *XMSS software/hardware co-design on a RISC-V embedded processor*, SAC 2019 / ePrint 2018/1225.
16. *Ascon-Sign2*: RISC-V hardware/software co-design for SPHINCS+ with Ascon (ePrint; number to be verified).

**RISC-V crypto extensions and hash accelerators**
17. Cheng, Großschädl, Marshall, Page, Pham, *RISC-V Instruction Set Extensions for Lightweight Symmetric Cryptography*, TCHES 2023.
18. Marshall et al., *The design of scalar AES instruction set extensions for RISC-V*, TCHES 2021.
19. *Crypto-RV* (arXiv 2602.04415); *SAILOR* (arXiv 2602.24166); *CryptRISC* (arXiv 2602.20285); *Microarchitecture Design and Benchmarking of Custom SHA-3 Instruction for RISC-V* (arXiv 2508.20653, IEEE ISVLSI 2025).
20. Lee, Kim, Kim, *RISC-V ISA extension and crypto-processor for NIST PQC standards* (PMC10708755).
21. Schöffel, *Code-based Cryptography in IoT: A HW/SW Co-Design of HQC* (arXiv 2301.04888).

**Software, parameters and security**
22. Kannwischer et al., *pqm4: Testing and Benchmarking NIST PQC on ARM Cortex-M4*, ePrint 2019/844.
23. Kölbl et al., *A note on SPHINCS+ parameter sets*, NIST PQC conference 2024; and the 2025 generalised-hypertree parameter paper (ePrint 2025/2236).
24. Intel, *Optimization for SPHINCS+ using Intel instructions*, NIST PQC conference 2022.
25. Genêt, *On Protecting SPHINCS+ Against Fault Attacks*, TCHES 2023.
26. *SLasH-DSA: Breaking SLH-DSA Using an Extensible End-To-End Rowhammer Framework* (arXiv 2509.13048).

**Motivation and background**
27. Shor (1994/1997), *Polynomial-Time Algorithms for Prime Factorization and Discrete Logarithms on a Quantum Computer*; Grover (1996), *A fast quantum mechanical algorithm for database search*.
28. Gidney and Ekerå, *How to factor 2048 bit RSA integers in 8 hours using 20 million noisy qubits* (2019); Gidney, *How to factor 2048 bit RSA integers with less than a million noisy qubits* (2025).
29. Mosca, *Cybersecurity in an era with quantum computers: will we be ready?*, ePrint 2015/1075.
30. Surveys: *Post-Quantum Cryptography for IoT: Performance and Optimization* (arXiv 2401.17538); *PQC and Quantum-Safe Security: A Comprehensive Survey* (arXiv 2510.10436); *Comparative Performance Analysis of NIST PQC Standards* (arXiv 2606.15744).
31. G. M. Amdahl, *Validity of the single processor approach to achieving large scale computing capabilities*, AFIPS 1967.


## Phase 0–1 status update

Phase 0 and Phase 1 are done, except the literature check (0.7). The Vivado and board work was finished later (see the FPGA status update below). Full details and data: `docs/PHASE0_1_REPORT.md`. The three facts that change the plan:

1. **Real workload, honest baseline.** SLH-DSA-SHA2-128s verify takes 41.4M cycles (software), 20.4M with real Zbb/Zknh (S1) and 9.7M with the current XSHA256 (S2), all Clang -O2. The accelerator is **4.3–5.7× over software and 2.1–2.5× over S1**; 128f gives the same picture. The old 29–47× figure was an isolated-compression micro-benchmark. (An earlier version of this section said 3.1× / 1.7×; that was distorted by a naive `memcpy` in my runtime and is corrected in `docs/PHASE2_REPORT.md`.)
2. **The seed-block replay costs half of S2's hardware work** (2,158 of 2,229 calls). S3 (midstate restore) is therefore the first and best-justified new instruction.
3. **The SoC now fits the XC7A35T on paper**: 32 RAMB36E1 + about 3.8k logic LUTs (Yosys estimate; since confirmed with Vivado, see below), after the RAM was rewritten as inferable block RAM.


## Phase 2 status update (S3 done)

Phase 2 is done; the Vivado numbers are in the FPGA status update below. Details and data: `docs/PHASE2_REPORT.md`.

* **New instructions** `savemid`, `loadmid`, `load2` and a byte-swap flag are in RTL with a mutation-tested proof (6/6 proofs pass; old firmware cycle-identical).
* **Per compression call** (Clang -O2): 982 cycles from the midstate versus 2,275 for S2 and 16,183 for software.
* **End to end** (verify): S3 is **6.1–8.6× over software, 3.0–3.8× over the standard Zbb/Zknh instructions, 1.4–1.5× over S2**, on both 128s and 128f and both compilers (full 4×2×2 matrix, 0 fallbacks).
* **Where the time goes now:** after S3 the hash is only about 15–25% of the time; `memcpy` of ADRS/node bytes into hash blocks is the largest remaining cost (profile in `experiments/fips205/`). This is the measured case for Phase 3 (block assembler and chain engine).
* **Cost:** +611 LUTs / +293 FFs on the XSHA256 unit (+25% LUTs, Yosys estimate).
* **Lesson:** report a profile with each end-to-end number; fix the baseline runtime first (a naive `memcpy` had hidden half of the gain).


## FPGA status update (27 December 2026)

> Written before Phase 3. "Current" below means the sliding-window design without the engine.

The SoC runs on a Basys 3, built with Vivado 2017.4. Full evidence table: `docs/FPGA_RUNBOOK.md`, section 5.

* **Clock and area:** the first version (indexed schedule) met timing at 50 MHz with 4,106 LUTs. The current version (sliding-window schedule) meets timing at **83.3 MHz with 3,364 LUTs**, 32 BRAM tiles and no DSPs. 90.9 MHz misses by 0.097 ns.
* **Board runs at 50 MHz (indexed schedule):** verify, sign and keygen for 128s and 128f pass on all four backends. S3 signing is **6.6× over software and 3.2× over Zbb/Zknh** (128s: 122 s against 810 s).
* **Board runs at 83.3 MHz (current design):** selftest and 128s verify pass with unchanged cycle counts; S3 verify takes 0.082 s.
* **Still open:** sign, keygen and 128f at 83.3 MHz; measured power; 192/256-bit parameter sets; the literature check (0.7). Phase 3 (S4 and S5) has been done since.


## Phase 3 status update (28 December 2026)

S4 (block assembler) and S5 (WOTS+ chain engine) are in RTL and have run on the Basys 3. Details: `docs/PHASE3_REPORT.md`.

* **Clock and area:** 90.9 MHz meets timing (WNS +0.315 ns); 100 MHz misses by 0.788 ns. The SoC uses 4,064 LUTs, 2,906 flip-flops and 32 BRAM tiles, about 700 LUTs more than without the engine.
* **Signing on S5:** 7.71 s for 128s and 0.39 s for 128f. In cycles that is 58× and 55× faster than software, 28× and 27× faster than Zbb/Zknh, and 8.7× and 8.2× faster than S3.
* **Correctness:** all four Phase 3 images pass on the board, including sign and keygen against the known-answer data. The new proof (7 of 7) is mutation-tested.
* **What limits speed now:** CPU work outside the hash. Signing costs about 334 cycles per hash (128f), against 87 in the engine. Multi-block `T_l` is still in software.
* **Still open:** tamper rejection on S4 and S5; 128s sign and keygen on S4; measured power; 192/256-bit parameter sets; the literature check (0.7), with SLotH as the closest prior work.
