#!/usr/bin/env bash
# Run a firmware image on the PicoRV32 + XSHA256 SoC in Icarus Verilog.
#   scripts/run_fw_sim.sh <firmware.hex> [max_cycles]
# Needs Icarus Verilog >= 14 (the testbenches use SystemVerilog features absent from v12).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HEX="$(realpath "$1")"
MAXC="${2:-20000000}"   # extra args (e.g. +pcprof=file) are passed to the simulator
IVERILOG="${IVERILOG:-iverilog}"
VVP="${VVP:-vvp}"
[ -f "$ROOT/external/picorv32/picorv32.v" ] || { echo "external/picorv32 is empty: run 'git submodule update --init'"; exit 1; }
SIM="${SIM:-$ROOT/build/soc_sim_fw}"
mkdir -p "$ROOT/build"
SRCS=("$ROOT"/rtl/sha256/sha256_{constants,round,schedule,core}.sv "$ROOT"/rtl/pcpi/slh_engine.sv "$ROOT"/rtl/pcpi/xsha256_pcpi.sv "$ROOT"/rtl/pcpi/zbb_zknh_pcpi.sv
      "$ROOT"/rtl/soc/{cycle_counter,instruction_memory,data_memory,soc_ram}.sv
      "$ROOT"/external/picorv32/picorv32.v "$ROOT"/rtl/cpu/picorv32_wrapper.v
      "$ROOT"/rtl/soc/riscv_soc.sv "$ROOT"/testbench/soc/tb_riscv_soc.sv)
if [ ! -f "$SIM" ] || [ -n "$(find "${SRCS[@]}" -newer "$SIM" 2>/dev/null)" ]; then
  "$IVERILOG" -g2012 -I"$ROOT/rtl/sha256" -o "$SIM" "${SRCS[@]}" 2>&1 | grep -v "cannot be synthesized" || true
fi
if command -v stdbuf >/dev/null; then stdbuf -oL "$VVP" "$SIM" +firmware="$HEX" +maxcycles="$MAXC" "${@:3}"; else "$VVP" "$SIM" +firmware="$HEX" +maxcycles="$MAXC" "${@:3}"; fi
