COCOTB_DIR := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
RTL_DIR := $(abspath $(COCOTB_DIR)/../../rtl/OOOExecution)

TOPLEVEL_LANG = verilog
SIM = verilator
TOPLEVEL = tomasulo_top
COCOTB_TEST_MODULES = test_tomasulo_top
export PYTHONPATH := $(COCOTB_DIR):$(PYTHONPATH)
COMPILE_ARGS += --timing -Wno-fatal

VERILOG_SOURCES = \
	$(abspath $(RTL_DIR)/../riscv_instr_pkg.sv) \
	$(RTL_DIR)/tomasulo_top.sv \
	$(RTL_DIR)/tomasulo_ROB.sv \
	$(RTL_DIR)/tomasulo_RF.sv \
	$(RTL_DIR)/tomasulo_RS_top.sv \
	$(RTL_DIR)/tomasulo_RS.sv

include $(shell cocotb-config --makefiles)/Makefile.sim
