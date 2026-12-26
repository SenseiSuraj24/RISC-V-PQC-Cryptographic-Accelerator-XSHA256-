#include <stdint.h>
#include "backend.h"
#include "xsha256_isa.h"
#ifdef PROFILE
#include "soc_io.h"
uint64_t g_st_hash_cycles; /* cycles spent inside the compression dispatcher (PROFILE builds) */
#endif

volatile int g_backend = BK_SW;
uint32_t g_st_calls, g_st_hw_blocks, g_st_replay, g_st_fallback;

void backend_stats_reset(void)
{
  g_st_calls = g_st_hw_blocks = g_st_replay = g_st_fallback = 0;
#ifdef PROFILE
  g_st_hash_cycles = 0;
#endif
}

static inline uint32_t bswap32(uint32_t x)
{
  return ((x & 0xFF000000u) >> 24) | ((x & 0x00FF0000u) >> 8) |
         ((x & 0x0000FF00u) << 8) | ((x & 0x000000FFu) << 24);
}

/* FIPS 180-4 IV, numeric, and in the library's "raw" (byte-swapped) state layout */
static const uint32_t IV_NUM[8] = {0x6a09e667u, 0xbb67ae85u, 0x3c6ef372u, 0xa54ff53au,
                                   0x510e527fu, 0x9b05688cu, 0x1f83d9abu, 0x5be0cd19u};
#define IV_RAW0 0x67e6096au /* bswap32(IV_NUM[0]) */

/* state currently held in the accelerator (raw layout); [0] always valid once acc_valid */
static uint32_t acc_raw[8];
static int acc_valid;

/* cache of compressions that started from the IV: (block numeric, result raw).
 * The PK.seed block is one of them; it is what a replay needs. */
#define IVC_N 8
/* entry padded to 128 bytes so that indexing is a shift: RV32I has no multiply instruction and
 * a 96-byte stride made the compiler call a software multiply (pure emulation bookkeeping cost). */
static struct { uint32_t blk[16]; uint32_t res[8]; uint32_t pad[8]; } ivc[IVC_N];
static int ivc_n, ivc_next;

#ifdef BACKEND_CHECK
static int eq8(const uint32_t *a, const uint32_t *b)
{
  int i;
  for (i = 0; i < 8; i++) if (a[i] != b[i]) return 0;
  return 1;
}
static int is_iv(const uint32_t *s)
{
  int i;
  for (i = 0; i < 8; i++) if (s[i] != bswap32(IV_NUM[i])) return 0;
  return 1;
}
#endif

/* Instruction sequences are written out explicitly (no loops) so that the measured cost of
 * the S2 backend does not depend on the compiler's unrolling heuristics: GCC -O2 leaves these
 * loops rolled and Clang -O2 unrolls them, which changed the old C4 result by 1.6x. */
static inline void hw_load_raw_block(const uint32_t *mp)
{
  xsha256_load(bswap32(mp[0]));
  xsha256_load(bswap32(mp[1]));
  xsha256_load(bswap32(mp[2]));
  xsha256_load(bswap32(mp[3]));
  xsha256_load(bswap32(mp[4]));
  xsha256_load(bswap32(mp[5]));
  xsha256_load(bswap32(mp[6]));
  xsha256_load(bswap32(mp[7]));
  xsha256_load(bswap32(mp[8]));
  xsha256_load(bswap32(mp[9]));
  xsha256_load(bswap32(mp[10]));
  xsha256_load(bswap32(mp[11]));
  xsha256_load(bswap32(mp[12]));
  xsha256_load(bswap32(mp[13]));
  xsha256_load(bswap32(mp[14]));
  xsha256_load(bswap32(mp[15]));
}

static inline void hw_load_num_block(const uint32_t *w)
{
  xsha256_load(w[0]);
  xsha256_load(w[1]);
  xsha256_load(w[2]);
  xsha256_load(w[3]);
  xsha256_load(w[4]);
  xsha256_load(w[5]);
  xsha256_load(w[6]);
  xsha256_load(w[7]);
  xsha256_load(w[8]);
  xsha256_load(w[9]);
  xsha256_load(w[10]);
  xsha256_load(w[11]);
  xsha256_load(w[12]);
  xsha256_load(w[13]);
  xsha256_load(w[14]);
  xsha256_load(w[15]);
}

static inline void hw_read_state(uint32_t *sp)
{
  sp[0] = bswap32(xsha256_getstate(0u));
  sp[1] = bswap32(xsha256_getstate(1u));
  sp[2] = bswap32(xsha256_getstate(2u));
  sp[3] = bswap32(xsha256_getstate(3u));
  sp[4] = bswap32(xsha256_getstate(4u));
  sp[5] = bswap32(xsha256_getstate(5u));
  sp[6] = bswap32(xsha256_getstate(6u));
  sp[7] = bswap32(xsha256_getstate(7u));
}

