#!/usr/bin/env bash
# Mutation test of proof 7 (tb_proof_slh): plant known bugs in a COPY of slh_engine.sv and check that the
# proof fails for every real bug. A proof that cannot fail proves nothing.
#   scripts/mutation_test_slh.sh        (needs Icarus Verilog >= 14, about 5 minutes, 6 parallel simulations)
# The last mutant changes only a comment (equivalent mutant): it must PASS, showing that the proof does not
# simply fail on any change.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IVERILOG="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
ENG="$ROOT/rtl/pcpi/slh_engine.sv"
mut() {  # name, old text, new text
  local n="$1" a="$2" b="$3"
  python3 - "$ENG" "$W/$n.sv" "$a" "$b" <<'PY'
import sys
s = open(sys.argv[1]).read()
assert sys.argv[3] in s, "mutation anchor not found: " + sys.argv[3]
open(sys.argv[2], "w").write(s.replace(sys.argv[3], sys.argv[4], 1))
PY
  $IVERILOG -g2012 -I"$ROOT/rtl/sha256" -I"$ROOT/testbench/proof" -o "$W/$n.vvp" \
    "$ROOT"/rtl/sha256/sha256_{constants,round,schedule,core}.sv "$W/$n.sv" "$ROOT/rtl/pcpi/xsha256_pcpi.sv" \
    "$ROOT/testbench/proof/tb_proof_slh.sv" 2>/dev/null
  ( $VVP "$W/$n.vvp" | grep "PROOF RESULT" > "$W/$n.res" ) &
}
mut wrong_length_field   "32'h0000_0330" "32'h0000_0320"
mut hash_addr_not_incr   "wire [31:0] haddr = h0r + j;" "wire [31:0] haddr = h0r;"
mut pad_byte_swapped     "{M[7][15:0], 8'h80, 8'h00}" "{M[7][15:0], 8'h00, 8'h80}"
mut wrong_addr_half      "5'd4: bw = {A[4][31:16], haddr[31:16]};" "5'd4: bw = {A[4][31:16], haddr[15:0]};"
mut no_loadmid_between   "st <= S_LM; end" "st <= S_LD; ldk <= 5'd0; end"
mut equivalent_comment   "S_CMP: st <= S_WT;" "S_CMP: st <= S_WT; // harmless"
wait
bad=0
for n in wrong_length_field hash_addr_not_incr pad_byte_swapped wrong_addr_half no_loadmid_between; do
  if grep -q FAILED "$W/$n.res"; then echo "caught   : $n"; else echo "MISSED   : $n"; bad=1; fi
done
if grep -q PASSED "$W/equivalent_comment.res"; then echo "control  : equivalent_comment passes (expected)"; else echo "CONTROL FAILED"; bad=1; fi
exit $bad
