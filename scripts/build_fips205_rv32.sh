#!/usr/bin/env bash
# Build the FIPS 205 verify benchmark firmware for the PicoRV32 SoC.
#   CC=clang|riscv64-unknown-elf-gcc ...   OPT=-O2   TAG=name   EXTRA="-DSET_LIST=1 -DBACKEND_CHECK"
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CC=${CC:-clang}
OPT=${OPT:--O2}
TAG=${TAG:-clang_O2}
EXTRA=${EXTRA:-}
MAIN=${MAIN:-main.c}   # main.c = verify benchmark, selftest.c = backend self-test
case "$CC" in
  *clang*) OBJCOPY=${OBJCOPY:-llvm-objcopy} ;;
  *)       OBJCOPY=${OBJCOPY:-${CC%gcc}objcopy} ;;
esac
B="$ROOT/build/fips205_$TAG"
mkdir -p "$B"
L="$ROOT/software/fips205"

case "$CC" in
  *clang*) TARGET="--target=riscv32-unknown-elf -fuse-ld=lld" ;;
  *)       TARGET="-static -no-pie -fno-pic -fno-pie -nostartfiles -Wl,--entry=_start -Wl,--build-id=none" ;; # GCC (e.g. riscv64-linux-gnu-gcc -march=rv32i)
esac

# The vendored library is not modified: rename only the *definition* of its compression
# function in a patched copy so that every call inside the library reaches our dispatcher.
sed 's/^void sha2_256_compress(void \*v)/void slh_sw_compress256(void *v)/' "$L/sha2_256.c" > "$B/sha2_256_patched.c"
grep -q slh_sw_compress256 "$B/sha2_256_patched.c" || { echo "patch failed"; exit 1; }

# S1 baseline: the *same* compression code, with the four sigma/sum rotate-XOR groups replaced by
# the standard Zknh instructions and byte reversal by Zbb rev8 (mechanical substitution, no other change).
{
  printf '#include <stdint.h>\n#include "sha2_api.h"\n#include "plat_local.h"\n#include "zk_isa.h"\n#undef rev8_be32\n#define rev8_be32 zk_rev8\n'
  awk '/^#define STEP_SHA256_R/{on=1} on{print} on&&/^}$/{exit}' "$L/sha2_256.c" | \
  sed -e 's/^void sha2_256_compress(void \*v)/void slh_zk_compress256(void *v)/' \
      -e 's/(ror32(e, 6) ^ ror32(e, 11) ^ ror32(e, 25))/zk_sha256sum1(e)/' \
      -e 's/(ror32(a, 2) ^ ror32(a, 13) ^ ror32(a, 22))/zk_sha256sum0(a)/' \
      -e 's/(ror32(x1, 7) ^ ror32(x1, 18) ^ (x1 >> 3))/zk_sha256sig0(x1)/' \
      -e 's/(ror32(xe, 17) ^ ror32(xe, 19) ^ (xe >> 10))/zk_sha256sig1(xe)/'
} > "$B/sha2_256_zk.c"
grep -q "zk_sha256sum1(e)" "$B/sha2_256_zk.c" && grep -q "zk_sha256sig1(xe)" "$B/sha2_256_zk.c" && grep -q slh_zk_compress256 "$B/sha2_256_zk.c" || { echo "zk patch failed"; exit 1; }

# S4/S5 hooks: a patched COPY of slh_sha2.c gets four one-line hook calls (the vendored file is untouched).
# Active only when built with -DSLH_HW_ENGINE and a backend >= S4 is selected; otherwise the library code runs.
python3 - "$L/slh_sha2.c" "$B/slh_sha2_patched.c" <<'PY'
import sys
s = open(sys.argv[1]).read()
def rep(a, b):
    global s
    assert s.count(a) == 1, "hook anchor not found exactly once: " + a[:50]
    s = s.replace(a, b)
