# Phase 0–1 report: trustworthy foundation and a faithful FIPS 205 workload

Status as of this commit. Everything below was produced by scripts in this repository; "measured" means cycle counts from the RTL simulation of the full SoC (PicoRV32 + XSHA256 PCPI), not estimates. No Vivado is available in the authoring environment, so nothing here is a post-place-and-route result.

> **Update (27 December 2026):** this report is a snapshot of Phases 0–1. Vivado, the Basys 3 top level, the board runs (including signing and key generation) and CI have since been completed. See `docs/FPGA_RUNBOOK.md` for the results. Items below marked "done since" were open when this was written.

## Phase 0 — foundation

| Item | Result |
|---|---|
| PicoRV32 dependency | `external/picorv32` is now a real submodule (`.gitmodules`, upstream `YosysHQ/picorv32`, pinned to the recorded gitlink). Previously the gitlink had no `.gitmodules` and the directory was empty. |
| Simulator | Icarus Verilog 14 (development) is required; apt's v12 cannot compile the testbenches. `scripts/bootstrap_ubuntu.sh` builds a pinned commit; `Dockerfile` and `.github/workflows/ci.yml` use it. The CI workflow has since run and passed on GitHub; **the Dockerfile has not been run**. |
| Compiler dependence (roadmap F1) | 8-way matrix, `experiments/cycle_counts/toolchain_matrix.csv`. C4 speed-up ranges 29×–47× purely from compiler/flags (see ROADMAP F1). GCC 13.3 `-O2` reproduces the course report's C3 exactly. |
| RAM does not fit (roadmap F3) | Fixed. RAM is now `rtl/soc/soc_ram.sv` (inferable block RAM). Yosys 0.33 `synth_xilinx`: SoC = **32 RAMB36E1, 3,848 logic LUTs, 1,883 FFs, 235 CARRY4, 0 DSP** (`experiments/synthesis/soc_artix7_bram_*`). Previously ≈16k LUTs-as-memory. Cycle-exact check: old C1–C4 firmware gives identical results (3,641,825 total cycles, C4 = 439 with Clang -O2). This is a Yosys estimate, not Vivado. |
| Board | `fpga/basys3/constraints/basys3.xdc` (pins from Digilent's MIT-licensed master XDC). The top-level wrapper with UART was written later (`fpga/basys3/fpga_top.sv`). |
| Reproducible sim | `scripts/run_fw_sim.sh <firmware.hex> [max_cycles]`; the testbench takes `+firmware=` and `+maxcycles=`. |

## Phase 1 — faithful FIPS 205 workload

* `software/fips205/`: vendored `pq-code-package/slhdsa-c` @ `4d41884` (unmodified; see `VENDOR.md`). Passes NIST ACVP quick coverage on the host (214/214).
* `software/fips205_rv32/`: freestanding RV32I port. All SHA-256 compressions in the library go through one hook, `sha2_256_compress`, which `backend.c` dispatches to either the software compression (S0, with the library's PK.seed midstate caching) or the XSHA256 instructions (S2).
* **S2 limitation found**: XSHA256 has no instruction to restore an arbitrary chaining state (`init` resets to the IV only). A call that starts from the cached PK.seed midstate must therefore replay the 64-byte seed block first: 2 hardware compressions where software needs 1. This is quantified below and is the motivation for the planned S3 instruction.
* Known-answer data (`kat_data.h`) is generated deterministically on the host by `scripts/gen_fips205_kat.sh` for SHA2-128s and SHA2-128f; the firmware verifies the real signature and checks that a tampered signature is rejected.

### Measured results (RTL simulation of the full SoC, one signature verified)

> **Correction (Phase 2).** The first version of this section reported 3.1–4.0× (S2 vs S0) and 1.7–2.0× (S2 vs S1). Those numbers were distorted by a naive `memcpy`/`memset`/`__mulsi3` in my freestanding runtime, which took 74% of all cycles identically in every backend (found by the PC profiler added in Phase 2). They were re-measured with an optimised runtime; the final data are in `experiments/fips205/verify_cycles.csv` and `docs/PHASE2_REPORT.md`, and the old values are superseded.

Final numbers (cycles, one verification, valid signature, 0 software fallbacks in every run):

| Parameter set | Compiler | S0 software | S1 Zbb/Zknh | S2 XSHA256 | S1 vs S0 | S2 vs S0 | **S2 vs S1** |
|---|---|---|---|---|---|---|---|
| SHA2-128s | Clang 18 -O2 | 41,379,957 | 20,434,040 | 9,686,743 | 2.03× | 4.27× | **2.11×** |
| SHA2-128s | GCC 13.3 -O2 | 50,570,896 | 22,610,320 | 9,183,629 | 2.24× | 5.51× | **2.46×** |
| SHA2-128f | Clang 18 -O2 | 117,202,558 | 57,221,503 | 26,440,374 | 2.05× | 4.43× | **2.16×** |
| SHA2-128f | GCC 13.3 -O2 | 143,752,461 | 63,684,109 | 25,225,386 | 2.26× | 5.70× | **2.52×** |

(Compression calls: 2,229 for 128s and 6,383 for 128f. S2 executes 4,387 / 12,553 hardware compressions because 2,158 / 6,170 calls replay the seed block.)

What this says:

1. **The end-to-end gain of the S2 accelerator on a real FIPS 205 workload is 4.3–5.7× over software**, not the 29–47× of the isolated-compression micro-benchmark: most remaining cycles are library glue, not hashing.
2. **The honest baseline is S1, not S0.** The standard Zbb/Zknh instructions already give about 2×, so XSHA256's contribution over what a vendor would ship is **2.1–2.5×** end to end.
3. **Half of S2's hardware blocks are replays**; Phase 2 (S3) removes them.
4. The compiler matters by 10–25% end to end (GCC is slower for S0/S1, slightly faster for S2/S3).

Per-call dispatcher cost (Clang -O2): software 16,143 cycles per compression; S2 1,874 (IV start) / 1,582 (continuation) / 1,988 (midstate with replay). (Release build; see Phase 2 report for the S3 values.)

### S1 baseline details

`rtl/pcpi/zbb_zknh_pcpi.sv` implements `ror, rori, rev8, andn, sha256sig0/1, sha256sum0/1` with the ratified encodings as a second PicoRV32 PCPI coprocessor (one round trip per instruction; results are muxed with the XSHA256 PCPI). `software/fips205_rv32/zk_test.c` checks all eight against a C reference on 64 random inputs on the real core (0 mismatches). The S1 firmware is the library's own compression with the four rotate-XOR groups and byte reversal mechanically replaced by these instructions (`scripts/build_fips205_rv32.sh`). Yosys 0.33 estimate: **+571 LUTs and +33 FFs** over the XSHA256 SoC (3,848 → 4,419 LUTs; `experiments/synthesis/soc_artix7_bram_s1_yosys_stat.rpt`). Caveat: this PCPI implementation pays PicoRV32's multi-cycle coprocessor handshake for every instruction, which is pessimistic compared with a core that executes Zbb/Zknh in the ALU. If anything, that favours S2, so S1 should be read as an upper bound on S1's cost; a tighter S1 would narrow the S2-vs-S1 gap. This must be stated in the paper.

Regression after the SoC change: 5/5 per-instruction RTL proofs pass; old C1–C4 firmware is cycle-identical (3,641,825 total cycles, C4 = 439).

## Not done yet in Phases 0–1

* *(Done since)* Vivado synthesis / place-and-route, a power estimate, the board top level and the board runs. Power has still not been measured.
* Signing and key generation on the RTL simulator: they need 100–600M cycles (hours at ~40k cycles/s); verification was used as the workload. *(Done since, on the board, for 128s and 128f.)*
* GCC S0/S1 for 128f, and 192/256-bit parameter sets.
* Systematic literature check (roadmap 0.7); the Dockerfile has not been executed (CI has).
