# Basys 3 hardware validation: runbook

Goal: replace simulation-only claims with measurements on the real XC7A35T: (1) does it **fit and meet timing** (Vivado), (2) does the **SoC run the firmware correctly on silicon** and give **the same cycle counts as the simulator**, (3) **wall-clock time** of SLH-DSA verify, **sign** and **keygen**, including the full signature checked byte-for-byte against the known-answer signature, (4) **power**.

**Status (28 December 2026):** run with Vivado 2017.4 on a Basys 3, for three designs:
* **Current design (with the S4/S5 engine, commit `6d6634d`):** meets timing at **90.9 MHz** (100 MHz does not). All four `p3_*` images pass on the board at that clock. Vivado reports: `experiments/synthesis/basys3_phase3/`; board logs: `experiments/fpga/p3_*`.
* **Sliding-window design (sliding-window schedule, no engine, commit `393089b`):** meets timing at **83.3 MHz** (90.9 and 100 MHz do not). `selftest` and `verify_128s` pass on the board at that clock. Sign, keygen and 128f have **not** been run on it. Vivado reports: `fpga/basys3/out/`; board logs: `experiments/fpga/*_83mhz.*`.
* **Indexed design (indexed schedule, no engine):** meets timing at 50 MHz (66.7, 83.3 and 100 MHz do not). The selftest and all six workloads pass. Vivado reports: `experiments/synthesis/basys3_indexed_schedule/`; board logs: the other files in `experiments/fpga/`.

**Power has not been measured** for any of them: only Vivado's estimate exists.

## 0. Prerequisites on your computer
* Vivado (the script targets 2017.x syntax; newer versions also work) and the Basys 3 USB cable. If Windows does not show a COM port, install the Digilent Adept runtime / cable drivers.
* Python 3 with `pip install pyserial` (to capture the serial output).
* `git`. You do **not** need a RISC-V compiler: ready-made firmware images are in `fpga/basys3/firmware/` (see `MANIFEST.md`).

```bash
git pull
git submodule update --init          # fetches PicoRV32 into external/picorv32
```

## 1. Build the bitstream (about 10–25 minutes per clock tried)

```bash
vivado -mode batch -source fpga/basys3/build.tcl -tclargs fpga/basys3/firmware/selftest.mem
```
It tries 100, 90.9, 83.3, 76.9, 71.4, 66.7, 62.5, 55.6, then 50 MHz and stops at the first clock that meets timing, writing `fpga/basys3/out/top.bit`, `fpga/basys3/out/BUILD_RESULT.txt` (the clock to pass to the capture script) and, per clock, `out/<MHz>MHz/{utilization,timing_summary,power}.rpt`. To try specific clocks only: add the dividers, e.g. `-tclargs <image> 120 160` (core MHz = 1000 / (divider/8)).

**Send back (or commit) `fpga/basys3/out/*/utilization.rpt`, `timing_summary.rpt`, `power.rpt` and `BUILD_RESULT.txt`**: these are the real area / Fmax / power numbers the paper needs.

## 2. Program and capture (selftest first)
```bash
vivado -mode batch -source fpga/basys3/program.tcl
python scripts/fpga_run.py --port COM5 --mhz <value from BUILD_RESULT.txt> --tag selftest   # COM port from Device Manager; Linux: /dev/ttyUSB1
```
Start the capture, then press **btnC** (centre button) to restart the firmware. Expected: LEDs `led[0]` (done) and `led[1]` (pass) on, `led[2]` (trap) off, and the text `SELFTEST: PASS`.

## 3. Real workloads
The bitstream contains one firmware image. To run another image, rebuild (step 1 with the other `.mem`; place and route is repeated) and program again. Suggested order:

