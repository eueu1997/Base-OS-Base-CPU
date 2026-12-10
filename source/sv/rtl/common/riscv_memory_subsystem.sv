// -----------------------------------------------------------------------------
// Module      : riscv_memory_subsystem
// File        : riscv_memory_subsystem.sv
// Author      : Eugenio Ressa
// Date        : 2026-12-10
// Version     : v1.0
//
// Functionality
// - Connects the instruction and data caches to the shared memory bus and RAM.
// -----------------------------------------------------------------------------
module riscv_memory_subsystem #(
  parameter int BOOT_WORDS = 1024,
  parameter int LINE_WORDS = 8,
  parameter int LINE_LENGTH = 2**LINE_WORDS,
  parameter string BOOT_HEX_FILE = ""
) (
  input logic clk_i,
  input logic rst_ni,
  riscv_cache_if.cache i_cache_if,
  riscv_cache_if.cache d_cache_if
);
  riscv_ahb_if #(.LINE_LENGTH(LINE_LENGTH)) i_ahb_if();
  riscv_ahb_if #(.LINE_LENGTH(LINE_LENGTH)) d_ahb_if();
  riscv_ahb_if #(.LINE_LENGTH(LINE_LENGTH)) memory_ahb_if();

  riscv_icache #(
    .ICACHE_LINE_WORDS(LINE_WORDS),
    .LINE_LENGTH(LINE_LENGTH)
  ) u_icache (
    .clk_i(clk_i),
    .rst_ni(rst_ni),
    .cache_if(i_cache_if),
    .ahb_if(i_ahb_if)
  );

  riscv_dcache_ctrl #(
    .LINE_WORDS(LINE_WORDS),
    .LINE_LENGTH(LINE_LENGTH)
  ) u_dcache_ctrl (
    .clk_i(clk_i),
    .rst_ni(rst_ni),
    .cache_if(d_cache_if),
    .stall_o(),
    .ahb_if(d_ahb_if)
  );

  riscv_ahb_arbiter u_ahb_arbiter (
    .clk_i(clk_i),
    .rst_ni(rst_ni),
    .i_ahb_if(i_ahb_if),
    .d_ahb_if(d_ahb_if),
    .memory_ahb_if(memory_ahb_if)
  );

  riscv_ahb_ram_slave #(
    .BOOT_WORDS(BOOT_WORDS),
    .LINE_WORDS(LINE_WORDS),
    .LINE_LENGTH(LINE_LENGTH),
    .BOOT_HEX_FILE(BOOT_HEX_FILE)
  ) u_ahb_ram_slave (
    .clk_i(clk_i),
    .rst_ni(rst_ni),
    .ahb_if(memory_ahb_if)
  );
endmodule
