#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
COMMON_RTL_DIR="$(cd -- "$SCRIPT_DIR/../rtl/common" && pwd)"
BUILD_DIR="${BUILD_DIR:-$SCRIPT_DIR/build/verilator-riscv-memory-subsystem}"
VCD_FILE="$BUILD_DIR/riscv_memory_subsystem_tb.vcd"
mkdir -p "$BUILD_DIR"

verilator --binary --timing --trace -j 2 -Wno-fatal \
  --top-module riscv_memory_subsystem_tb \
  --Mdir "$BUILD_DIR" \
  "$COMMON_RTL_DIR/riscv-i.sv" \
  "$COMMON_RTL_DIR/riscv_cache_if.sv" \
  "$SCRIPT_DIR/riscv_memory_subsystem_tb.sv" \
  "$COMMON_RTL_DIR/riscv_memory_subsystem.sv" \
  "$COMMON_RTL_DIR/riscv_ahb_arbiter.sv" \
  "$COMMON_RTL_DIR/riscv_ahb_ram_slave.sv" \
  "$COMMON_RTL_DIR/riscv_ram_sparse.sv" \
  "$COMMON_RTL_DIR/riscv_icache.sv" \
  "$COMMON_RTL_DIR/riscv_dcache_ctrl.sv" \
  "$COMMON_RTL_DIR/set_associative_cache.sv" \
  "$COMMON_RTL_DIR/cache_set.sv" \
  "$COMMON_RTL_DIR/cache_way.sv"

echo "Waveform: $VCD_FILE"
sim_status=0
"$BUILD_DIR/Vriscv_memory_subsystem_tb" "+vcd=$VCD_FILE" || sim_status=$?

if [[ -f "$VCD_FILE" ]]; then
  viewer_status=0
  gtkwave "$VCD_FILE" || viewer_status=$?
  if (( viewer_status != 0 )); then
    echo "GTKWave could not open $VCD_FILE (exit $viewer_status)" >&2
    if (( sim_status == 0 )); then
      sim_status=$viewer_status
    fi
  fi
else
  echo "VCD file was not generated: $VCD_FILE" >&2
  if (( sim_status == 0 )); then
    sim_status=1
  fi
fi

exit "$sim_status"
