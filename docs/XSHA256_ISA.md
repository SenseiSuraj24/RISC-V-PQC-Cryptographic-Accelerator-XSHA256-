# XSHA256 Custom Instruction Set Architecture (ISA) Specification

## 1. Overview
The XSHA256 extension is a private cryptographic instruction set extension for RISC-V RV32I cores (specifically targeting PicoRV32 via the Pico Co-Processor Interface, PCPI).
It accelerates the SHA-256 cryptographic hash function (NIST FIPS 180-4) by executing the SHA-256 message schedule expansion and compression datapath in dedicated hardware.

The SHA-256 instructions use the standard RISC-V `custom-0` opcode space (`opcode = 7'b0001011` / `0x0B`). The SLH-DSA engine instructions (section 5) use `custom-1` (`opcode = 7'b0101011` / `0x2B`).

## 2. Canonical Instruction Encoding Table

| Instruction | opcode (6:0) | funct3 (14:12) | funct7 (31:25) | rs1 (19:15) | rs2 (24:20) | rd (11:7) | Accelerator Latency | Hardware Action |
|:------------|:-------------|:---------------|:---------------|:------------|:------------|:----------|:--------------------|:----------------|
| `sha256.init` | `0001011` (0x0B) | `000` | `0000000` | reserved (x0) | reserved (x0) | reserved (x0) | 1 cycle | Resets internal A..H registers to FIPS 180-4 standard IV ($H^{(0)}$) or resets accumulators. Clears round counter ($t=0$) and rolling buffer index. |
| `sha256.load` | `0001011` (0x0B) | `001` | `0000000` | $rs1$ = 32-bit word | reserved (x0) | reserved (x0) | 1 cycle | Stores 32-bit big-endian message word into slot $load\_idx$ of the 16-word message schedule window and increments $load\_idx$. |
| `sha256.round` | `0001011` (0x0B) | `010` | `0000000` | reserved (x0) | reserved (x0) | reserved (x0) | 1 cycle | Computes $W[t]$ (rolling schedule expansion for $t \ge 16$), applies round constants $K[t]$, executes single compression round on $A..H$, and increments round counter $t$. On $t=63$, accumulates into hash state. |
| `sha256.getstate` | `0001011` (0x0B) | `011` | `0000000` | $rs1[2:0]$ = index | reserved (x0) | $rd$ = state word | 1 cycle | Copies 32-bit state word $H[rs1[2:0]]$ (0 for H0/A through 7 for H7/H) into general-purpose register $rd$. |
| `sha256.compress` | `0001011` (0x0B) | `100` | `0000000` | reserved (x0) | reserved (x0) | reserved (x0) | 64 cycles | Autonomous block compression: hardware asserts `pcpi_wait` and executes all 64 rounds sequentially in 64 clock cycles, performing block accumulation on completion. |
| `sha256.savemid` | `0001011` (0x0B) | `101` | `0000000` | reserved (x0) | reserved (x0) | reserved (x0) | 1 cycle | Copies the chaining value H0..H7 into the 256-bit MID register. H is unchanged. |
| `sha256.loadmid` | `0001011` (0x0B) | `110` | `0000000` | reserved (x0) | reserved (x0) | reserved (x0) | 1 cycle | Copies MID into H0..H7. Use only between blocks. MID is unchanged and can be reused. |
| `sha256.load2` | `0001011` (0x0B) | `111` | `000000s` | $rs1$ = first word | $rs2$ = second word | reserved (x0) | 2 cycles | Loads $rs1$, then $rs2$, as the next two message words. |

**Byte-swap flag (`s` = funct7[0]).** On `load`, `load2` and `getstate`, setting funct7 to `0000001` reverses the bytes of each operand or of the returned word (SHA-256 is big-endian, RV32I memory is little-endian). With funct7 = `0000000` these instructions behave as in the original version.

`savemid`, `loadmid`, `load2` and the flag form the S3 extension. `init` does not clear MID; reset sets MID to the standard IV. Rationale and measurements: `docs/PHASE2_REPORT.md`.

## 3. R-Type Instruction Format

```text
 31         25 24     20 19     15 14   12 11      7 6            0
+-------------+---------+---------+------+---------+---------------+
|   funct7    |   rs2   |   rs1   |funct3|   rd    | custom-0      |
|   0000000   |  00000  |  src1   |000.. |  dest   | 0001011 (0x0B)|
+-------------+---------+---------+------+---------+---------------+
```

## 4. Architectural Notes
- The message schedule is a sliding window of 16 32-bit registers. Slot 0 always holds the word of the current round, $W[t]$, and slot $i$ holds $W[t+i]$. The round logic therefore reads a fixed register, not a 16:1 multiplexer.
- After each round the window shifts down by one slot and slot 15 receives the next word, computed from fixed slots 14, 9, 1 and 0:
  $$W[t+16] = \sigma_1(W[t+14]) + W[t+9] + \sigma_0(W[t+1]) + W[t]$$
- Software is freed from calculating the 48 extended words in software, drastically reducing instruction count and memory register pressure.

## 5. SLH-DSA Engine Instructions (S4 and S5)
These use the `custom-1` opcode (`0101011` / `0x2B`) and the same R-type format. RTL: `rtl/pcpi/slh_engine.sv`.

| Instruction | funct3 | funct7 | rs1 | rs2 | rd | Hardware Action |
|:---|:---|:---|:---|:---|:---|:---|
| `slh.adrs` | `000` | `[1:0]` = index 0 to 2, `[2]` = byte-swap | word | word (unused for index 2) | reserved (x0) | Writes the 22-byte compressed address: words 0 and 1, 2 and 3, then 4. |
| `slh.msg` | `001` | `[1:0]` = index 0 to 3, `[2]` = byte-swap | word | word | reserved (x0) | Writes message words M[2 × index] and M[2 × index + 1]. |
| `slh.go` | `010` | `[1]` = 32-byte message (H) | first hash address | number of steps | reserved (x0) | Runs that many chained hashes, adding 1 to the hash address each step. The CPU waits. One step takes 87 cycles; 0 steps leaves the message unchanged. |
| `slh.out` | `011` | `[0]` = byte-swap | word index 0 to 3 | reserved (x0) | result word | Reads one word of the 16-byte result. |

- MID must hold the PK.seed chaining value before `slh.go` (`sha256.savemid`). The engine does not change MID, but it does overwrite the core's hash state.
- S4 uses one `slh.go` per hash; S5 uses one per WOTS+ chain. Only n = 16 (128s and 128f) is supported.
