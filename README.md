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

This is a research prototype. It is not hardened against side-channel attacks and must not be used to protect real keys. See [Limitations](#limitations).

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

## Results

All results in this section were measured on the Basys 3 with firmware built by Clang 18 at `-O2`. Cycles come from the on-chip counter, and every output was checked against known-answer data.

### Clock cycles per operation

| Operation | S0 software | S1 Zbb/Zknh | S2 | S3 | S4 | **S5** |
|:---|---:|---:|---:|---:|---:|---:|
| 128s sign | 40,505,051,244 | 19,660,635,241 | 8,978,970,167 | 6,097,128,107 | 971,015,722 | **701,126,100** |
| 128s verify | 41,379,957 | 20,434,044 | 9,686,743 | 6,808,729 | 1,464,382 | **1,200,682** |
| 128s key generation | 5,273,018,489 | 2,525,786,745 | 1,117,840,557 | 738,166,008 | 113,928,814 | **75,364,974** |
| 128f sign | 1,944,568,080 | 943,515,067 | 441,426,257 | 292,135,125 | 48,733,458 | **35,576,802** |
| 128f verify | 117,202,558 | 57,221,507 | 26,440,374 | 18,198,992 | 3,919,296 | **3,112,746** |
| 128f key generation | 82,406,609 | 39,481,113 | 17,715,189 | 11,550,672 | 1,801,870 | **1,199,310** |

### S5 speed-up and time

| Operation | vs S0 | vs S1 | vs S3 | Time at 90.9 MHz |
|:---|---:|---:|---:|---:|
| 128s sign | 57.8× | 28.0× | 8.7× | 7.71 s |
| 128s verify | 34.5× | 17.0× | 5.7× | 0.013 s |
| 128s key generation | 70.0× | 33.5× | 9.8× | 0.829 s |
| 128f sign | 54.7× | 26.5× | 8.2× | 0.391 s |
| 128f verify | 37.7× | 18.4× | 5.8× | 0.034 s |
| 128f key generation | 68.7× | 32.9× | 9.6× | 0.013 s |

- Speed-ups are ratios of clock cycles. S0 to S3 were measured on an earlier design at 50 MHz and S4 and S5 on the current design at 90.9 MHz, so ratios of time would also include the faster clock.
- Times are cycles divided by the clock frequency.
- Instruction counts and the source file of every value are in [docs/RESULTS_TABLES.md](docs/RESULTS_TABLES.md), which is generated from the board data in [experiments/fpga/](experiments/fpga/).

### Area and clock

Vivado 2017.4, after place and route, for the complete system:

| | Current design |
|:---|---:|
| Clock | 90.9 MHz (100 MHz does not meet timing) |
| LUTs | 4,064 (19.5%) |
| Flip-flops | 2,906 (7.0%) |
| Block RAM tiles | 32 (64%) |
| DSPs | 0 |
| Power | 0.195 W (Vivado estimate, not measured) |

What each part costs, from separate builds at 83.3 MHz:

| Build | LUTs | Flip-flops |
|:---|---:|---:|
| Core, RAM and UART only | 1,276 | 846 |
| With the Zbb/Zknh unit (S1) | 1,875 | 902 |
| With XSHA256, no SLH-DSA engine (S2, S3) | 2,841 | 2,365 † |
| With XSHA256 and the engine (S2 to S5) | 3,546 | 2,873 |
| With everything | 4,059 | 2,915 |

† Slightly too high: 138 flip-flops of the engine remain in this build.

Reports: [basys3_phase3](experiments/synthesis/basys3_phase3/) (current design) and [ladder_vivado](experiments/synthesis/ladder_vivado/) (separate builds). The earlier 50 MHz and 83.3 MHz designs are described in the [FPGA runbook](docs/FPGA_RUNBOOK.md).

## Verification

| What was checked | How | Where |
|:---|:---|:---|
| Custom instructions | Seven self-checking testbenches compare the RTL with an independent FIPS 180-4 model. Those for S3 and for S4/S5 were also tested with deliberately planted bugs, and caught them all | Simulation, CI |
| FIPS 205 library | NIST ACVP test vectors (quick coverage) | Host PC, CI |
| Signing and key generation | Output compared byte for byte with known-answer data, S0 to S5, 128s and 128f | Board |
| Verification of valid signatures | S0 to S5, 128s and 128f | Board |
| Rejection of a tampered signature | S1, S2 and S3 only | Board |
| Cycle counts | Identical in simulation and on the board for the two images compared | Simulation and board |

The repository calls the instruction testbenches "proofs" (`make proof`). They are simulation tests, not formal proofs. An audit of each claim, stating what is measured and what is estimated, is in [section 5 of the FPGA runbook](docs/FPGA_RUNBOOK.md).

CI runs on every push: the RTL tests, the ACVP tests, firmware builds with Clang and GCC, and a simulated 128s verification.

## Comparison with published work

The closest published design is **SLotH** (Saarinen, CRYPTO 2024, [ePrint 2024/367](https://eprint.iacr.org/2024/367)), an SLH-DSA accelerator attached to a small RISC-V core as a memory-mapped device. **SLotH needs fewer clock cycles than S5 for every operation:**

| Operation | SLotH, published cycles | S5 cycles | S5 / SLotH |
|:---|---:|---:|---:|
| 128s sign | 190,085,952 | 701,126,100 | 3.7× |
| 128s verify | 268,445 | 1,200,682 | 4.5× |
| 128s key generation | 22,709,640 | 75,364,974 | 3.3× |
| 128f sign | 9,127,150 | 35,576,802 | 3.9× |
| 128f verify | 691,186 | 3,112,746 | 4.5× |
| 128f key generation | 358,494 | 1,199,310 | 3.3× |

We ran SLotH's public source in simulation, and its signing cycles came within 0.4% of the published values. Not counting the loop that waits for its hash unit, SLotH executes 8.5 to 9.2 times fewer instructions than S5 per signature. The gap is therefore mainly software work around each hash call. Data: [experiments/sloth_rerun/](experiments/sloth_rerun/).

Building SLH-DSA hash blocks and running hash chains in hardware is not new; SLotH already does both. Wang et al. (SAC 2019) also added hash hardware step by step to a RISC-V core, for the related scheme XMSS. This project does so for SLH-DSA, uses custom instructions instead of a bus-attached device, and includes the standard Zbb/Zknh instructions as a baseline. More designs are discussed in [docs/RELATED_WORK.md](docs/RELATED_WORK.md).

## Limitations

- **Security:** there is no side-channel protection, and constant-time execution was not a goal.
- **Parameter sets:** only SLH-DSA-SHA2-128s and 128f were run. The S4 and S5 engine supports only these two.
- **Inputs:** the results use one key and one message length.
- **Tampered signatures:** rejection was not tested on S4 or S5, nor for S0 on the board.
- **S1 baseline:** the Zbb/Zknh instructions go through PicoRV32's coprocessor interface, which makes them slower than they would be inside the core. The speed-ups over S1 would be smaller on such a core.
- **Power:** only Vivado's estimate exists.
- **Clock:** 90.9 MHz is the highest setting tried that met timing, not a measured maximum.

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

## Getting started

### Simulation

You need Ubuntu 24.04. The setup script installs Clang, GCC for RISC-V and Yosys, and builds Icarus Verilog 14, because the version Ubuntu ships (12) cannot compile the testbenches.

```bash
git clone --recurse-submodules https://github.com/SenseiSuraj24/RISC-V-PQC-Cryptographic-Accelerator-XSHA256-.git
cd RISC-V-PQC-Cryptographic-Accelerator-XSHA256-
sudo scripts/bootstrap_ubuntu.sh
export PATH=/opt/iverilog14/bin:$PATH
```

Run the RTL tests:

```bash
make proof tb_sha tb_pcpi
```

Verify a real 128s signature, and reject a tampered one, on the simulated system (level S2):

```bash
CC=clang TAG=smoke EXTRA="-DSET_LIST=1 -DBACKEND_LIST=2 -DBACKEND_CHECK" scripts/build_fips205_rv32.sh
scripts/run_fw_sim.sh build/fips205_smoke/firmware.hex 30000000
```

The output should end with `FIPS205 STATUS: ALL PASS`. CI runs these same steps.

### On a Basys 3 board

You need Vivado (tested with 2017.4) and Python 3 with `pyserial`. Ready-made firmware images are included, so no RISC-V compiler is needed. This example runs 128f signing, verification and key generation on S4 and S5:

```bash
vivado -mode batch -source fpga/basys3/build.tcl -tclargs fpga/basys3/firmware/p3_full_128f.mem 88
vivado -mode batch -source fpga/basys3/program.tcl
python scripts/fpga_run.py --port COM5 --mhz 90.9 --tag my_run
```

Replace `COM5` with your board's serial port, and press the centre button (btnC) once the capture has started. The value `88` selects 90.9 MHz. All images, expected results and troubleshooting are in the [FPGA runbook](docs/FPGA_RUNBOOK.md).
