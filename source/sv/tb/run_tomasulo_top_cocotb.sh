#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
COCOTB_VENV="${COCOTB_VENV:-$HOME/.venvs/base-os-cocotb}"
BUILD_DIR="${BUILD_DIR:-$SCRIPT_DIR/build/cocotb-tomasulo-top}"

if [[ ! -f "$COCOTB_VENV/bin/activate" ]]; then
  echo "cocotb virtual environment not found: $COCOTB_VENV" >&2
  echo "Create it with: python3 -m venv \"$COCOTB_VENV\" && \"$COCOTB_VENV/bin/pip\" install cocotb" >&2
  exit 1
fi

source "$COCOTB_VENV/bin/activate"
export PYTHONDONTWRITEBYTECODE=1
mkdir -p "$BUILD_DIR"

exec make -C "$BUILD_DIR" -f "$SCRIPT_DIR/cocotb/Makefile"
