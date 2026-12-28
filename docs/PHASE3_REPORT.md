# Phase 3 report: SLH-DSA block assembler (S4) and WOTS+ chain engine (S5)

**Status: simulation and Yosys only. Not yet built in Vivado, not yet run on the board. Local branch `phase3-local`, not pushed.**

## 1. Why
After S3 the hash itself was only about 15–25% of the time: the profile (`experiments/fips205/profile_s3_128s_clang.txt`) put 46% in `memcpy`, 24% in the compression dispatcher and 10% in `memset`. The library assembles every F/PRF/H input byte by byte (22-byte compressed address, message, 0x80, zeros, length) and each WOTS+ chain step repeats this. A faster hash instruction cannot fix that; the block assembly has to move into hardware.

## 2. What was built
**Hardware** (`rtl/pcpi/slh_engine.sv`, instantiated in `xsha256_pcpi.sv`, new `custom-1` opcode 0x2B; the verified SHA-256 core is reused unchanged):
* `slh.adrs` (3 instructions): the 22-byte ADRSc; `slh.msg`: 16 or 32 message bytes.
* `slh.go rs1 = first hash address, rs2 = steps`: runs `steps` chained hashes from the saved PK.seed state (MID). Per step the engine builds the 64-byte block (ADRSc, message, 0x80, zeros, length 0x330 or 0x3B0, hash address incremented), runs loadmid, 16 loads, 64 rounds, 4 reads and feeds the result back as the next message. One step = 87 cycles, measured.
* `slh.out`: reads the 16-byte result (optionally byte-swapped to memory order).
* F, PRF (same shape as F), H (32-byte message) and a whole `chain()` are covered. Only n = 16 (128s/128f); other sets fall back to software.
* Clock fix included: the SHA-256 message schedule is a sliding window (commit already on `main`).

**Software**: four one-line hook calls inserted into a *patched copy* of the vendored `slh_sha2.c` at build time (the vendored file is unmodified; hooks are compiled only with `-DSLH_HW_ENGINE` and active only for backends S4/S5). The hook computes ADRSc with word shifts and returns 0 (library code runs) unless n = 16 and the engine's MID equals this context's PK.seed state.
* S4: F/PRF/H use the engine, a chain is a software loop of single-step engine calls.
* S5: a whole chain is one `slh.go`.

## 3. Evidence
| Check | Result |
|---|---|
| Proof 7 (`tb_proof_slh`): 42 chain runs (0,1,2,3,7,15,16 steps, 16-bit hash-address rollover, byte-swap modes), 20 H cases, MID untouched, ordinary instructions after engine use | **PASS** against a golden model that builds the hash input byte by byte and uses the FIPS 180-4 model |
| Mutation test of proof 7 (6 planted engine bugs: wrong length, hash address not incremented, wrong pad position, wrong address word, no loadmid between steps, plus a no-op control) | 5 real bugs **caught**, control passes |
| Full proof suite 7/7, tb_sha, tb_pcpi | **PASS** |
| Regression: S3 firmware built without the hooks | **6,808,734 cycles, identical to before**: S0–S3 behaviour is unchanged |
| End-to-end: real FIPS 205 signature verified through the engine (`valid=1`, 0 fallbacks) | 128s and 128f, S4 and S5 |
| End-to-end: **signature generation on S5 equals the known-answer signature byte for byte**, key generation equals the KAT key | 128f (`valid=1`) |

## 4. Results (RTL simulation, Clang -O2, cycle counts; times at 83.3 MHz are cycles / clock, not measured)
| | S0 SW | S1 Zbb/Zknh | S2 | S3 | S4 | **S5** |
|---|---|---|---|---|---|---|
| 128s verify | 41,379,953 | 20,434,040 | 9,686,739 | 6,808,734 | 1,464,411 | **1,200,703** |
| 128f verify | 117,202,558 | 57,221,507 | 26,440,374 | 18,198,992 | n/a | **3,112,741** |
| 128f sign | 1,944,568,080 | 943,515,067 | 441,426,257 | 292,135,157 | n/a | **35,576,834** |
| 128f keygen | 82,406,609 | 39,481,113 | 17,715,189 | 11,550,672 | n/a | **1,199,310** |

