// -----------------------------------------------------------------------------
// Module      : riscv_ahb_arbiter
// File        : riscv_ahb_arbiter.sv
// Author      : Eugenio Ressa
// Date        : 2026-12-10
// Version     : v1.0
//
// Functionality
// - Arbitrates instruction and data AHB requests to the memory interface.
// -----------------------------------------------------------------------------
module riscv_ahb_arbiter (
  input logic clk_i,
  input logic rst_ni,
  riscv_ahb_if.slave i_ahb_if,
  riscv_ahb_if.slave d_ahb_if,
  riscv_ahb_if.master memory_ahb_if
);
  localparam logic [1:0] HTRANS_IDLE = 2'b00;

  logic busy_q;
  logic owner_d_q;
  logic req_i;
  logic req_d;
  logic issue_i;
  logic issue_d;

  assign req_i = i_ahb_if.ahb_htrans_o[1];
  assign req_d = d_ahb_if.ahb_htrans_o[1];

  always_comb begin
    issue_i = 1'b0;
    issue_d = 1'b0;
    if (!busy_q) begin
      if (req_d)
        issue_d = 1'b1;
      else if (req_i)
        issue_i = 1'b1;
    end
  end

  always_comb begin
    memory_ahb_if.ahb_haddr_o  = 32'b0;
    memory_ahb_if.ahb_htrans_o = HTRANS_IDLE;
    memory_ahb_if.ahb_hwrite_o = 1'b0;
    memory_ahb_if.ahb_hsize_o  = 3'b010;
    memory_ahb_if.ahb_hwdata_o = '0;

    if (issue_d) begin
      memory_ahb_if.ahb_haddr_o  = d_ahb_if.ahb_haddr_o;
      memory_ahb_if.ahb_htrans_o = d_ahb_if.ahb_htrans_o;
      memory_ahb_if.ahb_hwrite_o = d_ahb_if.ahb_hwrite_o;
      memory_ahb_if.ahb_hsize_o  = d_ahb_if.ahb_hsize_o;
      memory_ahb_if.ahb_hwdata_o = d_ahb_if.ahb_hwdata_o;
    end else if (issue_i) begin
      memory_ahb_if.ahb_haddr_o  = i_ahb_if.ahb_haddr_o;
      memory_ahb_if.ahb_htrans_o = i_ahb_if.ahb_htrans_o;
      memory_ahb_if.ahb_hwrite_o = i_ahb_if.ahb_hwrite_o;
      memory_ahb_if.ahb_hsize_o  = i_ahb_if.ahb_hsize_o;
    end

    if (busy_q)
      memory_ahb_if.ahb_hwdata_o = owner_d_q
        ? d_ahb_if.ahb_hwdata_o
        : i_ahb_if.ahb_hwdata_o;
  end

  always_comb begin
    i_ahb_if.ahb_hrdata_i = '0;
    i_ahb_if.ahb_hresp_i  = 1'b0;
    i_ahb_if.ahb_hready_i = 1'b1;
    d_ahb_if.ahb_hrdata_i = '0;
    d_ahb_if.ahb_hresp_i  = 1'b0;
    d_ahb_if.ahb_hready_i = 1'b1;

    if (!busy_q) begin
      if (issue_i) begin
        i_ahb_if.ahb_hready_i = 1'b0;
        if (req_d)
          d_ahb_if.ahb_hready_i = 1'b0;
      end else if (issue_d) begin
        d_ahb_if.ahb_hready_i = 1'b0;
        if (req_i)
          i_ahb_if.ahb_hready_i = 1'b0;
      end
    end else if (owner_d_q) begin
      d_ahb_if.ahb_hrdata_i = memory_ahb_if.ahb_hrdata_i;
      d_ahb_if.ahb_hresp_i  = memory_ahb_if.ahb_hresp_i;
      d_ahb_if.ahb_hready_i = memory_ahb_if.ahb_hready_i;
      i_ahb_if.ahb_hready_i = 1'b0;
    end else begin
      i_ahb_if.ahb_hrdata_i = memory_ahb_if.ahb_hrdata_i;
      i_ahb_if.ahb_hresp_i  = memory_ahb_if.ahb_hresp_i;
      i_ahb_if.ahb_hready_i = memory_ahb_if.ahb_hready_i;
      d_ahb_if.ahb_hready_i = 1'b0;
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      busy_q    <= 1'b0;
      owner_d_q <= 1'b0;
    end else if (!busy_q) begin
      if (issue_d) begin
        busy_q    <= 1'b1;
        owner_d_q <= 1'b1;
      end else if (issue_i) begin
        busy_q    <= 1'b1;
        owner_d_q <= 1'b0;
      end
    end else if (memory_ahb_if.ahb_hready_i) begin
      busy_q <= 1'b0;
    end
  end

endmodule
