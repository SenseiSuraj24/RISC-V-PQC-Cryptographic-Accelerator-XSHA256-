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

CFLAGS="$TARGET -march=rv32i -mabi=ilp32 $OPT -ffreestanding -fno-builtin -nostdlib \
 -ffunction-sections -fdata-sections -std=gnu99 \
 -I$ROOT/software/rt/include -I$L -I$ROOT/software/sha256_rv32 -I$ROOT/software/fips205_rv32 $EXTRA"

$CC $CFLAGS -Wl,--gc-sections -Wl,-T,"$ROOT/software/sha256_rv32/linker.ld" \
  -Wl,-Map,"$B/fw.map" -o "$B/fw.elf" \
  "$ROOT/software/sha256_rv32/start.S" \
  "$ROOT/software/fips205_rv32/$MAIN" "$ROOT/software/fips205_rv32/backend.c" \
  "$ROOT/software/rt/rt.c" \
  "$B/sha2_256_patched.c" "$L/sha2_512.c" "$L/sha3_api.c" "$L/sha3_f1600.c" \
  "$L/slh_dsa.c" "$L/slh_prehash.c" "$L/slh_sha2.c" "$L/slh_shake.c"

$OBJCOPY -O binary "$B/fw.elf" "$B/fw.bin"
python3 - "$B/fw.bin" "$B/firmware.hex" <<'PY'
import sys
d = open(sys.argv[1], "rb").read()
d += b"\0" * ((-len(d)) % 4)
open(sys.argv[2], "w").write("".join("%08x\n" % int.from_bytes(d[i:i+4], "little") for i in range(0, len(d), 4)))
print("firmware: %d bytes (%s)" % (len(d), sys.argv[2]))
PY
