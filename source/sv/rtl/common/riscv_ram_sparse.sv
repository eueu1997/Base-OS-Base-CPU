// -----------------------------------------------------------------------------
// Module      : riscv_ram_sparse
// File        : riscv_ram_sparse.sv
// Author      : Eugenio Ressa
// Date        : 2026-09-07
// Version     : v1.0
//
// Functionality
// - Sparse associative storage backing riscv_ahb_ram_slave, isolated so the
//   non-synthesizable memory array can be swapped for a synthesis black box
//   while the AHB-Lite protocol logic in riscv_ahb_ram_slave stays intact.
// - Storage is line-addressable (LINE_LENGTH bits per line); a write only
//   commits the 32-bit lane selected by addr_i within its line.
// - Read is combinational on addr_i; uninitialized lines read as zero.
// - Optional boot image preload initializes the first BOOT_WORDS words
//   starting at address 0x0000_0000.
// -----------------------------------------------------------------------------
module riscv_ram_sparse #(
  parameter int    BOOT_WORDS    = 1024,
  parameter int    LINE_WORDS    = 8,
  parameter int    LINE_LENGTH   = 2**LINE_WORDS,
  parameter string BOOT_HEX_FILE = ""
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  input  logic [31:0] addr_i,
  input  logic         we_i,
  input  logic        req_i,
  input  logic [LINE_LENGTH-1:0] wdata_i,

  output logic [LINE_LENGTH-1:0] rdata_o,
  output logic        hready_o,
  output logic        hresp_o
);
  localparam int LINE_ADDR_LSB = $clog2(LINE_WORDS) + 2;
  typedef logic [31:LINE_ADDR_LSB] line_index_t;
  assign hready_o = 1'b1;
  assign hresp_o = 1'b0;

`ifndef SYNTHESIS

  // Sparse line-addressable storage:
  // key   = addr[31:LINE_ADDR_LSB]
  // value = one full line (LINE_LENGTH bits).
  logic [LINE_LENGTH-1:0] ram_sparse [line_index_t];

  // Optional preload image buffer (word-based input, then packed per line).
  logic [31:0] boot_word_image [0:BOOT_WORDS-1];

  always_comb begin
    line_index_t rd_line_addr;
    rdata_o = '0;
    rd_line_addr = addr_i[31:LINE_ADDR_LSB];
    if (req_i && !we_i && (ram_sparse.exists(rd_line_addr) != 0))
      rdata_o = ram_sparse[rd_line_addr];
  end

  always @(posedge clk_i) begin
    if (rst_ni && req_i && we_i) begin
      line_index_t wr_line_addr;
      int unsigned wr_lane_idx;

      wr_line_addr = addr_i[31:LINE_ADDR_LSB];
      wr_lane_idx  = int'(addr_i[$clog2(LINE_WORDS)+1:2]);

      if (ram_sparse.exists(wr_line_addr) == 0)
        ram_sparse[wr_line_addr] = '0;
      ram_sparse[wr_line_addr][(wr_lane_idx+1)*32-1 -: 32] = wdata_i[(wr_lane_idx+1)*32-1 -: 32];
    end
  end

  // Optional boot preload. Memory is sparse, so only explicitly loaded words
  // are allocated; all other addresses read as zero.
  initial begin : init_sparse_ram
    int i;
    int j;
    line_index_t line_key;
    int lane_idx;
    for (i = 0; i < BOOT_WORDS; i++) begin
      boot_word_image[i] = 32'h0000_0000;
    end

    if (BOOT_HEX_FILE != "") begin
      $readmemh(BOOT_HEX_FILE, boot_word_image);
      for (i = 0; i < BOOT_WORDS; i++) begin
        line_key = line_index_t'(i / LINE_WORDS);
        lane_idx = i % LINE_WORDS;

        if (ram_sparse.exists(line_key) == 0) begin
          ram_sparse[line_key] = {LINE_LENGTH{1'b0}};
        end

        ram_sparse[line_key][(lane_idx+1)*32-1 -: 32] = boot_word_image[i];
      end

      // Ensure every line that has at least one initialized word exists.
      for (j = 0; j < (BOOT_WORDS + LINE_WORDS - 1) / LINE_WORDS; j++) begin
        line_key = line_index_t'(j);
        if (ram_sparse.exists(line_key) == 0) begin
          ram_sparse[line_key] = {LINE_LENGTH{1'b0}};
        end
      end
    end
  end

`endif
`ifdef SYNTHESIS
  always_comb rdata_o = '0;
`endif
endmodule
