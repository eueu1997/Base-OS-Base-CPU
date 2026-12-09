#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
RTL_DIR="$(cd -- "$SCRIPT_DIR/../rtl" && pwd)"
INORDER_RTL_DIR="$(cd -- "$RTL_DIR/InOrderExecution" && pwd)"
COMMON_RTL_DIR="$(cd -- "$RTL_DIR/common" && pwd)"
BUILD_DIR="${BUILD_DIR:-$SCRIPT_DIR/build/verilator-riscv-inorder-id-ex-stage-pkg-tb}"

mkdir -p "$BUILD_DIR"

verilator \
  --binary \
  --timing \
  -Wall \
  -Wno-fatal \
  --top-module riscv_inorder_id_ex_stage_pkg_tb \
  --Mdir "$BUILD_DIR" \
  "$RTL_DIR/riscv_instr_pkg.sv" \
  "$SCRIPT_DIR/riscv_inorder_id_ex_stage_pkg_tb.sv" \
  "$INORDER_RTL_DIR/riscv_id_ex_stage.sv" \
  "$COMMON_RTL_DIR/riscv_alu_addsub.sv" \
  "$COMMON_RTL_DIR/riscv_alu_shift.sv" \
  "$COMMON_RTL_DIR/riscv_alu_logic.sv" \
  "$COMMON_RTL_DIR/riscv_alu_compare.sv"

(cd "$BUILD_DIR" && ./Vriscv_inorder_id_ex_stage_pkg_tb)
