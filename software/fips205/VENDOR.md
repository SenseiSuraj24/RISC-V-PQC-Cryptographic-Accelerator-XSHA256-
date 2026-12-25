# Vendored: slhdsa-c (FIPS 205 reference implementation)

* Upstream: https://github.com/pq-code-package/slhdsa-c
* Commit: 4d41884ab277ad7511fdc54123744a565b79b9a1 (2026-12-06)
* Licence: Apache-2.0 OR ISC OR MIT (see `LICENSE`); the code derives from SLotH (M.-J. Saarinen).
* Why: portable C90, all 12 FIPS 205 parameter sets, passes the NIST ACVP vectors (verified here: 214/214 with `--coverage=quick`), and it already caches the PK.seed SHA-256 midstate, so it is a fair software baseline (S0).
* Local changes: **none** to these files. The research backends live in `software/fips205_rv32/`; the library's own compression function is renamed at build time with `-Dsha2_256_compress=slh_sw_compress256` so a dispatcher can select the backend.
