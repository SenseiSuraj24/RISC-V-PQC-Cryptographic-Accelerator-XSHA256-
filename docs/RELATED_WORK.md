# Related work and honest positioning

> **Update (28 December 2026): three papers were read in full text, and one of them narrows our claims.**
> * **Wang et al., "XMSS and Embedded Systems: XMSS Hardware Accelerators for RISC-V" (SAC 2019, ePrint 2018/1225) is the closest work in method.** The note further down that no XMSS-on-RISC-V paper could be identified is out of date. On one VexRiscv (Murax) system on a Cyclone V board they add, step by step: SHA-256; SHA-256 with fixed XMSS padding and an optional stored first block (our S3 midstate idea); a WOTS chain unit (our S5 idea); a leaf unit. Key generation gains 3.8x, 5.4x, 23.9x and 54.1x in wall-clock time (their Table 6). They also report that moving data to the accelerator can cost more than the hash.
> * **So neither "a measured ladder" nor "restoring the seed state" is new as an idea.** What remains ours: SLH-DSA (FIPS 205) instead of XMSS, custom instructions instead of a bus peripheral, the standard Zbb/Zknh baseline on the same core, and the cycle and instruction breakdown per level.
> * **SLotH re-run (29 December 2026, `experiments/sloth_rerun/`)**: our own Verilator run of its public source reproduces its published cycles within 0.3-2.8% (signing within 0.4%) and its known-answer tests pass. Instruction counts for one signature, excluding its polling loop: 128f 0.73M against 6.76M for S5, 128s 15.4M against 131M. The cycle gap is therefore mostly software work around each hash call, not the hash unit.
> * **SLotH**: every cycle count in section 2 was checked against its Table 5, and the 3,023 + 2,463 LUTs against its Table 3.
> * **SPHINCSLET** (Table 6, SHA2, XC7A200T at 110 MHz, no CPU): 128s 6,767 LUTs, sign 93,893,056 cycles, verify 179,919; 128f 6,787 LUTs, sign 5,030,577, verify 536,769. S5 needs 7.5x / 6.7x and 7.1x / 5.8x as many cycles.

Sources read in full: Saarinen, "Accelerating SLH-DSA by Two Orders of Magnitude with a Single Hash Unit" (SLotH, CRYPTO 2024, IACR ePrint 2024/367; read via the copy in the NIST PQC conference proceedings and the project README, because iacr.org served a bot challenge that was not bypassed). Read only as slides/abstracts: SPHINCSLET (NIST 2025 talk, 18 slides, numbers only as plots) and Crypto-RV (arXiv 2602.04415, 6 pages). Search snippets only, not yet read: RVSLH (CityU HK), the SHA2+ OpenTitan accelerator [29 in SLotH], PESA, the XMSS-on-RISC-V work. **A final literature table needs those to be read too.**

## 1. The closest work: SLotH
SLotH is a memory-mapped SLH-DSA accelerator beside a small RV32IMC control core (its own "pug" core in the open-source release; the paper says any RV32IMC core such as Ibex or VeeR can replace it, and uses Ibex only as the ASIC area baseline). Its SHA2-256 unit already does what our S4/S5 do: it stores the PK.seed chaining value ("key-dependent IV"), extracts the 22-byte ADRSc from a held ADRS, formats F/PRF/H/T_l blocks (with an unaligned-write mirror for the 22-byte offset), pads automatically, and runs Winternitz chains autonomously (hash address incremented, at most 2 extra cycles per iteration). A compression takes 64 cycles. It supports all 12 parameter sets (SHA2-512 unit for categories 3/5) and has a side-channel-protected SHAKE option.

**So the idea "build the SLH-DSA block in hardware and iterate chains autonomously" is not new, and must not be claimed as new.**

## 2. Numbers side by side (cycles, SHA2 category 1, no side-channel protection)
| | SLotH (pug RV32IMC, XC7A100T, 100 MHz) | This work, S5 (PicoRV32 RV32I, XC7A35T, 90.9 MHz, board) | ratio ours / SLotH |
|---|---|---|---|
| 128f keygen | 358,494 | 1,199,310 | 3.3x |
| 128f sign | 9,127,150 | 35,576,802 | 3.9x |
| 128f verify | 691,186 | 3,112,742 | 4.5x |
| 128s keygen | 22,709,640 | 75,364,974 | 3.3x |
| 128s sign | 190,085,952 | 701,126,100 | 3.7x |
| 128s verify | 268,445 | 1,200,682 | 4.5x |
| 128s sign, wall clock | 1.90 s at 100 MHz | 7.71 s | 4.1x |
| 128f sign, wall clock | 0.091 s | 0.391 s | 4.3x |
| cycles per high-level hash (128s sign) | 87 | about 321 | 3.7x |

**SLotH is about 3.3x–4.5x faster than our S5 in every row.** Their per-hash cost (87 cycles) is essentially the 64-cycle compression plus a little; ours is about 320 because the CPU still spends most of its time around each engine call (section 3). No claim of being faster than, or better than, SLotH is supportable.

