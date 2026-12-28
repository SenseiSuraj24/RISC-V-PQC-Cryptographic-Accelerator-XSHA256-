# Paper outline (study framing)

> **Update (28 December 2026): the paper is written** (`paper/manuscript/paper.tex`, readable copy in `paper.md`). Where this outline and the paper differ, the paper is right. Two changes of framing after reading Wang et al. (SAC 2019) in full: the step-by-step ladder and the midstate restore (contributions 1 and 2 below) are **not claimed as new ideas**. See the top of `docs/RELATED_WORK.md`.

Framing decided after the SLotH comparison (`docs/RELATED_WORK.md`): this is a **measurement study of an incremental SHA-256 instruction-set ladder for SLH-DSA on a small RISC-V core, validated on real hardware**, not a claim of the fastest or first accelerator.

> **Update after Wang et al. (SAC 2019, ePrint 2018/1225) was read in full (see the top of `docs/RELATED_WORK.md`).** A step-by-step accelerator ladder on a RISC-V core, including a stored first-block (midstate) and a WOTS chain unit, already exists for XMSS. So "a measured ladder" and "restoring the seed state" are **not** new ideas and contributions 1 and 2 below must be reworded: what remains ours is SLH-DSA (FIPS 205) instead of XMSS, custom instructions instead of a bus peripheral, the standard Zbb/Zknh baseline on the same core, and the per-level cycle and instruction breakdown, all board-verified. Steps 1 (S4 128s board run) and 2 (per-level Vivado area) are done; power (step 3) and the SLotH re-run (step 4) are still open. The manuscript itself now lives in `paper/`; this outline is the earlier plan.

## Working title options
* "How much hardware does SLH-DSA need? An instruction-set ladder from software to a chain engine on a low-cost FPGA RISC-V core"
* "Measuring where the cycles go: SHA-256 extensions for SLH-DSA on PicoRV32, from Zknh to a WOTS+ chain engine"

## One-sentence thesis
On a small RISC-V core, speeding up the SHA-256 compression alone gives about 6x for SLH-DSA; the remaining gap is block formatting and iteration, and moving those into hardware gives up to 70x (keygen) over software on a Basys 3, at 4.1k LUTs, while still being 3.3x to 4.5x short of the best published dedicated accelerator (SLotH) because the CPU work around the engine remains.

## Contributions we can defend (each is backed by a file)
1. A **measured S0..S5 ladder** (software, standard Zbb/Zknh, a baseline SHA-256 ISA, + midstate/load2/byte-swap, + block assembler, + chain engine) on one core, one library, one compiler; board-verified with known-answer tests for verify, sign and keygen. Data: `docs/RESULTS_TABLES.md` (generated from `experiments/fpga/*.csv`).
2. **Finding 1: a SHA-256 ISA without a chaining-value restore wastes half its hashing** on SLH-DSA (replay of the PK.seed block for 97% of calls); the minimal fix is two instructions (savemid/loadmid). Data: `docs/PHASE0_1_REPORT.md`, `docs/PHASE2_REPORT.md`.
3. **Finding 2: after the hash is fast, the library's byte-wise block assembly dominates** (46% memcpy, 10% memset in the S3 profile). Data: `experiments/fips205/profile_s3_128s_clang.txt`.
4. **Finding 3: with a block assembler and chain engine the hash is only a quarter of the remaining time** (S5 profile: 25% engine, 33% CPU work around engine calls, 14% copies). Data: `experiments/fips205/profile_s5_128f_sign_clang.txt`, `docs/PHASE4_PLAN.md`.
5. **Measurement hygiene as a result**: the old "29x" depended on the compiler (29-47x for identical hardware); a naive runtime hid half the gain (74% of cycles in my `memcpy`/`__mulsi3`); cycle counts differ by a few cycles between images; GCC vs Clang changes ladder ratios. Data: `docs/PHASE0_1_REPORT.md`, `docs/PHASE2_REPORT.md`.
6. **Hardware cost on the board** (Vivado 2017.4, post-route): 4,064 LUTs / 2,906 FFs / 32 BRAM / 0 DSP, 90.9 MHz met, 0.195 W (estimate). Data: `experiments/synthesis/basys3_phase3/`.
7. **Open, reproducible artefact** with seven per-instruction proofs (two mutation-tested), scripts, prebuilt images and board logs.

