| bucket | S0 cycles | S0 % | S3 cycles | S3 % | S5 cycles | S5 % |
|---|---|---|---|---|---|---|
| hash | 35,996,121 | 87.0 | 1,424,902 | 20.9 | 55,471 | 4.6 |
| engine | 0 | 0.0 | 0 | 0.0 | 494,114 | 41.2 |
| copy | 4,150,266 | 10.0 | 4,150,266 | 61.0 | 253,368 | 21.1 |
| arith | 234,525 | 0.6 | 234,525 | 3.4 | 189,053 | 15.7 |
| sha2glue | 890,990 | 2.2 | 890,990 | 13.1 | 100,624 | 8.4 |
| slhdsa | 108,037 | 0.3 | 108,037 | 1.6 | 108,037 | 9.0 |
| total | 41,379,939 | 100 | 6,808,720 | 100 | 1,200,667 | 100 |

SLH-DSA-SHA2-128s verification, one run per level, clang build, PicoRV32 RTL simulation. Only the timed
`slh_verify` call is sampled (`-DPROFILE_WINDOW`, `+pcwin_on/+pcwin_off`); the sampled totals equal the
firmware's own cycle counter within 40 cycles (S0 41,379,939 vs 41,379,979; S3 6,808,720 vs 6,808,756;
S5 1,200,667 vs 1,200,703). Buckets are made by `scripts/profile_buckets.py` from function names:
`hash` = the SHA-256 compression call (software rounds in S0; the dispatcher and the instruction wait in S3);
`engine` = the S4/S5 hook functions, i.e. CPU work inside the hooks plus the time spent waiting for the engine
(the waiting alone is roughly 25% of an S5 128f signing run, see `profile_s5_128f_sign_clang.txt`);
`copy` = memcpy/memset/memmove; `arith` = division and multiplication helpers (the core has no M extension);
`sha2glue` = the library's SHA-2 wrapper code; `slhdsa` = the rest of the algorithm. Raw samples:
`pcprof_128s_verify_{s0v,s3v,s5v}.txt`.
Reading: S0 is 87% hashing; S3 removes it and exposes copying (61%); S5 removes most copying and leaves
engine/hook time, division and glue code roughly equal, with no single dominant cost left.