Caveats that make the comparison less one-sided (state them, do not use them to hide the gap):
* Different CPUs. SLotH's cycle counts come from its own small RV32IMC "pug" core (re-run here, see below); PicoRV32 is a multi-cycle RV32I core (CPI 4.19 here) with no multiplier and no compressed instructions. Part of our overhead is the core, not the instruction set. Instruction counts (not cycles) are the fairer measure of the software work: S5 128f sign executes 6.76M instructions; SLotH executes 2.80M, of which 2.06M only poll the hash unit, so 0.73M do other work. The gap is mainly software work around each hash call, not the core's CPI.
* **Re-run (28 December 2026):** SLotH's own simulation gives signing within 0.4% of the published cycles, key generation within 1.6% and verification within 2.8%, with its known-answer tests passing. Data: `experiments/sloth_rerun/`.
* Different FPGA part and tool version (Vivado 2023.2 vs 2017.4).
* Area (published): CPU + SHA2-256 unit about 3,023 + 2,463 = 5,486 LUTs on Artix-7 (their Table 3); full system with all algorithms 14,428 LUTs. Ours: 4,064 LUTs for the complete SoC (CPU, XSHA256 unit with engine, Zbb/Zknh coprocessor, UART) after place and route, 32 BRAM tiles for both. Different counting rules (Vivado post-route vs their synthesis table), so only "same order of magnitude, ours not larger" can be said.
* They support 12 parameter sets; we support 2 (n = 16) in hardware.

## 3. What the other works are
* **SPHINCSLET** (Deshpande et al.): standalone FPGA accelerator (not an ISA extension), SHA2 variant 6K–15K LUTs, claims the fastest SHA2-based SLH-DSA hardware (2–4x signing speed-up over earlier hardware). A different design point: bigger and faster, no CPU.
* **RVSLH** (CityU HK): custom RISC-V SIMD instructions, but for Keccak/SHAKE variants, not SHA2.
* **Crypto-RV** (arXiv 2602.04415): a general multi-hash RISC-V co-processor (34,704 LUTs on a ZCU102 at 160 MHz), not SLH-DSA-specific.
* **SHA2+ OpenTitan accelerator** [SLotH ref 29]: 64-cycle SHA2-256 plus firmware, 4.95M cycles for 256s verify; SLotH attributes the gap to firmware bottlenecks and missing hash-formatting hardware. This is the same effect we measured in S3 (hash fast, rest slow).

## 4. What this work can honestly claim
1. **A tightly coupled instruction-set extension** (PCPI/custom opcodes) rather than a memory-mapped peripheral, on a core and board that nearly every student lab owns (Basys 3, 4,064 LUTs, 19.5% of the part).
2. **A measured ladder on one core and one library**: S0 software, S1 the ratified Zbb/Zknh scalar crypto instructions, S2 a baseline SHA-256 instruction set, S3 +midstate/load2/swap, S4 +block assembler, S5 +chain engine; all verified against known-answer data on the board. The standard-instruction baseline (S1) is something SLotH does not report. Caveat: our S1 sits behind PicoRV32's slow coprocessor handshake.
3. **A quantified decomposition of where the time goes**, step by step (hash, glue, library), including the finding that a fast hash instruction alone gives only 6x and most of the rest needs hardware message formatting.
4. **A reproducible, fully open artefact** with proofs (mutation-tested), scripts and board logs.
5. What it is *not*: faster, smaller or more complete than SLotH. A reviewer who knows SLotH will ask for the comparison in section 2 first; the paper must contain it.

## 5. What would make the work stronger
* Close the gap to SLotH's per-hash cost (Phase 4, `docs/PHASE4_PLAN.md`): if S5 reaches within about 1.5x of SLotH on a weaker core, "tight ISA integration achieves comparable results at lower area" becomes a defensible, interesting claim; as is, it is not.
* Report instruction counts as well as cycles, to separate the effect of the core from the effect of the extension.
* Done: SLotH was run in Verilator (`experiments/sloth_rerun/`).

## Additional works read (abstract level, checked against the source page)

| Work | What it is | Relevance | Read |
|---|---|---|---|
| **Trident**, Bao, Ennis, Morozov, Xie, IEEE FCCM 2026, ePrint 2026/837 | FPGA accelerator for the XMSS tree and WOTS+ chains of SLH-DSA; a "triangle hash unit" runs up to three hashes in parallel; caching scheme for intermediate values; all parameter sets; up to 8.6x faster signing, 5.4x faster verification; 34.6x area-delay product on UltraScale+ for 128s | Newest standalone accelerator; shows that parallel hash units, not only fused chains, are the other route. Must be cited and compared in text; they report speed-ups against a baseline we have not checked | abstract only |
| **SPHINCSLET**, Deshpande et al., ACM TECS 2025, ePrint 2025/621 | Standard-compliant parameterizable accelerator; Artix-7; SHAKE256 version under 10.8K LUTs; SHA-2 version 6K-15K LUTs and 2x-4x faster signing than existing SHA-2 SLH-DSA hardware; claims the fastest SHA-2 SLH-DSA to date | Same FPGA family as ours but a standalone accelerator without a CPU in the loop; their SHA-2 area (6K-15K LUTs) is larger than our whole SoC (4.1K) while signing is much faster; cycle numbers must be read from the paper's tables before a table row is written | abstract only |
| **RVSLH**, IEEE TVLSI 2025 | RISC-V processor with custom SIMD instructions and units for Keccak, for SHAKE-based SLH-DSA | Closest in spirit (ISA extension) but SHAKE only, so the SHA-2 variants studied here are not covered; no cycle figures found in the search results | abstract only |
| **SLotH** side-channel remark (Saarinen) | SLH-DSA with CPU-side hashing can leak SK.seed through side channels | Applies to our S0-S3 and also S4/S5 (SK.seed passes through CPU registers); state as a limitation | read in the NIST copy |
| OpenTitan | Supports SPHINCS+ verification using its general-purpose hash accelerator; its SHA-2 block is less side-channel hardened than its SHAKE block | Context for deployment; no SHA2+ cycle count was found, so none is quoted | blog and talk only |

Not found: no source named "PESA" for SLH-DSA turned up in two searches. It is not cited anywhere until a real reference is in hand. (The XMSS-on-RISC-V paper has since been found and read: see the update at the top.)

Still to do before submission: read the full text of Trident for its cycle and area tables (SPHINCSLET is done); IEEE TVLSI (RVSLH) needs institutional access.
