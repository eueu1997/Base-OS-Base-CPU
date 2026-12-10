// -----------------------------------------------------------------------------
// Interface   : riscv_ahb_if
// File        : riscv-i.sv
// Author      : Eugenio Ressa
// Date        : 2026-12-10
// Version     : v1.0
//
// Functionality
// - Defines the AHB interface and its master and slave modports.
// -----------------------------------------------------------------------------
interface riscv_ahb_if #(
  parameter int LINE_LENGTH = 256
);
  logic [31:0] ahb_haddr_o;
  logic [1:0]  ahb_htrans_o;
  logic        ahb_hwrite_o;
  logic [2:0]  ahb_hsize_o;
  logic [LINE_LENGTH-1:0] ahb_hwdata_o;
  logic [LINE_LENGTH-1:0] ahb_hrdata_i;
  logic        ahb_hready_i;
  logic        ahb_hresp_i;

  modport master (
    output ahb_haddr_o,
    output ahb_htrans_o,
    output ahb_hwrite_o,
    output ahb_hsize_o,
    output ahb_hwdata_o,
    input  ahb_hrdata_i,
    input  ahb_hready_i,
    input  ahb_hresp_i
  );

  modport slave (
    input  ahb_haddr_o,
    input  ahb_htrans_o,
    input  ahb_hwrite_o,
    input  ahb_hsize_o,
    input  ahb_hwdata_o,
    output ahb_hrdata_i,
    output ahb_hready_i,
    output ahb_hresp_i
  );
endinterface