## What the paper must not claim
* First or fastest SLH-DSA accelerator, or "no prior work". SLotH exists and is faster in cycles (3.3x-4.5x) and covers all 12 parameter sets.
* Power or Fmax as measured numbers (power is Vivado's estimate; 90.9 MHz is the highest clock tried that met timing, not Fmax).
* 192/256-bit speed-ups (not implemented).
* Side-channel security (not addressed; SLotH shows CPU-side hashing leaks SK.seed, which is a limitation of our design that must be stated).

## Section plan
1. **Introduction**: PQC migration, SLH-DSA/FIPS 205, why embedded hash-based signatures, research question ("how much hardware, and where?").
2. **Background**: SLH-DSA structure (WOTS+, XMSS, FORS), SHA2 instantiation, the PK.seed midstate trick; PicoRV32 PCPI; Zbb/Zknh.
3. **Related work**: from `docs/RELATED_WORK.md` (SLotH, SPHINCSLET, RVSLH, Crypto-RV, OpenTitan SHA2+, XMSS/LMS accelerators). *Must read the unread ones before submission.*
4. **Design**: the ladder (Table: instruction, what it removes, area), S3 instructions, S4/S5 engine, how the library is hooked (patched copy at build time).
5. **Methodology**: compiler/flags, KAT validation, cycle counters, PC-sampling profile, what is simulated vs measured, the measurement pitfalls in contribution 5.
6. **Results**: cycle tables (verify/sign/keygen x 128s/128f x S0..S5), instruction counts, CPI, profiles before/after, wall-clock on the board, area/timing/power.
7. **Discussion**: where the cycles go (stacked bars per level), what a better core would change (instruction counts as the core-independent metric), comparison with SLotH (cycles, area, honest caveats), threats to validity.
8. **Conclusion and future work**: persistent hardware context, fused PRF+chain, T_l in hardware, 192/256, side-channel protection, measured power.

## Figures and tables to produce (with the data source)
| item | source | status |
|---|---|---|
| Table: ladder definition (instructions, area delta) | `docs/PHASE2_REPORT.md`, `experiments/synthesis/` | done: `experiments/synthesis/ladder_vivado/` |
| Table: cycles, verify/sign/keygen, 128s and 128f | `docs/RESULTS_TABLES.md` | done, every cell measured on the board |
| Table: instruction counts and CPI | same | done |
| Figure: speed-up ladder (log-scale bars) | same | to draw |
| Figure: cycle breakdown stacked bars for S0, S3, S5 | `experiments/fips205/cycle_breakdown_128s_verify.md` | data done, figure to draw |
| Table: SLotH comparison | `docs/RELATED_WORK.md` | done (published numbers only) |
| Table: Vivado area/timing/power | `experiments/synthesis/basys3_phase3/` | done; power is an estimate |
| Figure: block diagram of the SoC and the engine | to draw | to draw |

## Gaps to close before writing the final text (owner)
| gap | owner | effort |
|---|---|---|
| Measure board power (USB power meter, idle vs running S5 sign) | you | 15 min |
| ~~Run `p3_full_128s_s4.mem` on the board~~ | done, 28 December 2026: `experiments/fpga/p3_full_128s_s4.csv` | done |
| ~~S0 profile (stacked-bar baseline)~~ | done for 128s verify at S0/S3/S5: `experiments/fips205/cycle_breakdown_128s_verify.md` | done |
| Read the not-yet-read related papers (Trident, RVSLH, SHA2+ for OpenTitan). XMSS on RISC-V and SPHINCSLET are done | me | medium; RVSLH is paywalled (IEEE) and needs your access |
| Run SLotH's open-source simulation on our KAT to replace published numbers with a re-measurement | blocked in this environment (running third-party build scripts was not permitted); you can run `make veri` in `slh-dsa/sloth` with a RISC-V toolchain and Verilator and send the output | 1 hour |
| ~~Per-level Vivado area~~ | done, 28 December 2026: `experiments/synthesis/ladder_vivado/` | done |
| First real CI run on GitHub | you push, I fix | small |
| Decide target venue and page limit | you | decision |
