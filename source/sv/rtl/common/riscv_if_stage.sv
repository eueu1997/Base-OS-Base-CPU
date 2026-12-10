// -----------------------------------------------------------------------------
// Module      : riscv_if_stage
// File        : riscv_if_stage.sv
// Author      : Eugenio Ressa
// Date        : 2026-06-12
// Version     : v1.0
//
// Functionality
// - Implements the Instruction Fetch (IF) stage for the RISC-V pipeline.
// - Generates instruction request/address from the current program counter.
// - Owns and updates the architectural PC register.
// - Samples IF outputs into stage-local registers for IF/ID handoff.
//
// Integration Notes
// - IF/ID registers are internal to this stage.
// - Flush clears the registered instruction/valid outputs to a NOP state.
// - Fetch requests use a cache request/response interface. The instruction
//   cache and its AHB master are owned by the memory subsystem.
// -----------------------------------------------------------------------------
module riscv_if_stage #(
    parameter int LINE_WORDS = 8,
    parameter int LINE_LENGTH = 2**LINE_WORDS
  ) (
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic        pc_redirect_valid_i,
  input  logic [31:0] pc_redirect_addr_i,
  input  logic        stall_i,
  input  logic        flush_i,
  output logic        if_valid_o,
  output logic [31:0] if_pc_o,
  output logic [31:0] if_instr_o,
  riscv_cache_if.core cache_if
);

  // Architectural PC state owned by IF stage.
  logic [31:0] pc_q;

  logic fetch_accept;

  assign cache_if.req_valid   = rst_ni;
  assign cache_if.req_addr    = pc_q;
  assign cache_if.req_write   = 1'b0;
  assign cache_if.req_width   = 2'b10;
  assign cache_if.req_sign_ext = 1'b0;
  assign cache_if.req_wdata   = '0;
  assign cache_if.resp_ready  = ~stall_i & ~flush_i;
  assign fetch_accept = cache_if.resp_valid & cache_if.resp_ready;

  // IF stage state update: PC register and IF/ID register stage.
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      pc_q       <= 32'h0000_0000;
      if_valid_o <= 1'b0;
      if_pc_o    <= 32'h0000_0000;
      if_instr_o <= 32'h0000_0013;
    end else begin
      if (pc_redirect_valid_i) begin
        pc_q <= pc_redirect_addr_i;
      end else if (fetch_accept) begin
        pc_q <= pc_q + 32'd4;
      end

      if (flush_i) begin
        if_valid_o <= 1'b0;
        if_pc_o    <= 32'h0000_0000;
        if_instr_o <= 32'h0000_0013;
      end else if (stall_i) begin
        if_valid_o <= if_valid_o;
        if_pc_o    <= if_pc_o;
        if_instr_o <= if_instr_o;
      end else if (fetch_accept) begin
        if_valid_o <= 1'b1;
        if_pc_o    <= pc_q;
        if_instr_o <= cache_if.resp_rdata;
      end else begin
        if_valid_o <= 1'b0;
        if_instr_o <= 32'h0000_0013;
      end
    end
  end

endmodule
