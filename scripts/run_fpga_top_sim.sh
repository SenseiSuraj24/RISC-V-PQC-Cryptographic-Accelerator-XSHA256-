#!/usr/bin/env bash
# Simulate the Basys 3 top level (reset logic + UART console, firmware in block RAM) and decode the UART.
#   scripts/run_fpga_top_sim.sh <firmware.mem|hex> [+expect=<text>] [+maxcycles=N]
# Needs Icarus Verilog >= 14. Uses the board clock directly (no MMCM) and a 2.5 Mbaud UART to keep it short.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HEX="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; shift
IVERILOG="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
mkdir -p "$ROOT/build"
"$IVERILOG" -g2012 -I"$ROOT/rtl/sha256" -I"$ROOT/fpga/basys3/sim" -DFW_HEX_PATH="\"$HEX\"" -o "$ROOT/build/fpga_top_sim" \
  "$ROOT"/rtl/sha256/sha256_{constants,round,schedule,core}.sv "$ROOT"/rtl/pcpi/slh_engine.sv "$ROOT"/rtl/pcpi/xsha256_pcpi.sv "$ROOT"/rtl/pcpi/zbb_zknh_pcpi.sv \
  "$ROOT"/rtl/soc/{cycle_counter,soc_ram,uart_tx}.sv "$ROOT"/external/picorv32/picorv32.v "$ROOT"/rtl/cpu/picorv32_wrapper.v \
  "$ROOT"/rtl/soc/riscv_soc.sv "$ROOT"/fpga/basys3/fpga_top.sv "$ROOT"/testbench/soc/tb_fpga_top.sv 2>&1 | grep -v "cannot be synthesized" || true
"$VVP" "$ROOT/build/fpga_top_sim" "$@"
