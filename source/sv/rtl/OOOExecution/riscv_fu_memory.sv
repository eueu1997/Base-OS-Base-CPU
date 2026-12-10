// -----------------------------------------------------------------------------
// Module      : riscv_fu_memory
// File        : riscv_fu_memory.sv
// Author      : Eugenio Ressa
// Date        : 2026-12-10
// Version     : v1.0
//
// Functionality
// - Executes memory operations through the data-cache interface.
// -----------------------------------------------------------------------------
module riscv_fu_memory #(
  parameter int ROB_TAG_WIDTH = 3
) (
  input logic clk_i,
  input logic rst_ni,
  input logic enable_i,
  input logic [31:0] instr_i,
  input logic [31:0] op_a_i,
  input logic [31:0] op_b_i,
  input logic [ROB_TAG_WIDTH-1:0] dest_i,
  output logic [31:0] result_o,
  output logic [ROB_TAG_WIDTH-1:0] dest_o,
  output logic valid_o,
  output logic busy_o,
  output logic load_pending_o,
  output logic [4:0] load_rd_o,
  output logic illegal_instr_o,
  riscv_cache_if.core cache_if
);
  import riscv_instr_pkg::*;

  localparam logic [1:0] WIDTH_BYTE = 2'b00;
  localparam logic [1:0] WIDTH_HALF = 2'b01;
  localparam logic [1:0] WIDTH_WORD = 2'b10;

  riscv_instr_fields_t decoded_i;
  riscv_instr_fields_t decoded_s;
  logic [31:0] address_d;
  logic [31:0] immediate_d;
  logic [1:0] width_d;
  logic sign_ext_d;
  logic store_d;
  logic encoding_valid_d;

  logic busy_q;
  logic req_valid_q;
  logic [ROB_TAG_WIDTH-1:0] dest_q;
  logic [4:0] load_rd_q;
  logic [31:0] address_q;
  logic [1:0] width_q;
  logic sign_ext_q;
  logic store_q;
  logic [31:0] wdata_q;

  assign decoded_i = decode_i(instr_i);
  assign decoded_s = decode_s(instr_i);
  assign dest_o = dest_q;
  assign busy_o = busy_q;
  assign load_pending_o = busy_q && !store_q;
  assign load_rd_o = load_pending_o ? load_rd_q : '0;
  assign valid_o = busy_q && !req_valid_q && cache_if.resp_valid;
  assign result_o = valid_o ? cache_if.resp_rdata : '0;
  assign illegal_instr_o = enable_i && !encoding_valid_d;

  always_comb begin
    address_d = '0;
    immediate_d = '0;
    width_d = WIDTH_WORD;
    sign_ext_d = 1'b0;
    store_d = 1'b0;
    encoding_valid_d = 1'b0;

    if (decoded_i[RISCV_FIELD_OPCODE][6:0] == `RISCV_OPCODE_LOAD) begin
      immediate_d = decoded_i[RISCV_FIELD_IMM];
      case (decoded_i[RISCV_FIELD_FUNCT3][2:0])
        `RISCV_FUNCT3_LB: begin width_d = WIDTH_BYTE; sign_ext_d = 1'b1; encoding_valid_d = 1'b1; end
        `RISCV_FUNCT3_LH: begin width_d = WIDTH_HALF; sign_ext_d = 1'b1; encoding_valid_d = 1'b1; end
        `RISCV_FUNCT3_LW: begin width_d = WIDTH_WORD; encoding_valid_d = 1'b1; end
        `RISCV_FUNCT3_LBU: begin width_d = WIDTH_BYTE; encoding_valid_d = 1'b1; end
        `RISCV_FUNCT3_LHU: begin width_d = WIDTH_HALF; encoding_valid_d = 1'b1; end
        default: begin end
      endcase
    end else if (decoded_s[RISCV_FIELD_OPCODE][6:0] == `RISCV_OPCODE_STORE) begin
      immediate_d = decoded_s[RISCV_FIELD_IMM];
      store_d = 1'b1;
      case (decoded_s[RISCV_FIELD_FUNCT3][2:0])
        `RISCV_FUNCT3_SB: begin width_d = WIDTH_BYTE; encoding_valid_d = 1'b1; end
        `RISCV_FUNCT3_SH: begin width_d = WIDTH_HALF; encoding_valid_d = 1'b1; end
        `RISCV_FUNCT3_SW: begin width_d = WIDTH_WORD; encoding_valid_d = 1'b1; end
        default: begin end
      endcase
    end
    address_d = op_a_i + immediate_d;
  end

  assign cache_if.req_valid = req_valid_q;
  assign cache_if.req_addr = address_q;
  assign cache_if.req_write = store_q;
  assign cache_if.req_width = width_q;
  assign cache_if.req_sign_ext = sign_ext_q;
  assign cache_if.req_wdata = wdata_q;
  assign cache_if.resp_ready = busy_q && !req_valid_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      busy_q <= 1'b0;
      req_valid_q <= 1'b0;
      dest_q <= '0;
      load_rd_q <= '0;
      address_q <= '0;
      width_q <= WIDTH_WORD;
      sign_ext_q <= 1'b0;
      store_q <= 1'b0;
      wdata_q <= '0;
    end else begin
      if (!busy_q && enable_i && encoding_valid_d) begin
        busy_q <= 1'b1;
        req_valid_q <= 1'b1;
        dest_q <= dest_i;
        load_rd_q <= instr_i[11:7];
        address_q <= address_d;
        width_q <= width_d;
        sign_ext_q <= sign_ext_d;
        store_q <= store_d;
        wdata_q <= op_b_i;
      end else if (req_valid_q && cache_if.req_ready) begin
        req_valid_q <= 1'b0;
      end else if (valid_o) begin
        busy_q <= 1'b0;
      end
    end
  end
endmodule
