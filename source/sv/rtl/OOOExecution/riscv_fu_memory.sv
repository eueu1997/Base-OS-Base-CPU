// Module      : riscv_fu_memory
// Functionality: Byte-addressable RV32I memory model for OOO load/store tests.
module riscv_fu_memory #(
  parameter int ROB_TAG_WIDTH = 3,
  parameter int MEMORY_BYTES = 4096,
  parameter logic [31:0] MEMORY_BASE_ADDR = 32'h0000_0000
)(
  input logic clk_i,
  input logic enable_i,
  input logic [31:0] instr_i,
  input logic [31:0] pc_i,
  input logic [31:0] op_a_i,
  input logic [31:0] op_b_i,
  input logic [ROB_TAG_WIDTH-1:0] dest_i,
  output logic [31:0] result_o,
  output logic [ROB_TAG_WIDTH-1:0] dest_o,
  output logic valid_o,
  output logic [31:0] addr_o,
  output logic store_o,
  output logic [1:0] width_o,
  output logic sign_ext_o,
  output logic [31:0] wdata_o,
  output logic illegal_instr_o
);
  import riscv_instr_pkg::*;

  localparam longint unsigned MEMORY_BYTES_EXT = 64'(MEMORY_BYTES);

  logic [7:0] memory [0:MEMORY_BYTES-1];
  logic [31:0] address_s;
  logic [31:0] immediate_s;
  logic [31:0] load_data_s;
  logic [1:0] width_s;
  logic sign_ext_s;
  logic is_store_s;
  logic encoding_valid_s;
  logic address_valid_s;
  longint unsigned offset_s;
  integer access_bytes_s;
  riscv_instr_fields_t decoded_i_s;
  riscv_instr_fields_t decoded_s_s;

  assign dest_o = dest_i;

  initial begin
    for (int byte_index = 0; byte_index < MEMORY_BYTES; byte_index++)
      memory[byte_index] = '0;
  end

  always_comb begin
    decoded_i_s = decode_i(instr_i);
    decoded_s_s = decode_s(instr_i);
    address_s = '0;
    immediate_s = '0;
    load_data_s = '0;
    width_s = 2'b10;
    sign_ext_s = 1'b0;
    is_store_s = 1'b0;
    encoding_valid_s = 1'b0;
    address_valid_s = 1'b0;
    offset_s = 0;
    access_bytes_s = 4;

    if (decoded_i_s[RISCV_FIELD_OPCODE][6:0] == `RISCV_OPCODE_LOAD) begin
      immediate_s = decoded_i_s[RISCV_FIELD_IMM];
      case (decoded_i_s[RISCV_FIELD_FUNCT3][2:0])
        `RISCV_FUNCT3_LB: begin width_s = 2'b00; sign_ext_s = 1'b1; encoding_valid_s = 1'b1; end
        `RISCV_FUNCT3_LH: begin width_s = 2'b01; sign_ext_s = 1'b1; encoding_valid_s = 1'b1; end
        `RISCV_FUNCT3_LW: begin width_s = 2'b10; encoding_valid_s = 1'b1; end
        `RISCV_FUNCT3_LBU: begin width_s = 2'b00; encoding_valid_s = 1'b1; end
        `RISCV_FUNCT3_LHU: begin width_s = 2'b01; encoding_valid_s = 1'b1; end
        default: begin end
      endcase
    end else if (decoded_s_s[RISCV_FIELD_OPCODE][6:0] == `RISCV_OPCODE_STORE) begin
      immediate_s = decoded_s_s[RISCV_FIELD_IMM];
      is_store_s = 1'b1;
      case (decoded_s_s[RISCV_FIELD_FUNCT3][2:0])
        `RISCV_FUNCT3_SB: begin width_s = 2'b00; encoding_valid_s = 1'b1; end
        `RISCV_FUNCT3_SH: begin width_s = 2'b01; encoding_valid_s = 1'b1; end
        `RISCV_FUNCT3_SW: begin width_s = 2'b10; encoding_valid_s = 1'b1; end
        default: begin end
      endcase
    end

    case (width_s)
      2'b00: access_bytes_s = 1;
      2'b01: access_bytes_s = 2;
      default: access_bytes_s = 4;
    endcase

    address_s = op_a_i + immediate_s;
    offset_s = {32'b0, address_s} - {32'b0, MEMORY_BASE_ADDR};
    address_valid_s = (offset_s + 64'(access_bytes_s)) <= MEMORY_BYTES_EXT;

    if (encoding_valid_s && address_valid_s) begin
      for (int byte_index = 0; byte_index < 4; byte_index++) begin
        if (byte_index < access_bytes_s)
          load_data_s[byte_index*8 +: 8] = memory[int'(offset_s) + byte_index];
      end
    end

    result_o = '0;
    valid_o = enable_i && encoding_valid_s && address_valid_s;
    addr_o = enable_i ? address_s : '0;
    store_o = valid_o && is_store_s;
    width_o = enable_i ? width_s : '0;
    sign_ext_o = enable_i && !is_store_s && sign_ext_s;
    wdata_o = store_o ? op_b_i : '0;
    illegal_instr_o = enable_i && (!encoding_valid_s || !address_valid_s);

    if (valid_o && !is_store_s) begin
      case (width_s)
        2'b00: result_o = sign_ext_s
          ? {{24{load_data_s[7]}}, load_data_s[7:0]}
          : {24'b0, load_data_s[7:0]};
        2'b01: result_o = sign_ext_s
          ? {{16{load_data_s[15]}}, load_data_s[15:0]}
          : {16'b0, load_data_s[15:0]};
        default: result_o = load_data_s;
      endcase
    end
  end

  always @(posedge clk_i) begin
    if (store_o) begin
      for (int byte_index = 0; byte_index < 4; byte_index++) begin
        if (byte_index < access_bytes_s)
          memory[int'(offset_s) + byte_index] <= op_b_i[byte_index*8 +: 8];
      end
    end
  end

endmodule
