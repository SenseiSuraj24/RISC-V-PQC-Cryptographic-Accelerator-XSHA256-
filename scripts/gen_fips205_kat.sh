#!/usr/bin/env bash
# Regenerate software/fips205_rv32/kat_data.h with the host (x86) build of the vendored library.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
L="$ROOT/software/fips205"
OUT="$ROOT/software/fips205_rv32/kat_data.h"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
${HOSTCC:-gcc} -O2 -I"$L" -o "$TMP/gen_kat" \
  "$L"/sha2_256.c "$L"/sha2_512.c "$L"/sha3_api.c "$L"/sha3_f1600.c \
  "$L"/slh_dsa.c "$L"/slh_prehash.c "$L"/slh_sha2.c "$L"/slh_shake.c \
  "$ROOT/software/fips205_rv32/katgen/gen_kat.c"
"$TMP/gen_kat" "$OUT"
echo "wrote $OUT ($(wc -c < "$OUT") bytes)"
