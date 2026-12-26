/* Backend self-test: the library's SHA-256 (init/update/final) must give identical digests with
 * the S0 software compression and the S2 XSHA256 backend, for message lengths that exercise
 * 1, 2, 3 and 4 compression blocks (continuation path). Fast: runs in well under 1M cycles. */
#include <stdint.h>
#include <stddef.h>
#include "soc_io.h"
#include "sha2_api.h"
#include "backend.h"

static void hex8(const uint8_t *p) { int i; for (i = 0; i < 4; i++) soc_print_hex(p[i], 2); }

int main(void)
{
  static const size_t lens[] = {0, 3, 55, 56, 64, 100, 119, 120, 200};
  static uint8_t msg[256];
  uint8_t d0[32], d2[32], d3[32];
  size_t k, i;
  int pass = 1;
  for (i = 0; i < sizeof msg; i++) msg[i] = (uint8_t)(i * 31 + 7);

  for (k = 0; k < sizeof lens / sizeof lens[0]; k++)
  {
    uint64_t c0, c1, c2, c3;
    int same = 1;
    g_backend = BK_SW;  backend_stats_reset();
    c0 = get_cycles(); sha2_256(d0, msg, lens[k]); c1 = get_cycles();
    g_backend = BK_XSHA_V2; backend_stats_reset();
    c2 = get_cycles(); sha2_256(d2, msg, lens[k]); c3 = get_cycles();
    g_backend = BK_XSHA_V3; backend_stats_reset();
    sha2_256(d3, msg, lens[k]);
    for (i = 0; i < 32; i++) if (d0[i] != d2[i] || d0[i] != d3[i]) same = 0;
    soc_puts("SELFTEST len="); soc_print_dec(lens[k]);
    soc_puts(" sw_cycles="); soc_print_dec(c1 - c0);
    soc_puts(" s2_cycles="); soc_print_dec(c3 - c2);
    soc_puts(" hw_blocks="); soc_print_dec(g_st_hw_blocks);
    soc_puts(" fallbacks="); soc_print_dec(g_st_fallback);
    soc_puts(" digest="); hex8(d2);
    soc_puts(same ? " MATCH\n" : " MISMATCH\n");
    if (!same || g_st_fallback) pass = 0;
  }
  /* --- per-case dispatcher cost, measured directly on the compression hook --- */
  {
    static uint32_t sp[8 + 24];
    static const uint32_t iv_raw[8] = {0x67e6096au, 0x85ae67bbu, 0x72f36e3cu, 0x3af54fa5u,
                                       0x7f520e51u, 0x8c68059bu, 0xabd9831fu, 0x19cde05bu};
    uint64_t t0, t1;
    uint32_t mid[8];
    for (i = 0; i < 16; i++) sp[8 + i] = (i < 8) ? 0x01010101u * (uint32_t)(i + 1) : 0u; /* seed-block shape */
    for (k = 0; k < 3; k++)
    {
      int bk = (k == 2) ? BK_XSHA_V3 : (int)k; /* 0 = software, 1 = S2, 3 = S3 */
      g_backend = bk; backend_stats_reset();
      for (i = 0; i < 8; i++) sp[i] = iv_raw[i];
      t0 = get_cycles(); sha2_256_compress(sp); t1 = get_cycles();
      soc_puts("CASE backend="); soc_print_dec(bk); soc_puts(" iv_block cycles="); soc_print_dec(t1 - t0); soc_puts("\n");
      for (i = 0; i < 8; i++) mid[i] = sp[i];
      t0 = get_cycles(); sha2_256_compress(sp); t1 = get_cycles();   /* state = previous result */
      soc_puts("CASE backend="); soc_print_dec(bk); soc_puts(" continue_block cycles="); soc_print_dec(t1 - t0); soc_puts("\n");
      for (i = 0; i < 8; i++) sp[i] = iv_raw[i];
      sp[8] ^= 0x55; sp[23] = 1; sha2_256_compress(sp); sp[8] ^= 0x55; sp[23] = 0;                           /* a different IV compression: accelerator now holds another state */
      for (i = 0; i < 8; i++) sp[i] = mid[i];
      t0 = get_cycles(); sha2_256_compress(sp); t1 = get_cycles();   /* needs the midstate back: replay */
      soc_puts("CASE backend="); soc_print_dec(bk); soc_puts(" midstate_block cycles="); soc_print_dec(t1 - t0);
      soc_puts(" replays="); soc_print_dec(g_st_replay); soc_puts("\n");
    }
  }
  soc_puts(pass ? "SELFTEST: PASS\n" : "SELFTEST: FAIL\n");
  soc_sim_finish(pass);
  return 0;
}
