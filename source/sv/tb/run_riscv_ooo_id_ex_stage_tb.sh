#!/usr/bin/env bash
# bash source/sv/tb/run_tomasulo_top_tb.sh su wsl
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
RTL_DIR="$(cd -- "$SCRIPT_DIR/../rtl/OOOExecution" && pwd)"
COMMON_RTL_DIR="$(cd -- "$SCRIPT_DIR/../rtl/common" && pwd)"
BUILD_DIR="${BUILD_DIR:-$SCRIPT_DIR/build/verilator-riscv-ooo-id-ex-stage-tb}"

mkdir -p "$BUILD_DIR"

verilator \
  --binary \
  --timing \
  --trace \
  -Wall \
  -Wno-fatal \
  --top-module riscv_ooo_id_ex_stage_tb \
  --Mdir "$BUILD_DIR" \
  "$SCRIPT_DIR/../rtl/riscv_instr_pkg.sv" \
  "$COMMON_RTL_DIR/riscv_cache_if.sv" \
  "$SCRIPT_DIR/riscv_ooo_id_ex_stage_tb.sv" \
  "$RTL_DIR/riscv_id_ex_stage.sv" \
  "$RTL_DIR/tomasulo_top.sv" \
  "$RTL_DIR/tomasulo_ROB.sv" \
  "$RTL_DIR/tomasulo_RF.sv" \
  "$RTL_DIR/tomasulo_RS_top.sv" \
  "$RTL_DIR/tomasulo_RS.sv" \
  "$COMMON_RTL_DIR/riscv_alu_addsub.sv" \
  "$COMMON_RTL_DIR/riscv_alu_shift.sv" \
  "$COMMON_RTL_DIR/riscv_alu_logic.sv" \
  "$COMMON_RTL_DIR/riscv_alu_compare.sv" \
  "$RTL_DIR/riscv_fu_branch.sv" \
  "$RTL_DIR/riscv_fu_jump.sv" \
  "$RTL_DIR/riscv_fu_memory.sv"

(cd "$BUILD_DIR" && ./Vriscv_ooo_id_ex_stage_tb)

#gtkwave /mnt/c/Users/eueu/Documents/Progetti/Base-OS-Base-CPU/source/sv/tb/build/verilator-riscv-ooo-id-ex-stage-tb/riscv_ooo_id_ex_stage_tb.vcd