| image | what you learn | time on board |
|---|---|---|
| `selftest.mem` | S0/S2/S3 give identical digests on silicon | < 1 s |
| `verify_128s.mem`, `verify_128f.mem` | **board cycle counts must equal the simulator**: for `verify_128s.mem`, 128s S3 = 6,808,741, S2 = 9,686,739, S1 = 20,434,040, S0 = 41,379,953 (counts are specific to the firmware image: other builds, including the one behind `experiments/fips205/verify_cycles.csv`, differ by a few cycles); tampered signature rejected | seconds |
| `full_128f_s3.mem` | **signature generation and key generation on silicon**, output compared with the known-answer signature | under 10 s |
| `full_128f_all.mem` | sign/keygen on all four backends | 1–2 min |
| `full_128s_s3.mem` | 128s sign + keygen on S3 | 2–3 min |
| `full_128s_all.mem` | 128s sign on S0..S3 (software baseline included) | about 20 min |
| `p3_full_128f.mem` | 128f verify, sign and keygen on S4 and S5 | about 1 s |
| `p3_full_128s.mem` | 128s verify, sign and keygen on S5 | about 9 s |
| `p3_verify_128s.mem`, `p3_verify_128f.mem` | verify on S3, S4 and S5; S5 = 1,200,703 (128s) and 3,112,742 (128f) cycles | < 1 s |

The `p3_*` images need a bitstream built from commit `6d6634d` or later. The times for the `full_*` images are for 50 MHz.

Capture each with `fpga_run.py --tag <name>`; use `--timeout 3600` for the long ones. The script writes `experiments/fpga/<tag>.log` and `.csv`, with, per operation, the on-chip cycle count, the time those cycles take at the clock, and the host-measured interval between result lines (an independent check of the clock frequency).

## 4. What counts as success
1. Timing met at ≥ 50 MHz (report the highest clock that met timing; that is Fmax-achieved, not a guarantee).
2. Board cycle counts **identical** to simulation for every verify (they are the same RTL, so any difference is a bug in the board flow, not noise).
3. `valid=1`, `fallbacks=0` on every line; sign and keygen compare equal to the KAT (`valid=1`).
4. Host interval ≈ cycles / clock (within about 5%).

## 5. Evidence audit: what is solid and what is still an assumption

| Claim | Status |
|---|---|
| SHA-256 instructions are correct (FIPS 180-4) | **Verified**: 7 RTL proofs, NIST vectors; the S3 and S4/S5 proofs are mutation-tested |
| The SLH-DSA software is correct | **Verified**: the vendored library passes NIST ACVP (214/214) on the host; the firmware verifies a real signature and rejects a tampered one on all four backends in RTL simulation. **On the board** (indexed design, 50 MHz): verify, sign and keygen match the known-answer data on all four backends (128s and 128f); the tampered signature is rejected on S1, S2 and S3 (the prebuilt images skip that test on S0). On the sliding-window design at 83.3 MHz, `selftest` and `verify_128s` pass, including tamper rejection on S1, S2 and S3. On the current design at 90.9 MHz, verify, sign and keygen on S5 match the known-answer data (128s and 128f), as do S4 (128s and 128f). Tamper rejection was **not tested** on S4 or S5 |
| Cycle counts (S0 to S5, 128s/128f) | **Measured on the board** (Clang images). For `selftest.mem` and `verify_128s.mem`, a Vivado simulation of the same image gives identical counts on every line. The other images were not re-simulated; their verify counts are within 17 cycles of `experiments/fips205/verify_cycles.csv`, which comes from an older firmware build. The sliding-window design gives exactly the same board counts as the indexed one for `selftest` and `verify_128s`; the other images have not been run on it. S5 counts agree with the earlier RTL simulation to within 32 cycles where one exists (128s sign and keygen were not simulated). GCC counts: **simulation only** |
| 6–8.6× over software, 3–3.8× over standard Zbb/Zknh (verify) | **Board (Clang)**: 6.1× / 3.0× for 128s, 6.4× / 3.1× for 128f. The upper ends (8.6×, 3.8×) are GCC results, **measured in simulation only**. Caveat: the Zbb/Zknh baseline is implemented as a coprocessor with PicoRV32's handshake overhead, which is pessimistic for it; a tighter S1 would narrow the gap. Must be stated in the paper. |
| Area | **Measured (Vivado, post-route)**. Current design at 90.9 MHz: 4,064 LUTs (19.5%), 2,906 FFs (7.0%), 32 BRAM tiles (64%), 0 DSPs. Sliding-window design at 83.3 MHz: 3,364 LUTs (16.2%), 2,272 FFs (5.5%), 32 BRAM tiles (64%), 0 DSPs. Indexed design at 50 MHz: 4,106 LUTs (19.7%), 2,276 FFs, 32 BRAM tiles, 0 DSPs |
| Clock frequency | **Measured (Vivado)**. Current design: 90.9 MHz meets timing (WNS +0.315 ns); 100 MHz misses by 0.788 ns. The worst path is round counter → round adders → hash state, not the engine. Sliding-window design: 83.3 MHz met (WNS +0.128 ns), 90.9 MHz missed by 0.097 ns. Indexed design: 50 MHz met (WNS +2.181 ns), 66.7 MHz missed (WNS −1.434 ns). These are the highest clocks achieved, not Fmax |
| Wall-clock time | **Measured on the board**. Current design at 90.9 MHz, S5: 128s verify 0.013 s, sign 7.71 s, keygen 0.83 s; 128f verify 0.034 s, sign 0.39 s, keygen 0.013 s. Sliding-window design at 83.3 MHz, S3: 128s verify 0.082 s; sign, keygen and 128f not run. Indexed design at 50 MHz, S3: 128s verify 0.136 s, sign 121.9 s, keygen 14.8 s; 128f verify 0.364 s, sign 5.84 s, keygen 0.231 s. These are cycles / clock. The PC-side interval agrees within 5% for every operation longer than 5 s in the 50 MHz runs. It is too coarse to check short ones: at 90.9 MHz only the 128s sign plus keygen total can be checked (8.61 s on the PC, 8.54 s from the counter) |
| Power | **Estimate only**: Vivado reports 0.195 W total on-chip for the current design at 90.9 MHz, 0.194 W for the sliding-window design at 83.3 MHz and 0.189 W for the indexed design at 50 MHz, at medium confidence, without a simulation activity file. Not measured on the board |
| Signing / keygen speed-ups (S3) | **Measured on the board** (Clang, indexed design at 50 MHz). Sign: 6.6× over S0 and 3.2× over S1 (128s); 6.7× and 3.2× (128f). Keygen: 7.1× and 3.4× (both sets). The S1 caveat above applies |
| Signing / keygen speed-ups (S5) | **Measured on the board** as cycle ratios (Clang; S5 on the current design, S0 to S3 on the indexed design). Sign: 58× over S0, 28× over S1 and 8.7× over S3 (128s); 55×, 27× and 8.2× (128f). Keygen: 70×, 34× and 9.8× (128s); 69×, 33× and 9.6× (128f). The S1 caveat above applies |
| Novelty relative to published work | **Not yet established**: the systematic literature check (roadmap 0.7) is outstanding |

