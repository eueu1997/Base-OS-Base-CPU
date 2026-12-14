// Module      : riscv_fu_jump
// File        : riscv_fu_jump.sv
// Author      : Eugenio Ressa
// Date        : 2026-09-25
// Version     : v1.1
// Functionality: Combinational JAL/JALR model returning PC+4 and redirect target.
module riscv_fu_jump #(
  parameter int ROB_TAG_WIDTH = 3
)(
  input logic enable_i,
  input logic [31:0] instr_i,
  input logic [31:0] pc_i,
  input logic [31:0] op_a_i,
  input logic [31:0] op_b_i,
  input logic [ROB_TAG_WIDTH-1:0] dest_i,
  output logic [31:0] result_o,
  output logic [31:0] target_o,
  output logic [ROB_TAG_WIDTH-1:0] dest_o,
  output logic valid_o,
  output logic illegal_instr_o
);
  import riscv_instr_pkg::*;

  assign dest_o = dest_i;
  riscv_instr_fields_t decoded_i_s;
  riscv_instr_fields_t decoded_j_s;

  always_comb begin
    decoded_i_s = decode_i(instr_i);
    decoded_j_s = decode_j(instr_i);
    result_o = '0;
    target_o = '0;
    valid_o = 1'b0;
    illegal_instr_o = 1'b0;
    if (enable_i) begin
      case (decoded_i_s[RISCV_FIELD_OPCODE][6:0])
        `RISCV_OPCODE_JAL: begin
          valid_o = 1'b1;
          result_o = pc_i + 32'd4;
          target_o = pc_i + decoded_j_s[RISCV_FIELD_IMM];
        end
        `RISCV_OPCODE_JALR: begin
          if (decoded_i_s[RISCV_FIELD_FUNCT3][2:0] == `RISCV_FUNCT3_JALR) begin
            valid_o = 1'b1;
            result_o = pc_i + 32'd4;
            target_o = (op_a_i + decoded_i_s[RISCV_FIELD_IMM]) & 32'hfffffffe;
          end else
            illegal_instr_o = 1'b1;
        end
        default: illegal_instr_o = 1'b1;
      endcase

    end
  end
endmodule