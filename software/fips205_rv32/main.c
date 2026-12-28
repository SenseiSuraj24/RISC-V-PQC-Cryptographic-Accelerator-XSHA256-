/* SLH-DSA-SHA2 verification benchmark on the PicoRV32 SoC.
 * Runs the *real* FIPS 205 library (software/fips205) on embedded known-answer data
 * (generated on the host by scripts/gen_fips205_kat.sh) once per hash backend and
 * prints machine-readable result lines.
 *
 * Signing/keygen are too long for RTL simulation; they are measured on the FPGA board.
 */
#include <stdint.h>
#include <stddef.h>
#include "soc_io.h"
#include "slh_dsa.h"
#include "backend.h"
#include "kat_data.h"

#ifndef SET_LIST
#define SET_LIST 3 /* bit0: 128s, bit1: 128f */
#endif
#ifndef NEGATIVE_TEST
#define NEGATIVE_TEST 1 /* 0: skip the tampered-signature run (halves simulation time of timing runs) */
#endif
#ifdef PROFILE_WINDOW
/* two empty out-of-line functions; the testbench (+pcwin_on/+pcwin_off) samples only between them */
__attribute__((noinline)) void prof_on(void)  { __asm__ volatile(""); }
__attribute__((noinline)) void prof_off(void) { __asm__ volatile(""); }
#define PROF_ON()  prof_on()
#define PROF_OFF() prof_off()
#else
#define PROF_ON()
#define PROF_OFF()
#endif

#ifndef BACKEND_LIST
#define BACKEND_LIST 15 /* bit0: S0 software, bit1: S2 XSHA256 v2, bit2: S1 Zbb/Zknh, bit3: S3, bit4: S4, bit5: S5 (S4/S5 need -DSLH_HW_ENGINE) */
#endif


static void put_u(uint64_t v) { soc_print_dec(v); }

#ifndef OP_LIST
#define OP_LIST 1 /* bit0: verify, bit1: sign (compared with the KAT signature), bit2: key generation (compared with the KAT key) */
#endif
static uint8_t gen_sig[17088];   /* also used as the tampered-signature buffer (saves 17 KB of the 128 KB RAM) */
#define tamper_buf gen_sig
static uint8_t gen_sk[128], gen_pk[64];

