# Basys 3 hardware validation: runbook

Goal: replace simulation-only claims with measurements on the real XC7A35T: (1) does it **fit and meet timing** (Vivado), (2) does the **SoC run the firmware correctly on silicon** and give **the same cycle counts as the simulator**, (3) **wall-clock time** of SLH-DSA verify, **sign** and **keygen**, including the full signature checked byte-for-byte against the known-answer signature, (4) **power**.

**Status (27 December 2026):** run with Vivado 2017.4 on a Basys 3, for two versions of the SHA-256 message schedule:
* **Current design (sliding-window schedule, commit `393089b`):** meets timing at **83.3 MHz** (90.9 and 100 MHz do not). `selftest` and `verify_128s` pass on the board at that clock. Sign, keygen and 128f have **not** been run on it. Vivado reports: `fpga/basys3/out/`; board logs: `experiments/fpga/*_83mhz.*`.
* **Previous design (indexed schedule):** meets timing at 50 MHz (66.7, 83.3 and 100 MHz do not). The selftest and all six workloads pass. Vivado reports: `experiments/synthesis/basys3_indexed_schedule/`; board logs: the other files in `experiments/fpga/`.

**Power has not been measured** for either: only Vivado's estimate exists.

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
| The SLH-DSA software is correct | **Verified**: the vendored library passes NIST ACVP (214/214) on the host; the firmware verifies a real signature and rejects a tampered one on all four backends in RTL simulation. **On the board** (previous design, 50 MHz): verify, sign and keygen match the known-answer data on all four backends (128s and 128f); the tampered signature is rejected on S1, S2 and S3 (the prebuilt images skip that test on S0). On the current design at 83.3 MHz, `selftest` and `verify_128s` pass, including tamper rejection on S1, S2 and S3 |
| Cycle counts (S0/S1/S2/S3, 128s/128f) | **Measured on the board** (Clang images). For `selftest.mem` and `verify_128s.mem`, a Vivado simulation of the same image gives identical counts on every line. The other images were not re-simulated; their verify counts are within 17 cycles of `experiments/fips205/verify_cycles.csv`, which comes from an older firmware build. The current design gives exactly the same board counts as the previous one for `selftest` and `verify_128s`; the other images have not been run on it. GCC counts: **simulation only** |
| 6–8.6× over software, 3–3.8× over standard Zbb/Zknh (verify) | **Board (Clang)**: 6.1× / 3.0× for 128s, 6.4× / 3.1× for 128f. The upper ends (8.6×, 3.8×) are GCC results, **measured in simulation only**. Caveat: the Zbb/Zknh baseline is implemented as a coprocessor with PicoRV32's handshake overhead, which is pessimistic for it; a tighter S1 would narrow the gap. Must be stated in the paper. |
| Area | **Measured (Vivado, post-route)**. Current design at 83.3 MHz: 3,364 LUTs (16.2%), 2,272 FFs (5.5%), 32 BRAM tiles (64%), 0 DSPs. Previous design at 50 MHz: 4,106 LUTs (19.7%), 2,276 FFs, 32 BRAM tiles, 0 DSPs |
| Clock frequency | **Measured (Vivado)**. Current design: 83.3 MHz meets timing (WNS +0.128 ns); 90.9 MHz misses by 0.097 ns and 100 MHz by 0.841 ns. The worst path is now round counter → round adders → `h0`. Previous design: 50 MHz met (WNS +2.181 ns), 66.7 MHz missed (WNS −1.434 ns). These are the highest clocks achieved, not Fmax |
| Wall-clock time | **Measured on the board**. Current design at 83.3 MHz, S3: 128s verify 0.082 s; sign, keygen and 128f **not yet run**. Previous design at 50 MHz, S3: 128s verify 0.136 s, sign 121.9 s, keygen 14.8 s; 128f verify 0.364 s, sign 5.84 s, keygen 0.231 s. These are cycles / clock. The PC-side interval agrees within 5% for every operation longer than 5 s (50 MHz runs only) and is too coarse to check shorter ones |
| Power | **Estimate only**: Vivado reports 0.194 W total on-chip (0.120 W dynamic) for the current design at 83.3 MHz and 0.189 W (0.116 W dynamic) for the previous one at 50 MHz, at medium confidence, without a simulation activity file. Not measured on the board |
| Signing / keygen speed-ups (S3) | **Measured on the board** (Clang, previous design at 50 MHz). Sign: 6.6× over S0 and 3.2× over S1 (128s); 6.7× and 3.2× (128f). Keygen: 7.1× and 3.4× (both sets). The S1 caveat above applies |
| Novelty relative to published work | **Not yet established**: the systematic literature check (roadmap 0.7) is outstanding |

Only items marked Verified or Measured should appear in the paper as results, stating whether the figure comes from the board, Vivado or simulation; everything else is an estimate or a hypothesis.