static void xsha_v2_compress(uint32_t *sp)
{
  const uint32_t *mp = sp + 8;
  int k;

  /* --- classify the call. Release builds compare the first state word only (a real
   *     firmware would know statically which case applies, so we avoid charging it
   *     an 8-word compare); BACKEND_CHECK builds compare all eight words and the
   *     signature verification then proves no mis-classification happened. --- */
#ifdef BACKEND_CHECK
  int c_cont = acc_valid && eq8(sp, acc_raw);
  int c_iv = !c_cont && is_iv(sp);
  #define CASE_CONT c_cont
  #define CASE_IV c_iv
  #define IVC_MATCH(k) eq8(sp, ivc[k].res)
#else
  #define CASE_CONT (acc_valid && sp[0] == acc_raw[0])
  #define CASE_IV (sp[0] == IV_RAW0)
  #define IVC_MATCH(k) (sp[0] == ivc[k].res[0])
#endif

  if (CASE_CONT)
  {
    /* accelerator already holds exactly this chaining state: just feed the next block */
    hw_load_raw_block(mp);
    xsha256_compress();
    g_st_hw_blocks++;
  }
  else if (CASE_IV)
  {
    uint32_t blk[16];
    int i;
    xsha256_init();
    for (i = 0; i < 16; i++) { blk[i] = bswap32(mp[i]); xsha256_load(blk[i]); }
    xsha256_compress();
    g_st_hw_blocks++;
    hw_read_state(sp);
    /* remember (block, result) so later calls from this midstate can be replayed */
    for (i = 0; i < 16; i++) ivc[ivc_next].blk[i] = blk[i];
    for (i = 0; i < 8; i++) ivc[ivc_next].res[i] = sp[i];
    ivc_next = (ivc_next + 1) % IVC_N;
    if (ivc_n < IVC_N) ivc_n++;
    for (i = 0; i < 8; i++) acc_raw[i] = sp[i];
    acc_valid = 1;
    g_st_calls++;
    return;
  }
  else
  {
    for (k = 0; k < ivc_n; k++)
      if (IVC_MATCH(k)) break;
    if (k == ivc_n)
    {
      g_st_fallback++;
      slh_sw_compress256(sp);
      acc_valid = 0;
      g_st_calls++;
      return;
    }
    /* no way to restore the midstate: replay the cached IV block in hardware, then continue */
    xsha256_init();
    hw_load_num_block(ivc[k].blk);
    xsha256_compress();
    hw_load_raw_block(mp);
    xsha256_compress();
    g_st_hw_blocks += 2;
    g_st_replay++;
  }

  hw_read_state(sp);
  acc_raw[0] = sp[0];
#ifdef BACKEND_CHECK
  { int i; for (i = 1; i < 8; i++) acc_raw[i] = sp[i]; }
#endif
  acc_valid = 1;
  g_st_calls++;
}

/* ======================= S3: midstate register, load2, byte-swap flag ======================= */
/* Software policy (hardware has one MID register): an IV-start compression whose block looks like
 * PK.seed || zero padding (words 8..15 zero) is the SLH-DSA seed block; its result is saved with
 * sha256.savemid. Later calls that start from that chaining value use sha256.loadmid instead of
 * replaying the seed block. The policy only affects speed: classification is by state equality. */
static uint32_t mid_raw[8];
static int mid_valid;      /* mid_raw is the value held in the hardware MID register */