(S0–S3 columns are the board measurements from `experiments/fpga/`; S4/S5 are simulation.)
* S5 vs S3: 128s verify 5.7x, 128f verify 5.8x, 128f sign 8.2x, 128f keygen 9.6x.
* S5 vs software (S0): 128s verify 34x, 128f verify 38x, 128f sign 55x, 128f keygen 69x. S5 vs the standard Zbb/Zknh instructions (S1): 17x / 18x / 27x / 33x.
* 128f signing at 83.3 MHz would be about 0.43 s (S5), against 5.84 s at 50 MHz on S3 measured on the board.
* **128s sign and keygen on S5 were not simulated** (about 0.7 G cycles, hours in RTL simulation); they are for the board. A hash-count extrapolation gives roughly 8–9 s for a signature at 83 MHz. That is an estimate, not a result.
* Per hash, S5 spends about 334 cycles in signing (35.6M / 106.5k) against 87 for the engine itself: the rest is CPU work outside the hash (WOTS+ checksum, tree traversal, address updates, WOTS public-key compression T_l which is multi-block and not accelerated). The next bottleneck is that software, not the hash.

## 5. Area (Yosys estimate, not Vivado)
XSHA256 unit: S3 3,050 LUT / 1,371 FF, with engine 2,983 LUT / 2,045 FF (the sliding-window schedule removed more LUTs than the engine added; the engine adds about 670 FFs for the address/message registers). Vivado numbers are still needed.

## 6. Position against published work (web search, snippets only; not yet read in full)
* **SLotH** (Saarinen, IACR ePrint 2024/367): hardware SHA-256/SHA-512/Keccak cores with drivers on a small RISC-V control core, handles SLH-DSA padding formats and iterative hashing, all 12 parameter sets, ASIC-style area (kGE). **This is the closest prior work and overlaps the idea of in-hardware padding and iterated hashing.** Our differences to state honestly: (a) a tightly coupled ISA extension on a core that fits a Basys 3, not a memory-mapped peripheral, (b) an incremental ladder S0..S5 measured on the same core and library, including the standard Zbb/Zknh instructions as baseline, (c) real-board wall-clock measurements, (d) only n = 16 so far. SLotH covers more parameter sets; no claim of beating it should be made without running its code or reading its numbers.
* SPHINCSLET (area-efficient SLH-DSA FPGA accelerator, Artix-7, 6K–15K LUTs for SHA2): a standalone accelerator, not an ISA extension.
* RVSLH (CityU HK): custom RISC-V instructions, but for Keccak/SHAKE variants.
* XMSS on RISC-V with SHA-256 accelerators, SPHINCS+/LMS/XMSS flexible WOTS accelerators: related for the chain engine.
* **The earlier claim "no work exists" must not be made.** The defensible novelty is the combination: SHA-256 ISA ladder on a small RISC-V core, measured end to end on an FPGA with the standard-instruction baseline, plus the savemid and block-assembler/chain-engine instructions.
* Next step for the literature work: read SLotH, SPHINCSLET, RVSLH in full and build a comparison table (platform, parameter sets, signing time, area).

## 7. Limits and open items
* **Vivado timing of the new engine is unknown**: the engine adds a block-word multiplexer and a 32-bit address adder; it may or may not keep 83.3 MHz. Needs your Vivado run.
* Only n = 16. Multi-block T_l (WOTS public-key compression, 560 bytes) and H_msg/PRF_msg are still in software.
* Not side-channel hardened (secret-dependent chain lengths in signing; constant-time was never a goal here).
* Software cross-check remains the library's own verify + the KAT; no separate golden check of the hook's ADRS shift logic beyond end-to-end KAT equality (which would fail on any error).
* The hook path in the S3 backend adds about 26k cycles (0.4%) to a 128s S3 verify when built with `-DSLH_HW_ENGINE` (6,834,981 vs 6,808,734); the S0–S3 numbers above use builds without the hooks.
