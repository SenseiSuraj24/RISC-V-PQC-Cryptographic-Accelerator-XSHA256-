# Phase 2 report: S3 instructions (midstate register, `load2`, byte-swap flag)

All cycle counts are from the RTL simulation of the full SoC (PicoRV32 + XSHA256 + Zbb/Zknh PCPI), one valid SLH-DSA verification per cell, 0 software fallbacks everywhere. Area numbers in sections 1 to 8 are Yosys 0.33 `synth_xilinx` estimates, not Vivado results. **Board and Vivado results were added later: see section 9.**

## 1. What was added

| Instruction | Encoding (custom-0, opcode 0x0B) | Meaning |
|---|---|---|
| `sha256.savemid` | funct3 = 101 | MID ← chaining value H0..H7 |
| `sha256.loadmid` | funct3 = 110 | H0..H7 ← MID (only between blocks) |
| `sha256.load2`   | funct3 = 111, rs1, rs2 | load rs1 then rs2 as the next two message words |
| byte-swap flag | funct7[0] = 1 on `load`, `load2`, `getstate` | swap the operand / returned word (SHA-256 is big-endian, RV32I memory is little-endian and has no `rev8`) |

`funct7 = 0` keeps the old behaviour bit for bit (the five existing proofs still pass unchanged). Why: the S2 instructions cannot restore a chaining state, so every SLH-DSA call that starts from the cached `PK.seed` midstate had to replay the seed block (2 hardware compressions instead of 1). `savemid`/`loadmid` remove the replay, `load2` halves the load instructions, and the swap flag removes about 40 software instructions per block.

Files: `rtl/sha256/sha256_core.sv` (256-bit MID register, two commands), `rtl/pcpi/xsha256_pcpi.sv` (decoder, a 2-cycle `load2` sequence, swap muxes), `software/sha256_rv32/xsha256_isa.h` (intrinsics), `software/fips205_rv32/backend.c` (backend S3).

## 2. Verification

`testbench/proof/tb_proof_s3.sv` (proof 6 of 6 in `make proof`): 40 randomised trials against an independent FIPS 180-4 golden model. Each trial hashes a random seed block, saves it, pollutes the datapath with unrelated hashing and `init`, restores, hashes two different data blocks from the restored state, and checks every output word, alternating plain and byte-swapped modes. It also checks: `savemid` leaves H unchanged, `loadmid` is reusable and leaves MID unchanged, `init` does not clear MID, `load` and `load2` are equivalent, reset sets MID to the IV, and every new instruction takes one PCPI cycle (`getstate` handshake unchanged).

**The proof was mutation-tested.** I planted five bugs in copies of the RTL (swapped words in `loadmid`, `savemid` as a no-op, `load2` words in the wrong order, second `load2` word not byte-swapped, `getstate` swap ignored). All were caught. The first version of the proof did *not* catch the byte-swap bug because a static initialiser (`bit sw = t[0]`) ran once, so the swapped mode was never exercised; the mutation test exposed it and it is fixed. The old C1–C4 firmware still gives C4 = 439 cycles.

## 3. Cost of one compression call (selftest, Clang -O2, cycles)

| Case | S0 software | S2 | S3 |
|---|---|---|---|
| continuation block (state already in accelerator) | 16,179 | 1,877 | **978** |
| block from the cached seed midstate | 16,183 | 2,275 (replays seed) | **982** |
| first block from the IV (incl. bookkeeping) | 16,183 | 2,152 | 2,271 |

A midstate block is now 2.3× cheaper than S2 and 16× cheaper than software. The IV-start case is slightly slower than S2 (extra seed detection and `savemid`), but it occurs once per key.

## 4. End-to-end SLH-DSA verification

Raw data: `experiments/fips205/verify_cycles.csv`, produced by `scripts/run_verify_matrix.sh`.

| Parameter set | Compiler | S0 software | S1 Zbb/Zknh | S2 XSHA256 | S3 | S1/S0 | S2/S0 | S3/S0 | S2/S1 | S3/S1 |
|---|---|---|---|---|---|---|---|---|---|---|
| SHA2-128s | Clang 18 -O2 | 41,379,957 | 20,434,040 | 9,686,743 | 6,808,734 | 2.03× | 4.27× | 6.08× | 2.11× | 3.00× |
| SHA2-128s | GCC 13.3 -O2 | 50,570,896 | 22,610,320 | 9,183,629 | 6,202,370 | 2.24× | 5.51× | 8.15× | 2.46× | 3.65× |
| SHA2-128f | Clang 18 -O2 | 117,202,558 | 57,221,503 | 26,440,374 | 18,199,005 | 2.05× | 4.43× | 6.44× | 2.16× | 3.14× |
| SHA2-128f | GCC 13.3 -O2 | 143,752,461 | 63,684,109 | 25,225,386 | 16,689,704 | 2.26× | 5.70× | 8.61× | 2.52× | 3.82× |

