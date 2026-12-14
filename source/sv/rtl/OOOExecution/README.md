# OOO ID/EX Waveform Model

`riscv_id_ex_stage_selfcheck_tb` is a directed, self-checking testbench for
the OOO ID/EX functional units, RAW/WAR/WAW hazards, taken branch and jump
redirects, memory store/load behavior, and delayed register-file writeback.
Run it from WSL with
`source/sv/tb/run_riscv_id_ex_stage_selfcheck_tb.sh`.

`riscv_ooo_id_ex_stage_tb` initializes `x1` for the early negative-offset
memory operations, drives 50 distinct instructions one per cycle, then allows
100 observation cycles. It generates a hierarchical VCD and checks that the
third instruction's negative-offset load resolves to an in-range address.
The instruction order is fixed: branch/jump targets do not alter stimulus.

## FU Models

- BRANCH: evaluates all six RV32I conditions, computes the PC-relative target,
  and completes with a 0/1 taken result. This result is completion metadata,
  not an architectural register write.
- JUMP: implements JAL/JALR target calculation, including clearing JALR bit 0,
  and returns PC+4 to the ROB.
- MEMORY: a cache-backed unit. It latches the request address, width and ROB
  tag, issues the access on the shared `riscv_cache_if` data interface
  (`d_cache_if`), waits for cache acceptance and response, and completes with
  the latched ROB tag. Loads and stores support byte, halfword, and word
  widths, little-endian ordering, and signed/unsigned load extension.
- ALU, branch and jump results are combinational and retain the dispatched
  ROB tag. Enables are reset-gated in ID/EX, and FU consumption assumes
  single-cycle completion for those units.

Inspect `u_dut.fu_*`, `u_dut.branch_taken`, `u_dut.branch_target`,
`u_dut.jump_target`, `u_dut.mem_*`, and `u_dut.u_tomasulo` in the waveform.
Taken branches and JAL/JALR operations drive the PC redirect outputs, consumed
by the IF stage. The OOO implementation still has no ROB-driven redirect
ordering or speculative recovery for younger in-flight instructions. Loads
and stores go through the common data cache (selected by `riscv_top` with
`USE_OOO=1`) and return through the FU result bus, not the external WB
inputs. Stores access the cache at execution, so this model does not provide
precise memory ordering or rollback.

## Existing Integration Limitations

The issue decoder supplies the ROB with an instruction class: register result
(including loads), control flow (branches and JAL/JALR), store, or none for an
invalid issue or unsupported encoding. JAL/JALR also produce PC+4 for `rd`;
the control class alone does not distinguish them from branches. The ROB
currently records only whether an entry is control flow; this classification
does not yet govern register commits, store retirement, or illegal allocation.

This test is an observation stimulus, not evidence that all 50 instructions
are accepted or committed. The multi-entry RS is implemented, but the
surrounding issue and retirement path still has limitations:

- The ROB recognizes accepted, legal branch encodings and receives branch FU
  completion and outcome, but its branch-handling state machine is incomplete.
  Complete speculative recovery and wrong-path flushing are not implemented.
- The ROB stops accepting FU results when full; the full flag is not released
  through a working retirement path. In the self-checking test, a load returns
  the expected data but is not retired into the architectural register file.
- The RS rejects allocation while full. `tomasulo_top.rs_accept_o` exposes
  per-FU capacity, but ROB/RF allocation and the upstream sender do not yet
  stall/retry together. An unaccepted instruction must be retried upstream.
- The top still decodes rd/rs1/rs2 unconditionally. Branch/store must not
  rename an architectural destination; immediate-only operands must not
  introduce register dependencies. These issues remain in the existing core.
- Decode and issue are gated by the issue-valid input for every instruction
  class, so an invalid cycle no longer allocates or reports illegal
  instructions.

## Reservation Station

`RS_SIZE` sets the number of entries per FU (default 4) and is forwarded by
`tomasulo_top`. Positive sizes including 1 and non-powers-of-two are supported.

- Allocation occurs on a rising edge when `instr_load_i && issue_ready_o`.
  The lowest-index free entry is selected combinationally, keeping the
  instruction and PC aligned with the decode on that edge. A full station
  with no dispatch does not overwrite an existing entry.
- Every occupied entry checks every valid FU lane for both missing tags on
  each edge. The values are captured independently; one broadcast can wake
  multiple entries and both operands. Already-ready operands are not changed.
  If duplicate valid tags appear, the lowest-index FU lane wins.
- ROB commit broadcasts also wake entries by ROB position, so an operand is
  not lost when its FU result leaves the result bus before the dependent
  instruction becomes ready. A matching commit is considered on allocation
  as well as for already-occupied entries.
- Newly allocated entries also capture matching broadcasts on the allocation
  edge, avoiding a missed result during insertion.
- `slot_ready_o` marks occupied entries with both operands present. Arbitration
  selects the lowest-index ready entry from registered state. A result captured
  on edge N can therefore cause dispatch on edge N+1, not edge N.
- `rs_ready_o` is registered dispatch-valid, with aligned operands, instruction,
  PC and ROB tag. At most one entry dispatches per cycle. Consecutive dispatches
  may keep valid high across cycles; each cycle is a distinct instruction.
- Dispatch frees its entry on the same edge and that entry is eligible for
  simultaneous replacement. `issue_ready_o` includes this capacity lookahead.
- FU acceptance is assumed whenever dispatch-valid is high; there is no FU
  ready/stall handshake. Lowest-index priority is not an age-based policy.
- Reset clears all occupied/ready flags and output registers.

The independent self-checking `tomasulo_rs_tb` covers depths 1, 3 and 4,
parallel wakeup, invalid lanes, arbitration, overflow rejection, same-edge
replacement, allocation-time forwarding, metadata alignment and reset.
The existing waveform-only testbenches are unchanged.

```sh
xrun -64bit -sv -top tomasulo_rs_tb \
  source/sv/rtl/OOOExecution/tomasulo_RS.sv \
  source/sv/tb/tomasulo_rs_tb.sv
```

## Xcelium

From the repository root, in an environment with Xcelium configured:

```sh
xrun -64bit -sv -access +rwc -top riscv_ooo_id_ex_stage_tb \
  source/sv/rtl/riscv_instr_pkg.sv \
  source/sv/rtl/OOOExecution/tomasulo_RF.sv \
  source/sv/rtl/OOOExecution/tomasulo_ROB.sv \
  source/sv/rtl/OOOExecution/tomasulo_RS.sv \
  source/sv/rtl/OOOExecution/tomasulo_top.sv \
  source/sv/rtl/common/riscv_alu_*.sv \
  source/sv/rtl/OOOExecution/riscv_fu_*.sv \
  source/sv/rtl/OOOExecution/riscv_id_ex_stage.sv \
  source/sv/tb/riscv_ooo_id_ex_stage_tb.sv
```

Compile only the OOO ID/EX definition, not the same-named in-order module.
The VCD is written to the simulator working directory as
`riscv_ooo_id_ex_stage_tb.vcd`.