# Changelog

All notable changes and architectural decisions for the RISC-V PQC XSHA256 project are documented in this file.

## [Unreleased] - 2026-12-28
### Added
- SLH-DSA block assembler (S4) and WOTS+ chain engine (S5) in `rtl/pcpi/slh_engine.sv`, with new `custom-1` instructions, library hooks and a seventh, mutation-tested proof. n = 16 only (128s and 128f).
- Phase 3 board results at 90.9 MHz: S5 signs in 7.71 s (128s) and 0.39 s (128f), 8.7x and 8.2x fewer cycles than S3.
- Board run of 128s on S4 (sign 971,015,722 cycles, 10.7 s at 90.9 MHz) and Vivado area for each ladder level (`experiments/synthesis/ladder_vivado/`).
- SLotH re-run in simulation (`experiments/sloth_rerun/`): signing within 0.4% of its published cycles. Its processor executes 8.5 to 9.2 times fewer instructions than S5 for signing, not counting polling.
- FIPS 205 library that passes the NIST ACVP tests (`software/fips205/`) on bare-metal RV32I, with four SHA-256 backends (S0 software, S1 Zbb/Zknh, S2, S3).
- S3 instructions `savemid`, `loadmid`, `load2` and a byte-swap flag, with a mutation-tested proof (six proofs in total).
- Basys 3 top level, Vivado batch flow, firmware images, capture script and runbook (`fpga/basys3/`, `docs/FPGA_RUNBOOK.md`).
- Board results: verify, sign and keygen for 128s and 128f at 50 MHz on the indexed schedule; selftest and 128s verify at 83.3 MHz on the sliding-window schedule.

### Changed
- With the engine, the highest clock that met timing is 90.9 MHz and the SoC uses 4,064 LUTs (83.3 MHz and 3,364 LUTs without it).
- SHA-256 message schedule is now a sliding window. Highest clock that met timing: 50 MHz to 83.3 MHz. SoC area: 4,106 to 3,364 LUTs. Cycle counts unchanged for the selftest and 128s verify.
- SoC RAM is now block RAM (32 tiles).

### Fixed
- `build.tcl` runs one post-route optimisation pass when routing misses timing. The current RTL meets 90.9 MHz again (+0.222 ns; it had missed by 0.160 ns).
- `program.tcl` disconnects from the hardware server before closing, so it exits without an error.
- CI smoke test cycle limit raised so both verifications can finish.

### Corrected
- The v1.0 speed-ups (28.98x, 18.6x to 19.3x) come from an isolated compression and a reduced WOTS+ benchmark, not from full SLH-DSA. On full FIPS 205 operations S3 is 6.1x to 7.1x faster than software (Clang, board).

## [v1.0-final] - 2026-11-05
### Added
- Complete integration of SLH-DSA-SHA2-128s WOTS+ chaining, keygen, signing, verification, and negative verification tests.
- End-to-end PQC speedup measurements: 19.33x (KeyGen), 18.67x (Sign), 18.62x (Verify).
- Automated data generation and CSV/JSON outputs.
- Full project documentation in `README.md`.

## [v0.5-fpga] - 2026-11-05
### Added
- Digilent Arty A7 (AMD/Xilinx Artix-7 XC7A35TCSG324-1) constraints (`fpga/artix7/constraints/arty_a7.xdc`).
- Vivado non-project batch synthesis and implementation script (`fpga/artix7/vivado/synth.tcl`).
- Open-source Artix-7 synthesis and resource mapping using Yosys (`scripts/synth_yosys.sh`).
- Verified zero BRAM and zero DSP utilization; accelerator requires only 2,582 LUTs and 1,078 FFs (12.4% of Artix-7 device).

## [v0.4-pcpi] - 2026-11-05
### Added
- Pico Co-Processor Interface (PCPI) module (`rtl/pcpi/xsha256_pcpi.sv`).
- Custom-0 opcode space decoding (opcode 0x0B).
- Dedicated PCPI testbench (`testbench/pcpi/tb_xsha256_pcpi.sv`) verifying handshake and custom instruction decode.
- Support for autonomous block-level `sha256.compress` instruction with `pcpi_wait` handshaking.

## [v0.3-sha-rtl] - 2026-11-05
### Added
- Synthesizable SHA-256 round datapath (`rtl/sha256/sha256_round.sv`).
- 16-word rolling message schedule expansion generator (`rtl/sha256/sha256_schedule.sv`).
- Round constants lookup unit (`rtl/sha256/sha256_constants.sv`).
- Standalone SHA-256 core FSM (`rtl/sha256/sha256_core.sv`).
- Standalone testbench (`testbench/sha256/tb_sha256_core.sv`) verifying against NIST FIPS 180-4 test vectors.

## [v0.2-sha-sw] - 2026-11-05
### Added
- Portable C SHA-256 reference implementation (`software/sha256_c/`).
- Verified against NIST vectors ("abc", empty string, 56-byte multi-block).

## [v0.1-rv32i] - 2026-11-05
### Added
- Development environment and cross-compilation toolchain setup.
- PicoRV32 submodule tracking.
- Bare-metal RV32I startup code and linker script (`software/sha256_rv32/start.S`, `linker.ld`).
- 64-bit hardware cycle counter and MMIO simulation test harness.