Headline: on a real FIPS 205 verification, S3 is **6.1–8.6× faster than software and 3.0–3.8× faster than the standard Zbb/Zknh instructions**, for 1.4–1.5× over S2.

## 5. Correction to the Phase 0–1 numbers (important)

`docs/PHASE0_1_REPORT.md` first reported S2 as only 3.1–4.0× over software and 1.7–2.0× over S1. Those figures were **too pessimistic**. A PC-sampling profile (`scripts/pc_profile.py`, testbench `+pcprof=`) showed that 74% of all cycles were in `memcpy`/`memset`, i.e. in my freestanding runtime (`software/rt/rt.c`), which copied byte by byte unless pointer *and* length were 4-aligned, plus a multiply routine that looped over the larger operand. That library glue is identical for every backend, so it diluted the hardware gain. After replacing them with word-wise `memcpy`/`memset` and a better `__mulsi3` (what any real C library does) the whole matrix was re-run; the table above is the final, consistent data set for all four backends. The corrected Phase 0–1 figures are S2/S0 = 4.3–5.7× and S2/S1 = 2.1–2.5×.

Lesson recorded for the paper: report a profile with every end-to-end number, and fix the baseline's runtime before comparing.

## 6. Where the time goes now (profile, 128s verify, S3, Clang -O2)

`experiments/fips205/profile_s3_128s_clang.txt`: `memcpy` 46%, the compression dispatcher 24% (including the hardware compressions themselves), `memset` 10%, the chain loop 5%, 64-bit division 3%. The hash dispatcher is 1.18M of about 7.2M cycles in this profiled build. **After S3 the bottleneck is no longer the hash; it is the library moving bytes into hash blocks** (ADRS and node copies, padding). That is exactly what S4 (block assembler with auto-padding) and S5 (chain engine) are meant to remove, so the roadmap's next phase is now supported by measurement rather than by argument. The profile run itself costs about 5% (cycle-counter reads).

## 7. Area cost (Yosys 0.33, Artix-7 mapping; estimates)

| Unit | LUTs | FFs |
|---|---|---|
| XSHA256 unit, S2 (same flow) | 2,439 | 1,078 |
| XSHA256 unit, S3 | 3,050 (+611, +25%) | 1,371 (+293) |
| Whole SoC with S3 and the Zbb/Zknh baseline | 5,043 | 2,209 (+32 RAMB36E1) |

The 293 extra flip-flops are the 256-bit MID register plus control; the extra LUTs are mostly the 8×32 restore multiplexer. This is acceptable (the XC7A35T has 20,800 LUTs) but it is a clear target if the area budget later matters: a distributed-RAM or write-through MID would remove most of it. Vivado numbers are in section 9.

## 8. Limits and open items

* Software policy: the seed block is detected heuristically (words 8..15 zero); the policy only affects speed, never correctness (classification is by state equality, validated by `BACKEND_CHECK` builds: S3 128s verifies and rejects a tampered signature).
* Simulation covers verify only; signing and keygen (up to 4 × 10¹⁰ cycles) were run on the board instead, see section 9.
* Single MID register: a second concurrent seed (e.g. two keys) would thrash it; the software falls back to a one-time replay that re-saves MID.
* Gate G2 (S3 must reduce per-call cost enough to matter): passed (2.3× per call, 1.4–1.5× end to end).

## 9. Update (27 December 2026): Vivado and board results

Vivado 2017.4 on a Basys 3 (XC7A35T), Clang images. Details, limits and evidence: `docs/FPGA_RUNBOOK.md`, section 5.

| Whole SoC, post-route | Indexed schedule | Sliding-window schedule (current) |
|---|---|---|
| Highest clock that met timing | 50 MHz | 83.3 MHz |
| LUTs / FFs / BRAM tiles / DSPs | 4,106 / 2,276 / 32 / 0 | 3,364 / 2,272 / 32 / 0 |
| of which the XSHA256 unit (hierarchical report) | 2,214 LUTs / 1,385 FFs | 1,466 LUTs / 1,370 FFs |
| Workloads run on the board | selftest; verify, sign and keygen for 128s and 128f | selftest, 128s verify |

* **Verify:** the board gives the same cycle counts as a simulation of the same image (compared for the selftest and 128s verify). The counts in section 4 come from an older firmware build and differ by up to 17 cycles.
* **Sign and keygen (indexed schedule, 50 MHz):** S3 is 6.6× (128s) and 6.7× (128f) faster than software for signing and 7.1× for keygen; against Zbb/Zknh it is 3.2× and 3.4×.
* **GCC results** in section 4 remain simulation only.
* Yosys and Vivado LUT counts are not directly comparable.