static void xsha_v3_compress(uint32_t *sp)
{
  const uint32_t *mp = sp + 8;
  int k;
#ifdef BACKEND_CHECK
  int c_mid = mid_valid && eq8(sp, mid_raw);
  int c_cont = !c_mid && acc_valid && eq8(sp, acc_raw);
  int c_iv = !c_mid && !c_cont && is_iv(sp);
  #define V3_MID c_mid
  #define V3_CONT c_cont
  #define V3_IV c_iv
  #define V3_IVC_MATCH(k) eq8(sp, ivc[k].res)
#else
  #define V3_MID (mid_valid && sp[0] == mid_raw[0])
  #define V3_CONT (acc_valid && sp[0] == acc_raw[0])
  #define V3_IV (sp[0] == IV_RAW0)
  #define V3_IVC_MATCH(k) (sp[0] == ivc[k].res[0])
#endif

  if (V3_MID)
  {
    xsha256_loadmid();
    xsha256_load2_bs(mp[0], mp[1]);   xsha256_load2_bs(mp[2], mp[3]);
    xsha256_load2_bs(mp[4], mp[5]);   xsha256_load2_bs(mp[6], mp[7]);
    xsha256_load2_bs(mp[8], mp[9]);   xsha256_load2_bs(mp[10], mp[11]);
    xsha256_load2_bs(mp[12], mp[13]); xsha256_load2_bs(mp[14], mp[15]);
    xsha256_compress();
    g_st_hw_blocks++;
  }
  else if (V3_CONT)
  {
    xsha256_load2_bs(mp[0], mp[1]);   xsha256_load2_bs(mp[2], mp[3]);
    xsha256_load2_bs(mp[4], mp[5]);   xsha256_load2_bs(mp[6], mp[7]);
    xsha256_load2_bs(mp[8], mp[9]);   xsha256_load2_bs(mp[10], mp[11]);
    xsha256_load2_bs(mp[12], mp[13]); xsha256_load2_bs(mp[14], mp[15]);
    xsha256_compress();
    g_st_hw_blocks++;
  }
  else if (V3_IV)
  {
    int i;
    int seed = ((mp[8] | mp[9] | mp[10] | mp[11] | mp[12] | mp[13] | mp[14] | mp[15]) == 0);
    xsha256_init();
    xsha256_load2_bs(mp[0], mp[1]);   xsha256_load2_bs(mp[2], mp[3]);
    xsha256_load2_bs(mp[4], mp[5]);   xsha256_load2_bs(mp[6], mp[7]);
    xsha256_load2_bs(mp[8], mp[9]);   xsha256_load2_bs(mp[10], mp[11]);
    xsha256_load2_bs(mp[12], mp[13]); xsha256_load2_bs(mp[14], mp[15]);
    xsha256_compress();
    g_st_hw_blocks++;
    if (seed) xsha256_savemid();
    sp[0] = xsha256_getstate_bs(0u); sp[1] = xsha256_getstate_bs(1u);
    sp[2] = xsha256_getstate_bs(2u); sp[3] = xsha256_getstate_bs(3u);
    sp[4] = xsha256_getstate_bs(4u); sp[5] = xsha256_getstate_bs(5u);
    sp[6] = xsha256_getstate_bs(6u); sp[7] = xsha256_getstate_bs(7u);
    /* numeric copy of the block for a later replay (only needed if MID gets lost) */
    for (i = 0; i < 16; i++) ivc[ivc_next].blk[i] = bswap32(mp[i]);
    for (i = 0; i < 8; i++) ivc[ivc_next].res[i] = sp[i];
    ivc_next = (ivc_next + 1) % IVC_N;
    if (ivc_n < IVC_N) ivc_n++;
    if (seed) { for (i = 0; i < 8; i++) mid_raw[i] = sp[i]; mid_valid = 1; }
    for (i = 0; i < 8; i++) acc_raw[i] = sp[i];
    acc_valid = 1;
    g_st_calls++;
    return;
  }
  else
  {
    /* chaining value not in MID or the accelerator: replay a cached IV block, and this time
     * save the result in MID so the replay happens at most once */
    for (k = 0; k < ivc_n; k++)
      if (V3_IVC_MATCH(k)) break;
    if (k == ivc_n)
    {
      g_st_fallback++;
      slh_sw_compress256(sp);
      acc_valid = 0;
      g_st_calls++;
      return;
    }
    xsha256_init();
    hw_load_num_block(ivc[k].blk);
    xsha256_compress();
    xsha256_savemid();
    { int i; for (i = 0; i < 8; i++) mid_raw[i] = ivc[k].res[i]; mid_valid = 1; }
    xsha256_load2_bs(mp[0], mp[1]);   xsha256_load2_bs(mp[2], mp[3]);
    xsha256_load2_bs(mp[4], mp[5]);   xsha256_load2_bs(mp[6], mp[7]);
    xsha256_load2_bs(mp[8], mp[9]);   xsha256_load2_bs(mp[10], mp[11]);
    xsha256_load2_bs(mp[12], mp[13]); xsha256_load2_bs(mp[14], mp[15]);
    xsha256_compress();
    g_st_hw_blocks += 2;
    g_st_replay++;
  }

  sp[0] = xsha256_getstate_bs(0u); sp[1] = xsha256_getstate_bs(1u);
  sp[2] = xsha256_getstate_bs(2u); sp[3] = xsha256_getstate_bs(3u);
  sp[4] = xsha256_getstate_bs(4u); sp[5] = xsha256_getstate_bs(5u);
  sp[6] = xsha256_getstate_bs(6u); sp[7] = xsha256_getstate_bs(7u);
  acc_raw[0] = sp[0];
#ifdef BACKEND_CHECK
  { int i; for (i = 1; i < 8; i++) acc_raw[i] = sp[i]; }
#endif
  acc_valid = 1;
  g_st_calls++;
}

static void sha2_256_compress_inner(void *v);
void sha2_256_compress(void *v)
{
#ifdef PROFILE
  uint64_t t0 = get_cycles();
  sha2_256_compress_inner(v);
  g_st_hash_cycles += get_cycles() - t0;
#else
  sha2_256_compress_inner(v);
#endif
}

static void sha2_256_compress_inner(void *v)
{
  if (g_backend == BK_XSHA_V3)
  {
    xsha_v3_compress((uint32_t *)v);
    return;
  }
  if (g_backend == BK_XSHA_V2)
  {
    xsha_v2_compress((uint32_t *)v);
    return;
  }
  g_st_calls++;
  if (g_backend == BK_ZK) { slh_zk_compress256(v); return; }
  slh_sw_compress256(v);
}
