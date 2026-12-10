// -----------------------------------------------------------------------------
// Module      : riscv_ahb_ram_slave
// File        : riscv_ahb_ram_slave.sv
// Author      : Eugenio Ressa
// Date        : 2026-07-29
// Version     : v1.1
//
// Functionality
// - Unified AHB-Lite RAM slave used as common backing memory for both
//   instruction-cache refills and data-cache refill/write-back traffic.
// - Exposes a 4 GB byte address space (32-bit address).
// - Supports one read or one write transaction at a time.
// - Storage lives in riscv_ram_sparse, instantiated below, so the memory
//   array can be swapped for a synthesis black box independently of this
//   AHB-Lite protocol logic.
// - Zero wait-state from the slave point of view (HREADY always high).
//
// Integration Notes
// - AHB-Lite is pipelined: address/control sampled in cycle N, read data
//   returned in cycle N+1. This module registers address/control/write data
//   and drives riscv_ram_sparse's read/write port from those registered
//   values one cycle later.
// - Bus payload is line-wide (LINE_LENGTH bits, 256 by default). For writes,
//   only the 32-bit lane selected by the address is committed into RAM.
//   This lets the D-cache keep internal 32-bit semantics while using a
//   256-bit shared AHB payload.
// - Uninitialized locations read as zero.
// - Optional boot image preload can initialize the first BOOT_WORDS words
//   starting at address 0x0000_0000.
// -----------------------------------------------------------------------------
module riscv_ahb_ram_slave #(
  parameter int    BOOT_WORDS    = 1024,
  parameter int    LINE_WORDS  = 8,
  parameter int    LINE_LENGTH = 2**LINE_WORDS,
  parameter string BOOT_HEX_FILE = ""
) (
  input logic clk_i,
  input logic rst_ni,
  riscv_ahb_if.slave ahb_if
);

  logic        req_q;
  logic        write_q;
  logic [31:0] addr_q;

  assign ahb_if.ahb_hready_i = 1'b1;
  assign ahb_if.ahb_hresp_i = 1'b0;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      req_q <= 1'b0;
      write_q <= 1'b0;
      addr_q <= '0;
    end else begin
      req_q <= ahb_if.ahb_htrans_o[1];
      if (ahb_if.ahb_htrans_o[1]) begin
        write_q <= ahb_if.ahb_hwrite_o;
        addr_q <= ahb_if.ahb_haddr_o;
      end
    end
  end

  riscv_ram_sparse #(
    .BOOT_WORDS    (BOOT_WORDS),
    .LINE_WORDS    (LINE_WORDS),
    .LINE_LENGTH   (LINE_LENGTH),
    .BOOT_HEX_FILE (BOOT_HEX_FILE)
  ) u_ram (
    .clk_i   (clk_i),
    .rst_ni  (rst_ni),
    .addr_i   (addr_q),
    .req_i    (req_q),
    .we_i     (write_q),
    .wdata_i  (ahb_if.ahb_hwdata_o),
    .rdata_o  (ahb_if.ahb_hrdata_i),
    .hready_o (),
    .hresp_o  ()
  );

endmodule
