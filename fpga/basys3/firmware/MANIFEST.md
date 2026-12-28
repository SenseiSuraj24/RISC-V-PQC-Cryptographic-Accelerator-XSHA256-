# Prebuilt firmware images for the Basys 3 flow (Clang 18 -O2, rv32i, no M/C).
# Rebuild: CC=clang TAG=<t> MAIN=<main> EXTRA='-DSET_LIST=.. -DBACKEND_LIST=.. -DOP_LIST=.. -DNEGATIVE_TEST=..' scripts/build_fips205_rv32.sh
#
| image | sha256 of .mem | bytes | what it does |
|---|---|---|---|
| `selftest.mem` | `2c3347d65ad35228…` | 19992 | Digest self-test S0/S2/S3 + per-case cycle costs (about 1.5M cycles, under 1 s) |
| `verify_128s.mem` | `61d215ba402085fb…` | 47988 | SLH-DSA-SHA2-128s verify on S0,S1,S2,S3 + tampered-signature rejection (about 70M cycles) |
| `verify_128f.mem` | `1552277b58e8f710…` | 57228 | SLH-DSA-SHA2-128f verify on S0,S1,S2,S3 + tamper rejection (about 190M cycles) |
| `full_128f_s3.mem` | `e722450bab719f7f…` | 64796 | 128f verify + SIGN + KEYGEN on S3, checked against the KAT (about 0.4G cycles) |
| `full_128f_all.mem` | `c4a8bee0d39b8a43…` | 64756 | 128f verify + sign + keygen on S0,S1,S2,S3 (about 6G cycles, 1-2 min) |
| `full_128s_s3.mem` | `1247f370bc437977…` | 55556 | 128s verify + SIGN + KEYGEN on S3 (about 8G cycles, 2-3 min) |
| `full_128s_all.mem` | `aca77f66918ad3a7…` | 55500 | 128s verify + sign + keygen on S0,S1,S2,S3 (about 80G cycles, roughly 20 min) |
| `p3_verify_128s.mem` | `56561ab1888adf90…` | 50796 | 128s verify on S3, S4, S5 + all other levels excluded (about 10M cycles) (needs the S4/S5 bitstream) |
| `p3_verify_128f.mem` | `db6a2c79f9f16d30…` | 60028 | 128f verify on S3, S4, S5 (needs the S4/S5 bitstream) |
| `p3_full_128f.mem` | `5501ef3317ad122d…` | 68076 | 128f verify + sign + keygen on S4 and S5, checked against the KAT (about 0.2G cycles) (needs the S4/S5 bitstream) |
| `p3_full_128s.mem` | `eae6ea081c760085…` | 58796 | 128s verify + sign + keygen on S5, checked against the KAT (about 0.8G cycles, 10 s at 83 MHz) (needs the S4/S5 bitstream) |
| `p3_full_128s_s4.mem` | `f4c7b366805f1949…` | 58796 | 128s verify + sign + keygen on S4 only, checked against the KAT (about 1G cycles, about 12 s at 90 MHz; fills the S4 cells of the results table) (needs the S4/S5 bitstream) |