Only items marked Verified or Measured should appear in the paper as results, stating whether the figure comes from the board, Vivado or simulation; everything else is an estimate or a hypothesis.

## 6. Work needed on your computer for the paper (everything else is already prepared)

### 6.1 Board power (15 minutes, no Vivado)
Vivado's 0.19 W is an estimate. For a measurement use a USB power meter (inline between the PC and the Basys 3 USB port; any meter that shows mA) and read the current in three states: (a) board powered, FPGA not configured (programming erased, or power-cycle), (b) bitstream loaded, firmware finished (idle at the end of a run), (c) firmware running a long job (`p3_full_128s` S5 signing runs about 8 s; loop it by pressing btnC repeatedly or use `full_128s_all` which runs for minutes). Report (c) minus (b) as the dynamic power of the run and note the meter's resolution. The USB 5 V supply feeds the regulators, so what you read is board input power, not core power; say so in the paper.

### 6.2 Fill the S4 cells of the results table (1 hour)
> **Done (28 December 2026)**: `experiments/fpga/p3_full_128s_s4.csv`, all three operations `valid=1`, 0 fallbacks. Sign 971,015,722 cycles (10.7 s), keygen 113,928,814, verify 1,464,382.
>
> **Timing on the current RTL (fixed).** With the block switches (`XSHA_EN`, `ZK_EN`, `ENGINE_EN`, commits `ac40be4` and `ee8acfa`) the full design missed 90.9 MHz by 0.160 ns after routing, while the Phase 3 RTL (`6d6634d`), used for this run, met it by 0.315 ns. Both use 4,064 LUTs and 2,906 flip-flops, so the difference was placement, not size. `build.tcl` now runs one post-route optimisation pass when routing misses timing, and the current RTL meets 90.9 MHz by 0.222 ns. Checked on the board with `p3_full_128f.mem`: the log is identical to the Phase 3 run (`experiments/fpga/p3_full_128f_main.log`). Reports: `experiments/synthesis/ladder_vivado/main_90.9MHz*/`.
```bash
git pull
vivado -mode batch -source fpga/basys3/build.tcl -tclargs fpga/basys3/firmware/p3_full_128s_s4.mem 88
vivado -mode batch -source fpga/basys3/program.tcl
python scripts/fpga_run.py --port COM5 --mhz 90.9 --tag p3_full_128s_s4 --timeout 600
```
(The number after the image is the clock divider: `88` = 90.9 MHz, the clock that met timing for this design. Core MHz = 8000 / divider.) Expected: about 1G cycles for sign, valid=1 on all three lines. Then regenerate the tables: `python3 scripts/make_results_tables.py > docs/RESULTS_TABLES.md` (the new CSV must be listed in `SOURCES` in that script).

