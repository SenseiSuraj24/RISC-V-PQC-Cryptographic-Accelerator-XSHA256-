# Phase 0–1 report: trustworthy foundation and a faithful FIPS 205 workload

Status as of this commit. Everything below was produced by scripts in this repository; "measured" means cycle counts from the RTL simulation of the full SoC (PicoRV32 + XSHA256 PCPI), not estimates. No Vivado is available in the authoring environment, so nothing here is a post-place-and-route result.

## Phase 0 — foundation

| Item | Result |
|---|---|
| PicoRV32 dependency | `external/picorv32` is now a real submodule (`.gitmodules`, upstream `YosysHQ/picorv32`, pinned to the recorded gitlink). Previously the gitlink had no `.gitmodules` and the directory was empty. |
| Simulator | Icarus Verilog 14 (development) is required; apt's v12 cannot compile the testbenches. `scripts/bootstrap_ubuntu.sh` builds a pinned commit; `Dockerfile` and `.github/workflows/ci.yml` use it. **The Dockerfile and the CI workflow have not been run** (no Docker/GitHub runner here); the same steps were run by hand. |
| Compiler dependence (roadmap F1) | 8-way matrix, `experiments/cycle_counts/toolchain_matrix.csv`. C4 speed-up ranges 29×–47× purely from compiler/flags (see ROADMAP F1). GCC 13.3 `-O2` reproduces the course report's C3 exactly. |
| RAM does not fit (roadmap F3) | Fixed. RAM is now `rtl/soc/soc_ram.sv` (inferable block RAM). Yosys 0.33 `synth_xilinx`: SoC = **32 RAMB36E1, 3,848 logic LUTs, 1,883 FFs, 235 CARRY4, 0 DSP** (`experiments/synthesis/soc_artix7_bram_*`). Previously ≈16k LUTs-as-memory. Cycle-exact check: old C1–C4 firmware gives identical results (3,641,825 total cycles, C4 = 439 with Clang -O2). This is a Yosys estimate, not Vivado. |
| Board | `fpga/basys3/constraints/basys3.xdc` (pins from Digilent's MIT-licensed master XDC). A top-level wrapper with UART is **not written yet**. |
| Reproducible sim | `scripts/run_fw_sim.sh <firmware.hex> [max_cycles]`; the testbench takes `+firmware=` and `+maxcycles=`. |

## Phase 1 — faithful FIPS 205 workload

* `software/fips205/`: vendored `pq-code-package/slhdsa-c` @ `4d41884` (unmodified; see `VENDOR.md`). Passes NIST ACVP quick coverage on the host (214/214).
* `software/fips205_rv32/`: freestanding RV32I port. All SHA-256 compressions in the library go through one hook, `sha2_256_compress`, which `backend.c` dispatches to either the software compression (S0, with the library's PK.seed midstate caching) or the XSHA256 instructions (S2).
* **S2 limitation found**: XSHA256 has no instruction to restore an arbitrary chaining state (`init` resets to the IV only). A call that starts from the cached PK.seed midstate must therefore replay the 64-byte seed block first: 2 hardware compressions where software needs 1. This is quantified below and is the motivation for the planned S3 instruction.
* Known-answer data (`kat_data.h`) is generated deterministically on the host by `scripts/gen_fips205_kat.sh` for SHA2-128s and SHA2-128f; the firmware verifies the real signature and checks that a tampered signature is rejected.

### Measured results (RTL simulation of the full SoC, one signature verified)

Raw data: `experiments/fips205/verify_cycles.csv`. All runs: signature valid, **0 software fallbacks**, tampered signature rejected (S1 and S2 runs; the S0 negative test is the same library code and was not re-run on every build).

| Parameter set | Compiler | S0 software | S1 Zbb/Zknh | S2 XSHA256 | S1 vs S0 | S2 vs S0 | **S2 vs S1** |
|---|---|---|---|---|---|---|---|
| SHA2-128s | Clang 18 -O2 | 46,778,364 | 25,747,749 | 15,009,364 | 1.82× | 3.12× | **1.72×** |
| SHA2-128s | GCC 13.3 -O2 | 55,013,520 | 27,086,379 | 13,814,493 | 2.03× | 3.98× | **1.96×** |
| SHA2-128f | Clang 18 -O2 | 132,345,247 | 72,479,084 | 41,723,483 | 1.83× | 3.17× | **1.74×** |
| SHA2-128f | GCC 13.3 -O2 | – | – | 38,307,268 | – | – | – |

(Cycles for one verification. Compression calls: 2,229 for 128s, 6,383 for 128f. S2 executes 4,387 / 12,553 hardware compressions because 2,158 / 6,170 of the calls replay the seed block. GCC S1/S0 runs for 128f were not run.)

What this says, honestly:

1. **The end-to-end gain of the current accelerator on a real FIPS 205 workload is 3–4×, not 29–47×.** The course report's figure measured one isolated compression; the real workload spends most of its remaining cycles outside the hash core (byte swaps, ADRS building, hash glue).
2. **The honest baseline is S1, not S0.** Adding the *standard* Zbb/Zknh instructions already gives 1.8–2.0×, so the contribution of XSHA256 over what a RISC-V vendor would already ship is **1.7–2.0×** end to end. This is the number a reviewer will ask for.
3. **About half of S2's hardware blocks are wasted replays** (4,387 blocks for 2,229 compressions). A midstate-restore instruction (S3) removes them and should cut S2's hardware time roughly in half; the remaining time is software glue, which motivates S4/S5 (auto-padding, chain engine).
4. The result depends on the compiler by about 10% for S2 and 18% for S0 (Clang vs GCC), far less than the old micro-benchmark spread because the S2 instruction sequences are now written out explicitly.

Per-call dispatcher cost (Clang -O2, release): software 16,143 cycles per compression; S2 1,874 (IV start) / 1,582 (continuation) / 1,988 (midstate with replay).

### S1 baseline details

`rtl/pcpi/zbb_zknh_pcpi.sv` implements `ror, rori, rev8, andn, sha256sig0/1, sha256sum0/1` with the ratified encodings as a second PicoRV32 PCPI coprocessor (one round trip per instruction; results are muxed with the XSHA256 PCPI). `software/fips205_rv32/zk_test.c` checks all eight against a C reference on 64 random inputs on the real core (0 mismatches). The S1 firmware is the library's own compression with the four rotate-XOR groups and byte reversal mechanically replaced by these instructions (`scripts/build_fips205_rv32.sh`). Yosys 0.33 estimate: **+571 LUTs and +33 FFs** over the XSHA256 SoC (3,848 → 4,419 LUTs; `experiments/synthesis/soc_artix7_bram_s1_yosys_stat.rpt`). Caveat: this PCPI implementation pays PicoRV32's multi-cycle coprocessor handshake for every instruction, which is pessimistic compared with a core that executes Zbb/Zknh in the ALU. If anything, that favours S2, so S1 should be read as an upper bound on S1's cost; a tighter S1 would narrow the S2-vs-S1 gap. This must be stated in the paper.

Regression after the SoC change: 5/5 per-instruction RTL proofs pass; old C1–C4 firmware is cycle-identical (3,641,825 total cycles, C4 = 439).

## Not done yet in Phases 0–1

* Vivado synthesis / place-and-route / power and an on-board run (no Vivado or board available in the authoring environment); a board top-level with UART is not written.
* Signing and key generation on the RTL simulator: they need 100–600M cycles (hours at ~40k cycles/s); verification was used as the workload. They are feasible on the FPGA or Verilator and are planned for Phase 2.
* GCC S0/S1 for 128f, and 192/256-bit parameter sets.
* Systematic literature check (roadmap 0.7); CI workflow and Dockerfile have not been executed on a real runner.
