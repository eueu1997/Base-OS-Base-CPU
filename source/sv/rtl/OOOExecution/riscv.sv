// -----------------------------------------------------------------------------
// Module      : riscv_ooo
// File        : riscv.sv
// Author      : Eugenio Ressa
// Date        : 2026-12-10
// Version     : v1.0
//
// Functionality
// - Connects the out-of-order core stages to the cache interfaces.
// -----------------------------------------------------------------------------
module riscv_ooo # (
  parameter int LINE_WORDS = 8,
  parameter int LINE_LENGTH = 2**LINE_WORDS,
  parameter int MEMORY_BYTES = 4096,
  parameter logic [31:0] MEMORY_BASE_ADDR = 32'h0000_0000
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  output logic        illegal_instr_o,

  riscv_cache_if.core i_cache_if,
  riscv_cache_if.core d_cache_if
);

  // IF stage outputs.
  logic        if_valid_q;
  logic [31:0] if_pc_q;
  logic [31:0] if_instr_q;

  logic        issue_ready;
  logic        issue_stall;

  logic        id_pc_redirect_valid_q;
  logic [31:0] id_pc_redirect_addr_q;

  // IF stage: compute instruction address and sequential next PC.
  riscv_if_stage #(
    .LINE_WORDS    (LINE_WORDS),
    .LINE_LENGTH   (LINE_LENGTH)
  ) u_if_stage (
    .clk_i               (clk_i),               // Core clock domain for IF/ID stage registers.
    .rst_ni              (rst_ni),               // Active-low reset for IF stage state.
    .pc_redirect_valid_i (id_pc_redirect_valid_q), // Registered branch/jump redirect request from ID/EX stage.
    .pc_redirect_addr_i  (id_pc_redirect_addr_q),  // Registered branch/jump redirect target from ID/EX stage.
    .stall_i             (issue_stall),
    .flush_i             (id_pc_redirect_valid_q),
    .if_valid_o          (if_valid_q),           // Registered IF/ID valid consumed by ID/EX stage.
    .if_pc_o             (if_pc_q),              // Registered IF/ID PC consumed by ID/EX stage.
    .if_instr_o          (if_instr_q),
    .cache_if            (i_cache_if)
  );

  assign issue_stall = if_valid_q && !issue_ready;

  // ID/EX stage: decode and execute minimal RV32I operations.
  riscv_id_ex_stage u_id_ex_stage (
    .clk_i              (clk_i),                  // Core clock for stage output registers.
    .rst_ni             (rst_ni),                 // Active-low reset for ID/EX outputs.
    .hold_i             (1'b0),
    .valid_i            (if_valid_q & ~id_pc_redirect_valid_q),
    .issue_ready_o      (issue_ready),
    .pc_i               (if_pc_q),                // IF/ID PC used by AUIPC/JAL/JALR/BRANCH address generation.
    .instr_i            (if_instr_q),             // IF/ID instruction word to decode.
    .pc_redirect_valid_o(id_pc_redirect_valid_q), // Registered branch/jump redirect request to top-level PC logic.
    .pc_redirect_addr_o (id_pc_redirect_addr_q),  // Registered redirect target address to top-level PC logic.
    .illegal_instr_o    (illegal_instr_o),        // Registered illegal-instruction flag exported at top level.
    .load_valid_o       (),
    .load_rd_o          (),
    .d_cache_if         (d_cache_if)
  );

endmodule