### 6.3 Area per ladder level (3-4 builds, about 15 minutes each, area only)
> **Done (28 December 2026)**, Vivado 2017.4, post-route, all five meet 83.3 MHz. Reports: `experiments/synthesis/ladder_vivado/`.
>
> | Build | LUTs | FFs |
> |---|---|---|
> | L0 CPU, RAM, UART | 1,276 | 846 |
> | L1 = L0 + Zbb/Zknh | 1,875 | 902 |
> | L2 = L0 + XSHA256 with S3, no engine | 2,841 | 2,365 |
> | L5 = L2 + engine | 3,546 | 2,873 |
> | FULL = L5 + Zbb/Zknh | 4,059 | 2,915 |
>
> `NO_ENGINE` does not remove the engine completely: 138 of its flip-flops stay in L2. The LUT count matches the design from before the engine (1,466 in the XSHA256 unit), so only the L2 flip-flop figure is too high.
>
> Vivado sometimes stops at start-up with `couldn't read file ... .tcl`. That is not a design error: run the build again.
The firmware does not matter for area, use any image. Timing may fail at the chosen clock; that is fine, the utilization report is written before the timing check (the script then ends with "no clock met timing", ignore that).
```bash
# Windows cmd: set FPGA_DEFS=NO_XSHA NO_ZK  &  set FPGA_TAG=L0  &  vivado ...   (PowerShell: $env:FPGA_DEFS="NO_XSHA NO_ZK")
FPGA_TAG=L0 FPGA_DEFS="NO_XSHA NO_ZK"    vivado -mode batch -source fpga/basys3/build.tcl -tclargs fpga/basys3/firmware/selftest.mem 96
FPGA_TAG=L1 FPGA_DEFS="NO_XSHA"          vivado -mode batch -source fpga/basys3/build.tcl -tclargs fpga/basys3/firmware/selftest.mem 96
FPGA_TAG=L2 FPGA_DEFS="NO_ZK NO_ENGINE"  vivado -mode batch -source fpga/basys3/build.tcl -tclargs fpga/basys3/firmware/selftest.mem 96
FPGA_TAG=L5 FPGA_DEFS="NO_ZK"            vivado -mode batch -source fpga/basys3/build.tcl -tclargs fpga/basys3/firmware/selftest.mem 96
```
Send back `fpga/basys3/out/L*/*/utilization.rpt` (and `timing_summary.rpt` if you want the clock per level). The Yosys estimates to compare against are in `experiments/synthesis/ladder_area_yosys.csv`.

### 6.4 Re-measure SLotH on your machine (1 hour; replaces published numbers)
> **Done (28 December 2026).** Signing is within 0.4% of the published cycles for 128s and 128f. Results, logs and method: `experiments/sloth_rerun/README.md`.

This could not be run in the authoring environment. In a separate folder: `git clone https://github.com/slh-dsa/sloth`, install Verilator and a RISC-V GCC (`riscv64-unknown-elf-` or `riscv64-linux-gnu-` via `make XCHAIN=...`), read its README for the SHA2-128 test selection, run `make veri`, and send the cycle lines for SLH-DSA-SHA2-128s/128f keygen, sign, verify. That gives an apples-to-apples row for `docs/RELATED_WORK.md` and also their CPI.
