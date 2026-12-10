# RISC-V UVM environment

The legacy UVM environment is retained in `source/sv/tb/unused`. It was
written for the former standalone `riscv` core with scalar AHB-Lite ports.
The current cores use cache interfaces, so the environment must be migrated
before it can test the current processor.

The intended top is `riscv_uvm_tb` and the default test is
`riscv_smoke_test`.

The original smoke program was intended to check ALU forwarding, a store, a
load, and absence of an illegal-instruction response. It is not a current
regression test.