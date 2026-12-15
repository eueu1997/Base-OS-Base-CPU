#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
RTL_DIR="$(cd -- "$SCRIPT_DIR/../rtl/OOOExecution" && pwd)"
BUILD_DIR="${BUILD_DIR:-$SCRIPT_DIR/build/verilator-tomasulo-memory-order}"
VCD_FILE="$BUILD_DIR/tomasulo_memory_order_tb.vcd"
mkdir -p "$BUILD_DIR"

verilator --binary --timing --trace -j 2 -Wno-fatal \
  --top-module tomasulo_memory_order_tb --Mdir "$BUILD_DIR" \
  "$SCRIPT_DIR/../rtl/riscv_instr_pkg.sv" \
  "$SCRIPT_DIR/tomasulo_memory_order_tb.sv" \
  "$RTL_DIR/tomasulo_top.sv" "$RTL_DIR/tomasulo_ROB.sv" \
  "$RTL_DIR/tomasulo_RF.sv" "$RTL_DIR/tomasulo_RS_top.sv" \
  "$RTL_DIR/tomasulo_RS.sv"

sim_status=0
"$BUILD_DIR/Vtomasulo_memory_order_tb" "+vcd=$VCD_FILE" || sim_status=$?
if [[ -f "$VCD_FILE" ]]; then
  viewer_status=0
  gtkwave "$VCD_FILE" || viewer_status=$?
  if (( viewer_status != 0 && sim_status == 0 )); then
    sim_status=$viewer_status
  fi
else
  echo "VCD file was not generated: $VCD_FILE" >&2
  if (( sim_status == 0 )); then
    sim_status=1
  fi
fi
exit "$sim_status"
