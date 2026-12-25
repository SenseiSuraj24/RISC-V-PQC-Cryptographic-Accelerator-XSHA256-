/* Checks every Zbb/Zknh PCPI op against a C reference on pseudo-random inputs. */
#include <stdint.h>
#include "soc_io.h"
#include "zk_isa.h"
static uint32_t R(uint32_t x, uint32_t n) { n &= 31; return n ? (x >> n) | (x << (32 - n)) : x; }
int main(void)
{
  uint32_t x = 0x12345678u, y, bad = 0, i;
  for (i = 0; i < 64; i++)
  {
    x = x * 1664525u + 1013904223u; y = x ^ (x >> 13);  /* no multiply needed beyond LCG; __mulsi3 from rt */
    if (zk_sha256sum0(x) != (R(x,2) ^ R(x,13) ^ R(x,22))) bad++;
    if (zk_sha256sum1(x) != (R(x,6) ^ R(x,11) ^ R(x,25))) bad++;
    if (zk_sha256sig0(x) != (R(x,7) ^ R(x,18) ^ (x >> 3))) bad++;
    if (zk_sha256sig1(x) != (R(x,17) ^ R(x,19) ^ (x >> 10))) bad++;
    if (zk_rev8(x) != (x << 24 | (x & 0xff00) << 8 | (x >> 8 & 0xff00) | x >> 24)) bad++;
    if (zk_ror(x, y) != R(x, y)) bad++;
    if (zk_andn(x, y) != (x & ~y)) bad++;
  }
  soc_puts("ZKTEST mismatches="); soc_print_dec(bad); soc_puts(bad ? "\nZKTEST: FAIL\n" : "\nZKTEST: PASS\n");
  soc_sim_finish(bad == 0);
  return 0;
}
