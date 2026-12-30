# XSHA256: SHA-256 and SLH-DSA instructions for a RISC-V core

[![ci](https://github.com/SenseiSuraj24/RISC-V-PQC-Cryptographic-Accelerator-XSHA256-/actions/workflows/ci.yml/badge.svg)](https://github.com/SenseiSuraj24/RISC-V-PQC-Cryptographic-Accelerator-XSHA256-/actions/workflows/ci.yml)
[![Licence: MIT](https://img.shields.io/badge/licence-MIT-blue.svg)](LICENSE)

A RISC-V system-on-chip that speeds up the post-quantum signature scheme **SLH-DSA** (NIST FIPS 205) with custom instructions. It combines a PicoRV32 core (RV32I) with a SHA-256 and SLH-DSA hash unit, and runs on a Digilent Basys 3 board (AMD Artix-7 XC7A35T).

SLH-DSA spends most of its time in SHA-256: one SLH-DSA-SHA2-128s signature needs about 2.2 million compressions. This project adds hardware support in steps and measures what each step gains on the same core, with the same library and compiler.

**Measured on the board at 90.9 MHz, with the fastest level (S5):**

| | SLH-DSA-SHA2-128s | SLH-DSA-SHA2-128f |
|:---|---:|---:|
| Time to sign | **7.71 s** | **0.39 s** |
| Clock cycles, compared with software (S0) | 58× fewer | 55× fewer |
| Clock cycles, compared with standard Zbb/Zknh instructions (S1) | 28× fewer | 27× fewer |

The complete system uses 4,064 LUTs (19.5% of the device), 32 block RAM tiles and no DSPs.

This is a research prototype. It is not hardened against side-channel attacks and must not be used to protect real keys. Known limits are listed in `docs/EXAMINER_BRIEF.md`, section 6.

## Architecture

```mermaid
flowchart LR
    subgraph X["XSHA256 unit"]
        D["Instruction decoder"] --> E["SLH-DSA engine<br/>S4, S5"]
        D -->|"S2, S3"| H["SHA-256 core<br/>64 cycles per block"]
        E --> H
    end
    CPU["PicoRV32 core<br/>RV32I"] <--> RAM["128 KB block RAM"]
    CPU <--> IO["UART and cycle counter"]
    CPU <-->|PCPI| D
    CPU <-->|PCPI| Z["Zbb/Zknh unit<br/>S1 baseline"]
```

Both units connect through PicoRV32's coprocessor interface (PCPI), so the core itself is not modified. The software can use six levels of support:

| Level | What it adds | Instructions |
|:---|:---|:---|
| **S0** | Software only | none |
| **S1** | Standard RISC-V scalar cryptography, the baseline to beat | Zbb, Zknh |
| **S2** | SHA-256 block compression in hardware | `sha256.init`, `load`, `round`, `getstate`, `compress` |
| **S3** | Saved hash state, two-word loads and byte swapping | `sha256.savemid`, `loadmid`, `load2` |
| **S4** | SLH-DSA hash blocks built in hardware | `slh.adrs`, `slh.msg`, `slh.go`, `slh.out` |
| **S5** | A whole WOTS+ hash chain run by one instruction | `slh.go` with a step count |

S2 and S3 use the `custom-0` opcode; S4 and S5 use `custom-1`. The full encoding is in [docs/XSHA256_ISA.md](docs/XSHA256_ISA.md).

The signature code is the open-source library [slhdsa-c](https://github.com/pq-code-package/slhdsa-c), vendored without changes. The build script makes patched copies that send the hash calls to the selected level.

## 2. Directory Structure

```text
.
├── Makefile                     # Top-level makefile for builds, simulation, and synthesis
├── README.md                    # Project documentation and reproduction guide
├── docs/
│   ├── ENVIRONMENT.md           # Tool versions, operating system, and installation log
│   ├── EXAMINER_BRIEF.md        # What was built, evidence, limitations, likely questions
│   ├── FPGA_RUNBOOK.md          # Basys 3 build/run steps, board status and evidence table
│   ├── PHASE0_1_REPORT.md       # Reproducibility fixes, FIPS 205 workload, S0/S1/S2 baselines
│   ├── PHASE2_REPORT.md         # S3 instructions, proof, results
│   ├── PHASE3_REPORT.md         # S4/S5 engine, proof, board results
│   ├── ROADMAP.md               # Research plan and status updates
│   ├── SHA256_ALGORITHM_PROOF.md # Per-instruction verification
│   └── XSHA256_ISA.md           # Canonical instruction encoding and interface specification
├── external/
│   └── picorv32/                # PicoRV32 official submodule (YosysHQ)
├── fpga/
│   ├── basys3/                  # Basys 3 top level, Vivado flow, firmware images, reports (out/)
│   └── artix7/                  # Earlier Arty A7 scripts
│       ├── constraints/
│       │   └── arty_a7.xdc      # Physical pinout and timing constraints for Digilent Arty A7
│       └── vivado/
│           └── synth.tcl        # Non-project batch synthesis & implementation script for Vivado
├── rtl/
│   ├── cpu/
│   │   └── picorv32_wrapper.v   # PicoRV32 wrapper with PCPI and counter configuration
│   ├── pcpi/
│   │   ├── slh_engine.sv        # SLH-DSA block assembler (S4) and chain engine (S5)
│   │   ├── xsha256_pcpi.sv      # PCPI co-processor interface and instruction decoder
│   │   └── zbb_zknh_pcpi.sv     # Standard Zbb/Zknh instructions (S1 baseline)
│   ├── sha256/
│   │   ├── sha256_constants.sv  # 64-round K[0..63] constants lookup table
│   │   ├── sha256_core.sv       # Compression FSM, state registers A..H, and accumulators
│   │   ├── sha256_funcs.vh      # Portable inlined bitwise rotations and logic primitives
│   │   ├── sha256_pkg.sv        # SystemVerilog package definitions
│   │   ├── sha256_round.sv      # Combinational round datapath (T1, T2 calculation)
│   │   └── sha256_schedule.sv   # 16-word sliding-window message schedule
│   └── soc/
│       ├── cycle_counter.sv     # 64-bit hardware cycle counter
│       ├── data_memory.sv       # Data memory module
│       ├── instruction_memory.sv# Instruction memory module
│       ├── riscv_soc.sv         # Top-level SoC (PicoRV32 + RAM + PCPI XSHA256 + MMIO)
│       ├── soc_ram.sv           # 128 KB block RAM
│       └── uart_tx.sv           # UART transmitter
├── software/
│   ├── fips205/                 # Vendored FIPS 205 library (slhdsa-c)
│   ├── fips205_rv32/            # Bare-metal port and the S0-S5 backends
│   ├── rt/                      # Freestanding runtime
│   ├── sha256_c/                # Portable host C baseline and known-answer tests
│   │   ├── main.c
│   │   ├── sha256.c
│   │   └── sha256.h
│   ├── sha256_rv32/             # Bare-metal RV32I firmware
│   │   ├── linker.ld            # Memory map (128 KB unified RAM)
│   │   ├── main.c               # Comprehensive benchmark suite (C1, C2, C3, C4, SLH-DSA)
│   │   ├── soc_io.h             # MMIO, cycle counter, and simulation control helpers
│   │   ├── start.S              # Startup assembly and BSS clear
│   │   └── xsha256_isa.h        # Inline assembly macros for custom-0 and custom-1 instructions
│   ├── zknh/
│   │   └── benchmark.c          # Scalar RISC-V Cryptography (Zknh) reference emulation
│   └── slh_dsa/
│       ├── benchmark.c          # Early reduced WOTS+ benchmark (not full SLH-DSA)
│       └── integration_notes.md # PQC integration architecture and Amdahl's law analysis
├── testbench/
│   ├── proof/                   # Seven RTL proofs
│   ├── pcpi/
│   │   └── tb_xsha256_pcpi.sv   # PCPI handshake & custom instruction testbench
│   ├── sha256/
│   │   ├── tb_sha256_core.sv    # Standalone SHA-256 core testbench against NIST vectors
│   │   └── vectors.txt          # Golden test vectors (NIST FIPS 180-4)
│   └── soc/
│       └── tb_riscv_soc.sv      # SoC testbench executing compiled RV32I firmware
├── experiments/
│   ├── cycle_counts/            # Measured cycles and speedup CSV/JSON datasets
│   ├── fips205/                 # FIPS 205 verify cycle counts and profile (simulation)
│   ├── fpga/                    # Basys 3 board logs and CSVs
│   ├── instruction_counts/      # Instruction retirement counts
│   └── synthesis/               # Yosys estimates and Vivado reports (basys3_phase3/ is the current design)
├── scripts/
│   ├── build_rv32.sh            # Firmware compilation script
│   ├── generate_plots_and_tables.py # Automated plotting and table generation
│   ├── run_sha_sim.sh           # Icarus Verilog SoC simulation runner
│   ├── setup_env.sh             # Environment setup and tool paths
│   └── synth_yosys.sh           # Artix-7 synthesis check via Yosys
└── tools/                       # Tool installations (RISC-V GCC, OSS CAD Suite, Ripes)
```

## 3. Experimental Results

### FIPS 205 results on the Basys 3 (Clang 18 -O2)

Cycle counts read from the on-chip counter. Every output was checked against known-answer data.

**S5 chain engine, current design at 90.9 MHz**

| Operation | S5 cycles | Time | S5 vs S0 | S5 vs S1 | S5 vs S3 |
|:---|---:|---:|:---:|:---:|:---:|
| 128s verify | 1,200,703 | 0.013 s | 34× | 17× | 5.7× |
| 128s sign | 701,126,100 | **7.71 s** | 58× | 28× | 8.7× |
| 128s keygen | 75,364,974 | 0.83 s | 70× | 34× | 9.8× |
| 128f verify | 3,112,742 | 0.034 s | 38× | 18× | 5.8× |
| 128f sign | 35,576,802 | **0.39 s** | 55× | 27× | 8.2× |
| 128f keygen | 1,199,310 | 0.013 s | 69× | 33× | 9.6× |

The ratios compare cycle counts, so they leave out the gain from the faster clock. S4 results, limits and the proof: `docs/PHASE3_REPORT.md`.

**S0 to S3, earlier designs without the engine**

| Operation | S0 software | S1 Zbb/Zknh | S2 XSHA256 v2 | S3 XSHA256 v3 | S3 vs S0 | S3 vs S1 |
|:---|---:|---:|---:|---:|:---:|:---:|
| 128s verify | 41,379,953 | 20,434,040 | 9,686,739 | **6,808,741** | 6.1× | 3.0× |
| 128s sign † | 40,505,051,244 | 19,660,635,241 | 8,978,970,167 | **6,097,128,107** | 6.6× | 3.2× |
| 128s keygen † | 5,273,018,489 | 2,525,786,745 | 1,117,840,557 | **738,166,008** | 7.1× | 3.4× |
| 128f verify † | 117,202,554 | 57,221,503 | 26,440,370 | **18,198,988** | 6.4× | 3.1× |
| 128f sign † | 1,944,568,080 | 943,515,067 | 441,426,257 | **292,135,125** | 6.7× | 3.2× |
| 128f keygen † | 82,406,609 | 39,481,113 | 17,715,189 | **11,550,672** | 7.1× | 3.4× |

† Run only on the indexed-schedule design at 50 MHz. The 128s verify counts are identical on the indexed and sliding-window designs.

| Vivado 2017.4, post-route, whole SoC | Indexed schedule | Sliding-window schedule | Current design (with S4/S5 engine) |
|:---|---:|---:|---:|
| Highest clock that met timing | 50 MHz | 83.3 MHz | **90.9 MHz** |
| LUTs | 4,106 (19.7%) | 3,364 (16.2%) | **4,064 (19.5%)** |
| Flip-flops | 2,276 | 2,272 | **2,906** |
| BRAM tiles / DSPs | 32 / 0 | 32 / 0 | **32 / 0** |
| Power (Vivado estimate, not measured) | 0.189 W | 0.194 W | **0.195 W** |
| 128s verify, fastest backend | 0.136 s (S3) | 0.082 s (S3) | **0.013 s (S5)** |
| 128s sign, fastest backend | 121.9 s (S3) | not run | **7.71 s (S5)** |

The S1 baseline uses PicoRV32's coprocessor handshake, which is pessimistic for it. Limits and evidence for each claim: `docs/FPGA_RUNBOOK.md`, section 5.

### Earlier results (kept for reference)

The three tables below come from the first version of the project and should not be quoted as SLH-DSA or FPGA results: the speed-ups depend on the compiler (29×–47× for the same hardware), "C2" is C code that emulates Zknh, the "SLH-DSA" workload is a reduced WOTS+ benchmark, and the area figures are Yosys estimates. See `docs/ROADMAP.md`, part 2.

### Primitive-Level SHA-256 Benchmark (Single 512-bit Block)
| Configuration | Architecture Description | CPU Cycles | Instructions | CPI | Speedup vs C1 |
|:---|:---|:---:|:---:|:---:|:---:|
| **C1** | RV32I Software Baseline | 21,331 | 5,336 | 4.00 | 1.00x |
| **C2** | RV32I + Zknh Scalar Reference | 21,335 | 5,337 | 4.00 | 0.99x |
| **C3** | RV32I + XSHA256 Round PCPI (Fine-Grained) | 1,672 | 359 | 4.66 | 12.75x |
| **C4** | RV32I + XSHA256 Block PCPI (Coarse-Grained) | 736 | 172 | 4.28 | **28.98x** |

### Reduced WOTS+ Benchmark (labelled SLH-DSA-SHA2-128s in v1.0)
| Operation | Baseline RV32I (Cycles) | Accelerated XSHA256 (Cycles) | Speedup | Correctness Status |
|:---|:---:|:---:|:---:|:---:|
| **Key Generation (KeyGen)** | 1,301,078 | 67,302 | **19.33x** | PASS |
| **Signature Generation (Sign)** | 477,987 | 25,597 | **18.67x** | PASS |
| **Signature Verification (Verify)** | 825,728 | 44,334 | **18.62x** | PASS |
| **Negative Verification (1-bit flip)**| Rejected | Rejected | Expected Failure | PASS |

### Yosys Resource Estimates (AMD/Xilinx Artix-7 XC7A35T-1CSG324C, before S3)
| Subsystem | LUTs | Flip-Flops (FF) | Carry4 | BRAM | DSP |
|:---|:---:|:---:|:---:|:---:|:---:|
| **XSHA256 PCPI Accelerator Unit** | 2,582 | 1,078 | 102 | 0 | 0 |
| **Complete SoC (PicoRV32 + 128KB block RAM + XSHA256)** | 3,848 (Yosys 0.33, +32 RAMB36E1; +571 with Zbb/Zknh baseline) | 1,883 | 235 | 32 | 0 |
| **Artix-7 Device Available Capacity (XC7A35T)** | 20,800 | 41,600 | 5,200 | 50 | 90 |
| **XSHA256 Accelerator % of Artix-7** | **12.4%** | **2.6%** | **1.9%** | **0.0%** | **0.0%** |

## 4. Quick Start & Execution

### 1. Set Up Environment
```bash
source scripts/setup_env.sh
```

### 2. Verify Standalone RTL Modules
```bash
# Verify standalone SHA-256 core against NIST FIPS 180-4 vectors
make tb_sha

# Verify PCPI interface handshake and custom instruction decode
make tb_pcpi
```

### 3. Run Full System Simulation & Benchmark
```bash
# Compile bare-metal RV32I firmware and execute SoC simulation
make sim
```

### 4. Synthesize for AMD/Xilinx Artix-7 FPGA
```bash
# Run Artix-7 synthesis and resource analysis via Yosys
make synth
```

For a real Vivado build and board run on the Basys 3, follow `docs/FPGA_RUNBOOK.md`.

### 5. Generate Plots and LaTeX Tables
```bash
make plots
```
Generated figures are saved in `paper/figures/` and LaTeX tables in `paper/tables/`.


## Reproducing the FIPS 205 results in simulation

```bash
git submodule update --init                 # PicoRV32
sudo scripts/bootstrap_ubuntu.sh            # Icarus 14, clang/lld, riscv64 GCC, yosys
export PATH=/opt/iverilog14/bin:$PATH
make proof                                  # 7/7 RTL proofs
scripts/toolchain_matrix.sh                 # Clang/GCC matrix for C1..C4
scripts/gen_fips205_kat.sh                  # regenerate known-answer data
CC=clang TAG=run EXTRA="-DSET_LIST=1" scripts/build_fips205_rv32.sh
scripts/run_fw_sim.sh build/fips205_run/firmware.hex 2000000000   # ~25 min for 128s (S0+S1+S2)
```

Results and interpretation: `docs/PHASE0_1_REPORT.md`, `docs/PHASE2_REPORT.md` and `docs/PHASE3_REPORT.md`, data in `experiments/`.
