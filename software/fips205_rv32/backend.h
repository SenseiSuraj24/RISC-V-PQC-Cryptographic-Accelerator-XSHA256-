#ifndef FIPS205_BACKEND_H
#define FIPS205_BACKEND_H
#include <stdint.h>

/* Hash backends for the SHA-256 compression function used by SLH-DSA-SHA2.
 *   BK_SW      S0: the library's own portable C compression (midstate cached by the library)
 *   BK_XSHA_V2 S2: existing XSHA256 ISA (init/load/compress/getstate). It has NO instruction to
 *              restore an arbitrary chaining state, so a call that starts from the cached PK.seed
 *              midstate must first replay the seed block from the IV inside the accelerator.
 *   BK_ZK      S1: same C code with real Zbb rev8 + Zknh sha256sig0/1,sum0/1 instructions
 *              (the fair 'standard scalar crypto' baseline; implemented by zbb_zknh_pcpi).
 *   BK_XSHA_V3 S3: S2 + savemid/loadmid (no seed-block replay), load2 and the byte-swap flag
 *              (no software byte swaps, half as many load instructions).
 * Later ladder levels (S3..S5) plug in here as further backends. */
enum { BK_SW = 0, BK_XSHA_V2 = 1, BK_ZK = 2, BK_XSHA_V3 = 3, BK_XSHA_V4 = 4, BK_XSHA_V5 = 5 };
/* S4: S3 + hardware block assembler for F/PRF/H (one slh.go per hash; no byte copies, no padding code)
 * S5: S4 + hardware WOTS+ chain (one slh.go per whole chain). Both need SLH_HW_ENGINE (library hooks). */

extern volatile int g_backend;

/* statistics (reset with backend_stats_reset) */
extern uint32_t g_st_calls;      /* compressions requested by the library            */
extern uint32_t g_st_hw_blocks;  /* 64-round hardware compressions actually executed  */
extern uint32_t g_st_replay;     /* calls that needed a seed-block replay (no setstate) */
extern uint32_t g_st_engine;     /* engine invocations (S4/S5) */
extern uint32_t g_st_fallback;   /* calls the hardware path could not handle (must be 0) */
void backend_stats_reset(void);

/* library's original compression, renamed at build time */
void slh_sw_compress256(void *v);
void slh_zk_compress256(void *v);
/* dispatcher called by the library */
void sha2_256_compress(void *v);

#endif
