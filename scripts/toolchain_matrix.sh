#!/usr/bin/env bash
# Reproducibility check: run the C1..C4 primitive benchmark and the toy WOTS+ benchmark with
# several compilers / optimisation levels and tabulate the results.
#   scripts/toolchain_matrix.sh   ->  experiments/cycle_counts/toolchain_matrix.csv
# FILTER=gcc re-runs only matching configs (other stored results are kept).
# Needs: clang+lld+llvm-objcopy and/or riscv64-linux-gnu-gcc; Icarus Verilog >= 14.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/experiments/cycle_counts/toolchain_matrix.csv"
LOGDIR="$ROOT/build/matrix_logs"; mkdir -p "$LOGDIR"
CONFIGS=(
  "clang|clang|-O1|clang_O1"  "clang|clang|-O2|clang_O2"  "clang|clang|-O3|clang_O3"  "clang|clang|-Os|clang_Os"
  "gcc|riscv64-linux-gnu-gcc|-O1|gcc_O1" "gcc|riscv64-linux-gnu-gcc|-O2|gcc_O2" "gcc|riscv64-linux-gnu-gcc|-O3|gcc_O3" "gcc|riscv64-linux-gnu-gcc|-Os|gcc_Os"
)
# make sure the simulator is built once, before parallel runs
CC=clang OPT=-O2 TAG=clang_O2 "$ROOT/scripts/build_primitive_rv32.sh" >/dev/null
bash "$ROOT/scripts/run_fw_sim.sh" "$ROOT/build/primitive_clang_O2/firmware.hex" 20000000 >/dev/null 2>&1 || true
run_one() {
  IFS='|' read -r fam cc opt tag <<<"$1"
  hex=$(CC=$cc OPT=$opt TAG=$tag "$ROOT/scripts/build_primitive_rv32.sh" 2>"$LOGDIR/$tag.build.log") || { echo "$tag BUILD-FAILED" > "$LOGDIR/$tag.result"; return; }
  bash "$ROOT/scripts/run_fw_sim.sh" "$hex" 40000000 > "$LOGDIR/$tag.sim.log" 2>&1
  sz=$(stat -c %s "$(dirname "$hex")/fw.bin")
  python3 - "$tag" "$sz" "$LOGDIR/$tag.sim.log" > "$LOGDIR/$tag.result" <<'PY'
import re,sys
tag,sz,log=sys.argv[1],sys.argv[2],open(sys.argv[3]).read()
def row(name):
    m=re.search(r"^%s[^|]*\|\s*(\d+)\s*\|\s*(\d+)"%re.escape(name),log,re.M); return (m.group(1),m.group(2)) if m else ("","")
c1,c2,c3,c4=row("C1"),row("C2"),row("C3"),row("C4")
def sl(n):
    m=re.search(r"^%s\s*\|\s*(\d+)\s*\|\s*(\d+)"%n,log,re.M); return (m.group(1),m.group(2)) if m else ("","")
kg,sg,vf=sl("KeyGen"),sl("Sign"),sl("Verify")
ok="PASS" if "ALL CONFIGURATIONS VERIFIED CORRECT" in log and "Firmware completed successfully" in log else "FAIL"
print(",".join([tag,sz,ok,c1[0],c1[1],c3[0],c3[1],c4[0],c4[1],kg[0],kg[1],sg[0],sg[1],vf[0],vf[1]]))
PY
}
export -f run_one; export ROOT LOGDIR
printf '%s\n' "${CONFIGS[@]}" | { [ -n "${FILTER:-}" ] && grep -E "$FILTER" || cat; } | xargs -P 3 -I{} bash -c 'run_one "{}"'
echo "config,fw_bytes,status,C1_cycles,C1_insns,C3_cycles,C3_insns,C4_cycles,C4_insns,toy_keygen_sw,toy_keygen_hw,toy_sign_sw,toy_sign_hw,toy_verify_sw,toy_verify_hw" > "$OUT"
cat "$LOGDIR"/*.result >> "$OUT"
cat "$OUT"
