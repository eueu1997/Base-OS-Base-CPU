// -----------------------------------------------------------------------------
// Module      : riscv_wb_stage
// File        : riscv_wb_stage.sv
// Author      : Eugenio Ressa
// Date        : 2026-06-12
// Version     : v1.0
//
// Functionality
// - Implements the Write-Back (WB) stage for the RISC-V core.
// - Converts pipeline WB control/data into register-file write interface signals.
// - Blocks writes to x0 to preserve architectural zero-register behavior.
// - Bridges in-order memory requests to the shared data-cache interface.
// - Handles load result writeback by muxing between ALU and load data.
// - Exposes mem_stall_o so the rest of the pipeline (ID/EX, IF) can freeze while a
//   multi-cycle memory access is in flight.
//
// Integration Notes
// - WB outputs are sampled in stage-local registers before driving regfile.
// - Data cache read data is used as source for load writeback.
// - The shared memory subsystem owns the cache controller and AHB path.
// -----
// -----------------------------------------------------------------------------
module riscv_wb_stage #(
  parameter int LINE_WORDS  = 8,
  parameter int LINE_LENGTH = 2**LINE_WORDS
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  // ALU writeback from ID/EX stage.
  input  logic [4:0]  wb_rd_i,
  input  logic [31:0] wb_data_i,
  input  logic        wb_we_i,

  // Memory access signals from ID/EX stage.
  input  logic        mem_req_i,
  input  logic [31:0] mem_addr_i,
  input  logic        mem_we_i,
  input  logic [1:0]  mem_width_i,
  input  logic        mem_sign_ext_i,
  input  logic [31:0] mem_wdata_i,
  input  logic        load_valid_i,
  input  logic [4:0]  load_rd_i,

  output logic        rf_we_o,
  output logic [4:0]  rf_waddr_o,
  output logic [31:0] rf_wdata_o,

  // Stalls the pipeline (ID/EX output registers and, through it, IF) while the
  // data cache controller is servicing a multi-cycle access.
  output logic        mem_stall_o,

  riscv_cache_if.core cache_if
);
  logic cache_req_accepted_q;
  logic cache_req_cooldown_q;

  assign cache_if.req_addr     = mem_addr_i;
  assign cache_if.req_write    = mem_we_i;
  assign cache_if.req_width    = mem_width_i;
  assign cache_if.req_sign_ext = mem_sign_ext_i;
  assign cache_if.req_wdata    = mem_wdata_i;
  assign cache_if.resp_ready   = 1'b1;
  assign cache_if.req_valid = mem_req_i && !cache_req_accepted_q && !cache_req_cooldown_q;
  
  assign mem_stall_o           = cache_if.stall;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      cache_req_accepted_q <= 1'b0;
      cache_req_cooldown_q <= 1'b0;
    end else begin
      if (cache_if.req_valid && cache_if.req_ready)
        cache_req_accepted_q <= 1'b1;
      if (cache_if.resp_valid && cache_if.resp_ready) begin
        cache_req_accepted_q <= 1'b0;
        cache_req_cooldown_q <= 1'b1;
      end else if (cache_req_cooldown_q) begin
        cache_req_cooldown_q <= 1'b0;
      end
    end
  end

  // Combinational WB mux results before output registers.
  logic        rf_we_d;
  logic [4:0]  rf_waddr_d;
  logic [31:0] rf_wdata_d;

  // The cache itself is instantiated by the shared memory subsystem.

  // Convert pipeline writeback info into register-file write controls.
  // Mux between ALU result and the accepted cache load response.
  always_comb begin
    // Select writeback data: load data if load_valid_i, else ALU data.
    logic [31:0] wb_data_mux;
    logic [4:0]  wb_rd_mux;
    logic        wb_we_mux;

    if (load_valid_i & cache_if.resp_valid) begin
      // Load result: write load_rd_i with the cache response.
      wb_data_mux = cache_if.resp_rdata;
      wb_rd_mux   = load_rd_i;
      wb_we_mux   = 1'b1;  // Load always writes to rd (unless rd=x0).
    end else begin
      // ALU result: use wb_data_i, wb_rd_i, wb_we_i as-is.
      // Note: wb_we_i is already 0 for load/store instructions (see
      // riscv_id_ex_stage), so this branch never spuriously writes the regfile
      // while a memory access is still stalling (mem_stall_o asserted).
      wb_data_mux = wb_data_i;
      wb_rd_mux   = wb_rd_i;
      wb_we_mux   = wb_we_i;
    end

    // x0 is hardwired to zero and must never be written.
    rf_we_d    = wb_we_mux & (wb_rd_mux != 5'd0);
    rf_waddr_d = wb_rd_mux;
    rf_wdata_d = wb_data_mux;
  end

  // Capture the response-cycle write enable for the register file to sample
  // on the following edge.
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      rf_we_o    <= 1'b0;
      rf_waddr_o <= 5'd0;
      rf_wdata_o <= 32'h0000_0000;
    end else begin
      rf_we_o    <= rf_we_d;
      rf_waddr_o <= rf_waddr_d;
      rf_wdata_o <= rf_wdata_d;
    end
  end

endmodule
