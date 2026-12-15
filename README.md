Working personal projects, aiming to build from scratch a CPU with RICV Architecture and an optimized OS for it.
Actually the RISCV usa a Set Associative Cache. Test will be done in order to find best policy for Instruction cache and Data cache.
Out Of Order execution will be implemented in future. So far, Stall has been managed creating bypass and buble instatiation in case of a sequence LOAD-STORE.
So Far, 3 pipeline stage are implemented. Future synthesis will give timing in order to have data to support possible variation.
A major point will be the insertion of a convolutional accelerator, trying to integrate a ML acceleration. This will bring to some modification to Architecture.
After having a working CPU, the next step is to build above an optimized OS.

## Project structure

`source/sv/rtl/common/riscv_top.sv` is the top level. The `USE_OOO` parameter selects the in-order core (`riscv_io`) or the experimental out-of-order core (`riscv_ooo`). Caches, AHB arbiter and RAM live in `riscv_memory_subsystem`, shared by both cores. Every module that does not depend on the execution style is in `source/sv/rtl/common`.

RTL outside the current top-level hierarchy is retained under `source/sv/rtl/unused`, including alternative memory and bus implementations and standalone verification environments. Associated legacy testbenches are in `source/sv/tb/unused`. These files may still be useful independently, but are not part of the current processor integration. Unit tests for active modules remain in `source/sv/tb`.

## Processor system test

Run `bash source/sv/tb/run_riscv_system_tb.sh io` for the in-order core or
`bash source/sv/tb/run_riscv_system_tb.sh ooo` for the experimental OOO core.
Verilator and a C++ build toolchain are required. The testbench loads separate
programs into the simulated RAM, resets the processor between cases, and checks
registers, PC redirects, cache behavior and RAM writeback. It reports every
check and exits nonzero after the complete suite if any check fails. Failures
are expected while the implementation gaps below remain open. The fixed
simulation timeout can also expose lack of forward progress; this is a directed
regression, not an ISA-compliance or tape-out certification suite.
The script writes `Vriscv_system_tb.vcd` in the selected build directory and
opens it with GTKWave, including when checks fail. GTKWave is required for
automatic viewing; a failed test still returns a nonzero exit status.
`prerequisites=0` means that the required instruction, register write, bus
transaction or other prerequisite was not observed, so the check fails even
when the displayed value happens to match.
The tests cover ALU and control-flow instructions, register hazards, load/store
widths, eviction and refill, cache replacement, bus-error propagation, and OOO
forward progress and wrong-path effects. They do not establish trap or
misalignment behavior, physical implementation readiness, or formal coverage;
the current top exposes no architectural trap interface.

## D-cache valid-bit test

Run `bash source/sv/tb/run_cache_set_valid_tb.sh` to check cache-set valid bits
after reset, writes, shifts, eviction and a clean refill. The script writes
`cache_set_valid_tb.vcd` in its build directory and opens it with GTKWave,
including when a check fails.

## Memory subsystem test

Run `bash source/sv/tb/run_riscv_memory_subsystem_tb.sh` to test the complete
memory subsystem without a processor core. It checks cold and consecutive reads,
read-miss allocation and the LRU policy, dirty-data preservation, bus
error propagation and misaligned reads and stores. For misalignment, either an explicit error or
the correct data is accepted. The policy checks express the tested expectations; read
allocation and LRU are not required by the ISA. The script
generates a VCD and opens GTKWave even when checks fail. `case_id` identifies
each case in the waveform. The top-level `ram_word_<address>` signals are
falling-edge snapshots of backing RAM at the addresses used by the tests;
unallocated locations read as zero. They do not include dirty data that has
not yet been written back from the D-cache.

## Tape-out readiness: open work

Status checked on the current RTL (no synthesis or timing run performed). The in-order core is a simulatable prototype; the OOO core is exploratory and not a tape-out candidate.

### Blockers common to both cores

Memory
1. No synthesizable memory: `riscv_ram_sparse` is simulation-only (associative arrays, `$readmemh`, `initial`). Needs technology SRAM/ROM macros and a boot flow.
2. Caches are flop arrays with 256-bit lines; geometry and SRAM macros must be chosen.
3. D-cache replacement and dirty writeback require broader verification.
4. No address map or decoder (flat 4 GB space): no ROM/RAM split and no MMIO peripherals (UART, timer, GPIO).
5. Non-standard reduced AHB (256-bit payload, line-size HSIZE): `HRESP` is not propagated to the core and there is no timeout. A standard AHB-Lite/AXI bridge and complete error handling are needed.

Core and ISA
6. No privileged architecture: no CSRs, traps, interrupts, `ecall`/`ebreak`, `mret`, `fence`/`fence.i`. Illegal instructions only raise a flag.
7. No alignment checks (JALR target, misaligned loads/stores).
8. `en_i` on `riscv_top` is not connected to anything.

Verification
9. No ISA compliance run (riscv-arch-test/RISCOF or Spike reference), no coverage, no formal checks.
10. `riscv_uvm_tb.sv` still uses the old scalar-AHB core interface and must be migrated.
11. In-order lint reports combinational-loop warnings in the ALU decode.

Physical flow
12. Target technology, frequency and SDC are undefined; no synthesis, STA, power analysis, DFT/scan, CDC/RDC checks or reset-deassertion synchronizer.

### In-order specific

13. D-cache correctness: successful read misses allocate the requested word as a clean entry; failed reads are not allocated. Ways are ordered from most to least recently used and dirty victims are written back before replacement. There is no I/D coherence and no `fence.i`, so self-modifying code is unsupported.
14. The WB request-acceptance/cooldown handshake needs dedicated tests for back-to-back memory instructions and stalls.

### OOO specific (experimental)

15. A load returns correct data through the cache interface but is not retired into the architectural register file (self-check failure).
16. The ROB `full` flag is not released by a working retire path; no architectural commit interface.
17. No coordinated back-pressure between ROB, RAT and reservation stations.
18. rd/rs1/rs2 are decoded unconditionally: stores and branches must not rename a destination.
19. No speculative branch recovery: younger in-flight instructions are not squashed on redirect.
20. Stores access the cache at execution, with no precise ordering or rollback.
21. No FU back-pressure protocol and no passing end-to-end integration regression.

### Suggested order of work

1. Complete D-cache replacement, writeback and bus-error verification.
2. Define the address map; replace the RAM with SRAM macros and add the boot flow.
3. Add minimal CSRs/traps, alignment checks and `fence`/`fence.i`.
4. Run RV32I compliance and a coverage regression; migrate the UVM testbench.
5. Choose technology and frequency, then synthesis, STA, DFT and CDC.
6. Complete the OOO core as a separate effort once the in-order core is stable.
