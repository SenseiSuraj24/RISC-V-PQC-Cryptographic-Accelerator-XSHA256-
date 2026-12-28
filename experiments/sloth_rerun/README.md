# SLotH re-run
Our own simulation of SLotH (Saarinen, CRYPTO 2024) for SLH-DSA-SHA2-128s and 128f, 28 December 2026.

* Source: https://github.com/slh-dsa/sloth, commit `c41de2a`. Verilator 5.020, GCC 13.2.0 with SLotH's own flags (`-O2 -mabi=ilp32 -march=rv32imc`), the compiler version its paper names.
* `*_clk.log`: SLotH's own speed test (`clk_test`), 100 runs for 128f and 10 for 128s. The paper averages 100 runs. `*_kat.log`: its known-answer tests, 10 for 128f and 1 for 128s, all passing.
* `sloth_rerun.csv`: summary, made with `python summarise.py . 128f_clk 128s_clk 128f_kat 128s_kat`.
* `build.sh`: the build, tidied after the run (paths and run counts are now arguments). The tidied version was rebuilt from scratch: its 128s and 128f speed-test firmware and 128f known-answer firmware are identical to the ones used. The 128s known-answer firmware differs because its message buffer is now larger, and that version was not run.

| | measured | published | difference |
|---|---|---|---|
| 128f keygen | 363,993 | 358,494 | +1.5% |
| 128f sign | 9,160,141 | 9,127,150 | +0.4% |
| 128f verify | 695,620 | 691,186 | +0.6% |
| 128s keygen | 22,851,729 | 22,709,640 | +0.6% |
| 128s sign | 190,577,889 | 190,085,952 | +0.3% |
| 128s verify | 275,938 | 268,445 | +2.8% |

Verification time depends on the signature, so 10 runs give a rougher average for 128s. The constant key generation difference is not explained; one possible cause is the C library (picolibc here).

## What we changed
* Test selection in `drv/test_bench.c`.
* `rtl/pug_rv32.v`: the simulation-only program counter log is replaced by counters, printed when the firmware reads the clock (`[TICK] cycles instructions polls`). They do not feed back into the design.
* C library: picolibc instead of newlib, with a small start-up file (`crt0.S`).

## Instructions
"Polling" is the two-instruction loop that waits for the hash unit.

| sign | SLotH, all | of which polling | SLotH, other | S5 |
|---|---|---|---|---|
| 128f | 2,795,731 | 2,063,285 | 732,446 | 6,759,829 |
| 128s | 58,383,722 | 42,988,208 | 15,395,514 | 131,098,055 |

S5 stalls the processor instead of polling, so the fair comparison is with the "other" column: S5 executes 9.2 (128f) and 8.5 (128s) times as many instructions.
