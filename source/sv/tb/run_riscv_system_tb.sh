#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
RTL_DIR="$(cd -- "$SCRIPT_DIR/../rtl" && pwd)"
COMMON_RTL_DIR="$RTL_DIR/common"

case "${1:-io}" in
  io)  USE_OOO=0 ;;
  ooo) USE_OOO=1 ;;
  *) echo "Usage: $0 [io|ooo]" >&2; exit 2 ;;
esac
if (( $# > 1 )); then
  echo "Usage: $0 [io|ooo]" >&2
  exit 2
fi

BUILD_DIR="${BUILD_DIR:-$SCRIPT_DIR/build/verilator-riscv-system-${1:-io}}"
mkdir -p "$BUILD_DIR"

verilator --binary --timing -j 2 -Wno-fatal \
  --top-module riscv_system_tb \
  -GUSE_OOO="$USE_OOO" \
  --Mdir "$BUILD_DIR" \
  "$RTL_DIR/riscv_instr_pkg.sv" \
  "$COMMON_RTL_DIR/riscv-i.sv" \
  "$COMMON_RTL_DIR/riscv_cache_if.sv" \
  "$SCRIPT_DIR/riscv_system_tb.sv" \
  "$COMMON_RTL_DIR/riscv_top.sv" \
  "$COMMON_RTL_DIR/riscv_memory_subsystem.sv" \
  "$COMMON_RTL_DIR/riscv_ahb_arbiter.sv" \
  "$COMMON_RTL_DIR/riscv_ahb_ram_slave.sv" \
  "$COMMON_RTL_DIR/riscv_ram_sparse.sv" \
  "$COMMON_RTL_DIR/riscv_icache.sv" \
  "$COMMON_RTL_DIR/riscv_dcache_ctrl.sv" \
  "$COMMON_RTL_DIR/set_associative_cache.sv" \
  "$COMMON_RTL_DIR/cache_set.sv" \
  "$COMMON_RTL_DIR/cache_way.sv" \
  "$COMMON_RTL_DIR/riscv_if_stage.sv" \
  "$COMMON_RTL_DIR/riscv_regfile.sv" \
  "$COMMON_RTL_DIR/riscv_alu_addsub.sv" \
  "$COMMON_RTL_DIR/riscv_alu_shift.sv" \
  "$COMMON_RTL_DIR/riscv_alu_logic.sv" \
  "$COMMON_RTL_DIR/riscv_alu_compare.sv" \
  "$RTL_DIR/InOrderExecution/riscv.sv" \
  "$RTL_DIR/InOrderExecution/riscv_id_ex_stage.sv" \
  "$RTL_DIR/InOrderExecution/riscv_wb_stage.sv" \
  "$RTL_DIR/OOOExecution/"*.sv

"$BUILD_DIR/Vriscv_system_tb"
