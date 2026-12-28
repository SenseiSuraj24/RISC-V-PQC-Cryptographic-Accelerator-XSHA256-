# Phase 4 plan: where the S5 cycles go and what to do about it

## 1. Profile of 128f signing on S5 (simulation, PC sampling, `experiments/fips205/profile_s5_128f_sign_clang.txt`)
Total 35.6M cycles (the profile also counts reset/startup, 36.7M samples). Board and simulation agree to within 32 cycles, so the simulation profile is representative.

| bucket | cycles | share | what it is |
|---|---|---|---|
| engine wait (106,529 hashes x about 87 cycles) | about 9.3M | **25%** | the hardware doing useful SHA-256 work |
| CPU work inside the hooks (`slh_hw_chain`, `slh_hw_f`, `slh_hw_h`) minus the wait | about 12.2M | **33%** | readiness check, ADRS shifts, 3 + 2 + 4 custom instructions and their handshakes, bswap, unaligned fallbacks |
| `memcpy` / `memset` | 5.1M | 14% | library buffer copies (sk/pk/tree nodes, signatures) |
| `__udivsi3`/`__udivdi3` | 1.7M | 5% | index arithmetic in the library (no divider in the core) |
| other library code | the rest | about 23% | WOTS+ checksum, tree traversal, FORS, address setters |

Reading: even a perfect (zero-overhead) CPU would leave the hash at 25% of today's time, i.e. at most about 4x faster; SLotH sits at roughly that limit (87 cycles per hash). The biggest single target is the 33% of CPU work wrapped around every engine call, then the library glue.

## 2. Proposed work, in order of expected benefit per effort
1. **Persistent hardware context.** Keep ADRS and the unchanging parts in engine registers and send only the fields that changed (chain index, keypair, tree height/index) with one instruction each, as SLotH does with its held ADRS. Today every F re-sends 3 address instructions plus 2 message instructions plus 4 reads. Expected: cut the hook overhead by half or more.
2. **PRF with SK.seed held in hardware** (also removes the secret key from CPU registers on that path), and **an engine instruction for the whole WOTS+ `wots_chain` = PRF + chain**, which is the dominant call in keygen and signing. Fuses two engine runs and the glue between them.
3. **Overlap loading with compression in the engine** (parallel load of the 16 words, keep 64 rounds): 87 to about 66 cycles per hash, 25% of the hash time.
4. **T_l (WOTS public-key compression, 560 bytes, multi-block)** and tree-hash steps in hardware. These are what remains outside the chain engine in keygen.
5. **Cheaper index arithmetic in software** (avoid 64-bit division in tree index handling; precomputed shifts) and **word-wise copies** in the hot library paths (done via the runtime already; the remainder is library structure).
6. **Core**: PicoRV32 averages CPI 4.19. Options: enable PicoRV32's fast multiplier/divider (area) or move to a pipelined core (large redesign). Only worth it if the paper needs parity with SLotH's cycle counts; report instruction counts regardless.
7. **100 MHz timing**: register the round constant one cycle early (critical path starts at the round counter; +0.8 ns missing at 100 MHz). No cycle change.

## 3. Decision points for the paper
* If the goal is to be competitive with SLotH in cycles, items 1 to 4 are required and may still leave a 1.5 to 2x gap because of the core.
* If the goal is a clean, honest study (ISA ladder, standard-instruction baseline, board-verified), the current S5 is already a result; the paper then needs the SLotH comparison table, instruction counts, power measurement, and 192/256 coverage (F/PRF are SHA-256 for all SHA2 sets, so the chain engine generalises to n = 24/32; H/T_l need SHA-512 at categories 3 and 5, which is a different unit).

## 4. Open measurements that do not need new hardware
* Power on the board (USB meter or on-board current sense), instead of Vivado's estimate.
* Instruction counts per backend (already in the CSVs, `insns=`).
* 128f S4 numbers for the ladder table (one more run).