static int run_one(const char *set, const slh_param_t *prm, const uint8_t *pk, const uint8_t *sk,
                   const uint8_t *sk_seed, const uint8_t *sk_prf, const uint8_t *pk_seed,
                   const uint8_t *msg, size_t msg_sz, const uint8_t *sig, size_t sig_sz)
{
  int b, ok_all = 1;
  static const char *bname[] = {"S0_sw_midstate", "S2_xsha256_v2", "S1_zbb_zknh", "S3_xsha256_v3", "S4_slh_block", "S5_slh_chain"};
  for (b = 0; b < 6; b++)
  {
    uint64_t c0, c1, i0, i1;
    int ok, neg;
    if (!(BACKEND_LIST & (1 << b))) continue;
    g_backend = b;
    if (OP_LIST & 1)
    {
    backend_stats_reset();
    i0 = get_instructions();
    c0 = get_cycles();
    PROF_ON();
    ok = slh_verify(msg, msg_sz, sig, sig_sz, NULL, 0, pk, prm);
    PROF_OFF();
    c1 = get_cycles();
    i1 = get_instructions();

    soc_puts("RESULT,"); soc_puts(set); soc_puts(","); soc_puts(bname[b]);
    soc_puts(",verify,cycles="); put_u(c1 - c0);
    soc_puts(",insns="); put_u(i1 - i0);
    soc_puts(",compress_calls="); put_u(g_st_calls);
    soc_puts(",hw_blocks="); put_u(g_st_hw_blocks);
    soc_puts(",replays="); put_u(g_st_replay);
    soc_puts(",fallbacks="); put_u(g_st_fallback);
#ifdef PROFILE
    { extern uint64_t g_st_hash_cycles; soc_puts(",hash_cycles="); put_u(g_st_hash_cycles); }
#endif
    soc_puts(",valid="); put_u(ok == 1);
    soc_puts("\n");
    if (ok != 1 || g_st_fallback) ok_all = 0;

    }
    if (OP_LIST & 2)
    {
      size_t i, n, got, bad = 0;
      backend_stats_reset();
      i0 = get_instructions(); c0 = get_cycles();
      got = slh_sign(gen_sig, msg, msg_sz, NULL, 0, sk, pk_seed, prm);
      c1 = get_cycles(); i1 = get_instructions();
      n = sig_sz;
      if (got != sig_sz) bad = 1;
      for (i = 0; i < n && !bad; i++) if (gen_sig[i] != sig[i]) bad = 1;
      soc_puts("RESULT,"); soc_puts(set); soc_puts(","); soc_puts(bname[b]);
      soc_puts(",sign,cycles="); put_u(c1 - c0);
      soc_puts(",insns="); put_u(i1 - i0);
      soc_puts(",compress_calls="); put_u(g_st_calls);
      soc_puts(",hw_blocks="); put_u(g_st_hw_blocks);
      soc_puts(",replays="); put_u(g_st_replay);
      soc_puts(",fallbacks="); put_u(g_st_fallback);
      soc_puts(",valid="); put_u(!bad);
      soc_puts("\n");
      if (bad || g_st_fallback) ok_all = 0;
    }
    if (OP_LIST & 4)
    {
      size_t i, bad = 0, nsk = slh_sk_sz(prm), npk = slh_pk_sz(prm);
      backend_stats_reset();
      i0 = get_instructions(); c0 = get_cycles();
      slh_keygen_internal(gen_sk, gen_pk, sk_seed, sk_prf, pk_seed, prm);
      c1 = get_cycles(); i1 = get_instructions();
      for (i = 0; i < npk; i++) if (gen_pk[i] != pk[i]) bad = 1;
      for (i = 0; i < nsk; i++) if (gen_sk[i] != sk[i]) bad = 1;
      soc_puts("RESULT,"); soc_puts(set); soc_puts(","); soc_puts(bname[b]);
      soc_puts(",keygen,cycles="); put_u(c1 - c0);
      soc_puts(",insns="); put_u(i1 - i0);
      soc_puts(",compress_calls="); put_u(g_st_calls);
      soc_puts(",hw_blocks="); put_u(g_st_hw_blocks);
      soc_puts(",replays="); put_u(g_st_replay);
      soc_puts(",fallbacks="); put_u(g_st_fallback);
      soc_puts(",valid="); put_u(!bad);
      soc_puts("\n");
      if (bad || g_st_fallback) ok_all = 0;
    }

    if ((OP_LIST & 1) && NEGATIVE_TEST && (b != BK_SW || BACKEND_LIST == 1))
    {
      size_t i;
      for (i = 0; i < sig_sz; i++) tamper_buf[i] = sig[i];
      tamper_buf[0] ^= 1;
      neg = slh_verify(msg, msg_sz, tamper_buf, sig_sz, NULL, 0, pk, prm);
      soc_puts("NEGATIVE,"); soc_puts(set); soc_puts(","); soc_puts(bname[b]);
      soc_puts(",tampered_signature_accepted="); put_u(neg == 1); soc_puts("\n");
      if (neg == 1) ok_all = 0;
    }
  }
  return ok_all;
}

int main(void)
{
  int pass = 1;
  soc_puts("FIPS205 verify benchmark start\n");
  if (SET_LIST & 1)
    pass &= run_one("SLH-DSA-SHA2-128s", &slh_dsa_sha2_128s, kat_pk_128s, kat_sk_128s, kat_skseed_128s,
                    kat_skprf_128s, kat_pkseed_128s, kat_msg_128s,
                    sizeof kat_msg_128s, kat_sig_128s, sizeof kat_sig_128s);
  if (SET_LIST & 2)
    pass &= run_one("SLH-DSA-SHA2-128f", &slh_dsa_sha2_128f, kat_pk_128f, kat_sk_128f, kat_skseed_128f,
                    kat_skprf_128f, kat_pkseed_128f, kat_msg_128f,
                    sizeof kat_msg_128f, kat_sig_128f, sizeof kat_sig_128f);
  soc_puts(pass ? "FIPS205 STATUS: ALL PASS\n" : "FIPS205 STATUS: FAIL\n");
  soc_sim_finish(pass);
  return 0;
}
