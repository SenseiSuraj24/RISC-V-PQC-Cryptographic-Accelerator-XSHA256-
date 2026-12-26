#!/usr/bin/env bash
# Full SLH-DSA verify matrix on the RTL simulator: {128s,128f} x {Clang,GCC} x {S0,S1,S2,S3}.
# Each cell is its own firmware + simulator process (timing runs skip the tamper test; correctness of
# the tamper test is covered by BACKEND_CHECK builds, see docs/). Long: S0/S1 128f take about an hour.
#   JOBS=4 scripts/run_verify_matrix.sh      -> experiments/fips205/verify_cycles.csv
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
JOBS=${JOBS:-4}
LOG="$ROOT/build/verify_logs"; mkdir -p "$LOG"
OUT="$ROOT/experiments/fips205/verify_cycles.csv"
SETS=("128s:1" "128f:2")
CCS=("clang:clang" "gcc:riscv64-linux-gnu-gcc")
BKS=("S0:1" "S1:4" "S2:2" "S3:8")
cells=()
for s in "${SETS[@]}"; do for c in "${CCS[@]}"; do for b in "${BKS[@]}"; do
  cells+=("${s%%:*}|${s##*:}|${c%%:*}|${c##*:}|${b%%:*}|${b##*:}")
done; done; done
# build everything first (fast), then run the simulations in parallel; longest first
for cell in "${cells[@]}"; do
  IFS='|' read -r sn sm cn cc bn bm <<<"$cell"
  tag="m_${sn}_${cn}_${bn}"
  CC=$cc TAG=$tag EXTRA="-DSET_LIST=$sm -DBACKEND_LIST=$bm -DNEGATIVE_TEST=0" bash "$ROOT/scripts/build_fips205_rv32.sh" >"$LOG/$tag.build" 2>&1 || echo "BUILD FAILED $tag"
done
bash "$ROOT/scripts/run_fw_sim.sh" "$ROOT/build/fips205_m_128s_clang_S3/firmware.hex" 100000 >/dev/null 2>&1 || true  # compile simulator once
run() { tag=$1; bash "$ROOT/scripts/run_fw_sim.sh" "$ROOT/build/fips205_$tag/firmware.hex" 4000000000 > "$ROOT/build/verify_logs/$tag.sim" 2>&1; }
export -f run; export ROOT
order=()
for sn in 128f 128s; do for bn in S0 S1 S2 S3; do for cn in clang gcc; do order+=("m_${sn}_${cn}_${bn}"); done; done; done
printf '%s\n' "${order[@]}" | xargs -P "$JOBS" -I{} bash -c 'run {}'
python3 - "$LOG" "$OUT" <<'PY'
import sys,glob,os,csv
log,out=sys.argv[1:3]
rows=[]
for f in sorted(glob.glob(log+"/m_*.sim")):
    _,sn,cn,bn=os.path.basename(f)[:-4].split("_")
    for l in open(f):
        if l.startswith("RESULT"):
            d=dict(x.split("=") for x in l.strip().split(",")[4:])
            rows.append([f"SLH-DSA-SHA2-{sn}",cn,bn,d["cycles"],d["insns"],d["compress_calls"],d["hw_blocks"],d["replays"],d["fallbacks"],d["valid"]])
with open(out,"w") as o:
    w=csv.writer(o); w.writerow("param_set,compiler,backend,cycles,instructions,compress_calls,hw_blocks,seed_replays,sw_fallbacks,valid".split(",")); w.writerows(rows)
print(open(out).read())
PY
