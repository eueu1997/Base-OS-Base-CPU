import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles


@cocotb.test()
async def reset_and_clock_only(dut):
    dut.instr_i.value = 0
    dut.pc_i.value = 0
    dut.result_value_i.value = 0
    dut.result_dest_i.value = 0
    dut.result_en_i.value = 0

    # rst_i is active-low in the instantiated ROB, register file, and reservation stations.
    dut.rst_i.value = 0
    cocotb.start_soon(Clock(dut.clk_i, 10, unit="ns").start())
    await ClockCycles(dut.clk_i, 5)

    dut.rst_i.value = 1
    await ClockCycles(dut.clk_i, 5)
