#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
COMMON_RTL_DIR="$(cd -- "$SCRIPT_DIR/../rtl/common" && pwd)"
BUILD_DIR="${BUILD_DIR:-$SCRIPT_DIR/build/verilator-cache-set-valid}"
VCD_FILE="$BUILD_DIR/cache_set_valid_tb.vcd"
mkdir -p "$BUILD_DIR"

verilator --binary --timing --trace -j 2 -Wno-fatal \
  --top-module cache_set_valid_tb \
  --Mdir "$BUILD_DIR" \
  "$SCRIPT_DIR/cache_set_valid_tb.sv" \
  "$COMMON_RTL_DIR/cache_set.sv" \
  "$COMMON_RTL_DIR/cache_way.sv"

echo "Waveform: $VCD_FILE"
sim_status=0
"$BUILD_DIR/Vcache_set_valid_tb" "+vcd=$VCD_FILE" || sim_status=$?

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