rep('#include "slh_var.h"\n', '#include "slh_var.h"\n#ifdef SLH_HW_ENGINE\nint slh_hw_f(const slh_var_t *var, uint8_t *h, const uint8_t *m1);\nint slh_hw_h(const slh_var_t *var, uint8_t *h, const uint8_t *m1, const uint8_t *m2);\nint slh_hw_chain(const slh_var_t *var, uint8_t *tmp, const uint8_t *x, uint32_t i, uint32_t s);\n#endif\n')
rep('  /* set initial address */\n  adrs_set_hash_address(var, i);\n',
    '#ifdef SLH_HW_ENGINE\n  if (slh_hw_chain(var, tmp, x, i, s)) return;\n#endif\n  /* set initial address */\n  adrs_set_hash_address(var, i);\n')
rep('  sha2_256_copy(&sha2, &var->sha2_256_pk_seed);\n  sha2_256_adrsc(&sha2, var);\n  sha2_256_update(&sha2, var->sk_seed, n);\n',
    '#ifdef SLH_HW_ENGINE\n  if (slh_hw_f(var, h, var->sk_seed)) return;\n#endif\n  sha2_256_copy(&sha2, &var->sha2_256_pk_seed);\n  sha2_256_adrsc(&sha2, var);\n  sha2_256_update(&sha2, var->sk_seed, n);\n')
rep('{\n  sha2_256_tl(var, h, m1, var->prm->n);\n}',
    '{\n#ifdef SLH_HW_ENGINE\n  if (slh_hw_f(var, h, m1)) return;\n#endif\n  sha2_256_tl(var, h, m1, var->prm->n);\n}')
rep('  sha2_256_copy(&sha2, &var->sha2_256_pk_seed);\n  sha2_256_adrsc(&sha2, var);\n  sha2_256_update(&sha2, m1, n);\n  sha2_256_update(&sha2, m2, n);\n',
    '#ifdef SLH_HW_ENGINE\n  if (slh_hw_h(var, h, m1, m2)) return;\n#endif\n  sha2_256_copy(&sha2, &var->sha2_256_pk_seed);\n  sha2_256_adrsc(&sha2, var);\n  sha2_256_update(&sha2, m1, n);\n  sha2_256_update(&sha2, m2, n);\n')
open(sys.argv[2], "w").write(s)
PY

CFLAGS="$TARGET -march=rv32i -mabi=ilp32 $OPT -ffreestanding -fno-builtin -nostdlib \
 -ffunction-sections -fdata-sections -std=gnu99 \
 -I$ROOT/software/rt/include -I$L -I$ROOT/software/sha256_rv32 -I$ROOT/software/fips205_rv32 $EXTRA"

$CC $CFLAGS -Wl,--gc-sections -Wl,-T,"$ROOT/software/sha256_rv32/linker.ld" \
  -Wl,-Map,"$B/fw.map" -o "$B/fw.elf" \
  "$ROOT/software/sha256_rv32/start.S" \
  "$ROOT/software/fips205_rv32/$MAIN" "$ROOT/software/fips205_rv32/backend.c" \
  "$ROOT/software/rt/rt.c" \
  "$B/sha2_256_patched.c" "$B/sha2_256_zk.c" "$L/sha2_512.c" "$L/sha3_api.c" "$L/sha3_f1600.c" \
  "$L/slh_dsa.c" "$L/slh_prehash.c" "$B/slh_sha2_patched.c" "$L/slh_shake.c"

$OBJCOPY -O binary "$B/fw.elf" "$B/fw.bin"
python3 - "$B/fw.bin" "$B/firmware.hex" <<'PY'
import sys
d = open(sys.argv[1], "rb").read()
d += b"\0" * ((-len(d)) % 4)
open(sys.argv[2], "w").write("".join("%08x\n" % int.from_bytes(d[i:i+4], "little") for i in range(0, len(d), 4)))
print("firmware: %d bytes (%s)" % (len(d), sys.argv[2]))
PY
