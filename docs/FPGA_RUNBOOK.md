# Basys 3 hardware validation: runbook

Goal: replace simulation-only claims with measurements on the real XC7A35T: (1) does it **fit and meet timing** (Vivado), (2) does the **SoC run the firmware correctly on silicon** and give **the same cycle counts as the simulator**, (3) **wall-clock time** of SLH-DSA verify, **sign** and **keygen**, including the full signature checked byte-for-byte against the known-answer signature, (4) **power**.

Everything below is written and was checked in simulation/Yosys here; **it has not yet been run in Vivado or on a board** (the authoring environment had no Vivado and no access to your computer). Expect to fix small Vivado-version details; paste any error and it can be fixed quickly.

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
It tries 100, 83.3, 66.7, then 50 MHz and stops at the first clock that meets timing, writing `fpga/basys3/out/top.bit`, `fpga/basys3/out/BUILD_RESULT.txt` (the clock to pass to the capture script) and, per clock, `out/<MHz>MHz/{utilization,timing_summary,power}.rpt`. To try specific clocks only: add the dividers, e.g. `-tclargs <image> 120 160` (core MHz = 1000 / (divider/8)).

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

Capture each with `fpga_run.py --tag <name>`; use `--timeout 3600` for the long ones. The script writes `experiments/fpga/<tag>.log` and `.csv`, with, per operation, the on-chip cycle count, the time those cycles take at the clock, and the host-measured interval between result lines (an independent check of the clock frequency).

## 4. What counts as success
1. Timing met at ≥ 50 MHz (report the highest clock that met timing; that is Fmax-achieved, not a guarantee).
2. Board cycle counts **identical** to simulation for every verify (they are the same RTL, so any difference is a bug in the board flow, not noise).
3. `valid=1`, `fallbacks=0` on every line; sign and keygen compare equal to the KAT (`valid=1`).
4. Host interval ≈ cycles / clock (within about 5%).

## 5. Evidence audit: what is solid and what is still an assumption

| Claim | Status |
|---|---|
| SHA-256 instructions are correct (FIPS 180-4) | **Verified**: 6 per-instruction RTL proofs, NIST vectors, S3 proof is mutation-tested |
| The SLH-DSA software is correct | **Verified**: the vendored library passes NIST ACVP (214/214) on the host; the firmware verifies a real signature and rejects a tampered one on all four backends in RTL simulation |
| Cycle counts (S0/S1/S2/S3, 128s/128f, Clang/GCC) | **Measured** on the cycle-accurate RTL simulation of the full SoC, with a PC profile; **not yet measured on silicon** (step 3) |
| 6–8.6× over software, 3–3.8× over standard Zbb/Zknh | **Measured in simulation**. Caveat: the Zbb/Zknh baseline is implemented as a coprocessor with PicoRV32's handshake overhead, which is pessimistic for it; a tighter S1 would narrow the gap. Must be stated in the paper. |
| Area (about 5.0k LUTs, 2.2k FFs, 32 BRAM) | **Yosys estimate only**; Vivado numbers come from step 1 |
| Clock frequency, power, wall-clock time | **Unknown** until steps 1–3 |
| Signing / keygen speed-ups | **Not yet measured** (too long for simulation); step 3 provides them |
| Novelty relative to published work | **Not yet established**: the systematic literature check (roadmap 0.7) is outstanding |

Only items marked Verified or Measured should appear in the paper as results; everything else is a hypothesis until the board run is done.
