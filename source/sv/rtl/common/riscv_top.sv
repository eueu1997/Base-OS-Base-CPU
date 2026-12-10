// -----------------------------------------------------------------------------
// Module      : riscv_top
// File        : riscv_top.sv
// Author      : Eugenio Ressa
// Date        : 2026-12-10
// Version     : v1.0
//
// Functionality
// - Selects an in-order or out-of-order core and connects the memory subsystem.
// -----------------------------------------------------------------------------
module riscv_top #(
  parameter bit USE_OOO = 1'b0,
  parameter int IMEM_WORDS = 1024,
  parameter int LINE_WORDS = 8,
  parameter int LINE_LENGTH = 2**LINE_WORDS,
  parameter string IMEM_HEX_FILE = ""
) (
  input logic clk_i,
  input logic rst_ni,
  input logic en_i,
  output logic illegal_instr_o
);
  riscv_cache_if i_cache_if();
  riscv_cache_if d_cache_if();

  generate
    if (USE_OOO) begin : gen_ooo_core
      riscv_ooo #(
        .LINE_WORDS(LINE_WORDS),
        .LINE_LENGTH(LINE_LENGTH)
      ) u_core (
        .clk_i(clk_i),
        .rst_ni(rst_ni),
        .illegal_instr_o(illegal_instr_o),
        .i_cache_if(i_cache_if),
        .d_cache_if(d_cache_if)
      );
    end else begin : gen_inorder_core
      riscv_io #(
        .LINE_WORDS(LINE_WORDS),
        .LINE_LENGTH(LINE_LENGTH)
      ) u_core (
        .clk_i(clk_i),
        .rst_ni(rst_ni),
        .illegal_instr_o(illegal_instr_o),
        .i_cache_if(i_cache_if),
        .d_cache_if(d_cache_if)
      );
    end
  endgenerate

  riscv_memory_subsystem #(
    .BOOT_WORDS(IMEM_WORDS),
    .LINE_WORDS(LINE_WORDS),
    .LINE_LENGTH(LINE_LENGTH),
    .BOOT_HEX_FILE(IMEM_HEX_FILE)
  ) u_memory_subsystem (
    .clk_i(clk_i),
    .rst_ni(rst_ni),
    .i_cache_if(i_cache_if),
    .d_cache_if(d_cache_if)
  );

endmodule
