/* Standard RISC-V Zbb / Zknh instructions used by the S1 baseline, emitted with .insn so the
 * code assembles with -march=rv32i (the SoC provides them through the zbb_zknh_pcpi coprocessor). */
#ifndef ZK_ISA_H
#define ZK_ISA_H
#include <stdint.h>

#define ZK_I(name, imm12)                                                              \
  static inline uint32_t name(uint32_t x)                                              \
  { uint32_t r; __asm__ volatile(".insn i 0x13, 1, %0, %1, " #imm12 : "=r"(r) : "r"(x)); return r; }

ZK_I(zk_sha256sum0, 0x100)
ZK_I(zk_sha256sum1, 0x101)
ZK_I(zk_sha256sig0, 0x102)
ZK_I(zk_sha256sig1, 0x103)

static inline uint32_t zk_rev8(uint32_t x)
{ uint32_t r; __asm__ volatile(".insn i 0x13, 5, %0, %1, 0x698" : "=r"(r) : "r"(x)); return r; }
static inline uint32_t zk_ror(uint32_t x, uint32_t n)
{ uint32_t r; __asm__ volatile(".insn r 0x33, 5, 0x30, %0, %1, %2" : "=r"(r) : "r"(x), "r"(n)); return r; }
static inline uint32_t zk_andn(uint32_t x, uint32_t y)
{ uint32_t r; __asm__ volatile(".insn r 0x33, 7, 0x20, %0, %1, %2" : "=r"(r) : "r"(x), "r"(y)); return r; }
#endif
