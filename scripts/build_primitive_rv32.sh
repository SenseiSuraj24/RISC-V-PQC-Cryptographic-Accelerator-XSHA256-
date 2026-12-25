#!/usr/bin/env bash
# Build the primitive/toy-WOTS+ benchmark firmware (configs C1..C4) with a chosen compiler.
#   CC=clang|riscv64-linux-gnu-gcc  OPT=-O2  TAG=clang_O2  scripts/build_primitive_rv32.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CC=${CC:-clang}; OPT=${OPT:--O2}; TAG=${TAG:-clang_O2}
case "$CC" in
  *clang*) TARGET="--target=riscv32-unknown-elf -fuse-ld=lld"; OBJCOPY=${OBJCOPY:-llvm-objcopy} ;;
  *)       TARGET="-static -no-pie -fno-pic -fno-pie -nostartfiles -Wl,--entry=_start -Wl,--build-id=none"; OBJCOPY=${OBJCOPY:-${CC%gcc}objcopy} ;;
esac
B="$ROOT/build/primitive_$TAG"; mkdir -p "$B"
S="$ROOT/software"
$CC $TARGET -march=rv32i -mabi=ilp32 $OPT -ffreestanding -fno-builtin -nostdlib \
  -ffunction-sections -fdata-sections -std=gnu99 \
  -I"$S/rt/include" -I"$S/sha256_rv32" -I"$S/zknh" -I"$S/slh_dsa" \
  -Wl,--gc-sections -Wl,-T,"$S/sha256_rv32/linker.ld" -o "$B/fw.elf" \
  "$S/sha256_rv32/start.S" "$S/sha256_rv32/main.c" "$S/zknh/benchmark.c" \
  "$S/slh_dsa/benchmark.c" "$S/rt/rt.c"
$OBJCOPY -O binary "$B/fw.elf" "$B/fw.bin"
python3 - "$B/fw.bin" "$B/firmware.hex" <<'PY'
import sys
d=open(sys.argv[1],"rb").read(); d+=b"\0"*((-len(d))%4)
open(sys.argv[2],"w").write("".join("%08x\n"%int.from_bytes(d[i:i+4],"little") for i in range(0,len(d),4)))
PY
echo "$B/firmware.hex"
