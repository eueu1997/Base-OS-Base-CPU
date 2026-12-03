// RV32I base instruction set:
// R-type: ADD, SUB, SLL, SLT, SLTU, XOR, SRL, SRA, OR, AND.
// I-type: ADDI, SLTI, SLTIU, XORI, ORI, ANDI, SLLI, SRLI, SRAI,
//         LB, LH, LW, LBU, LHU, JALR.
// S-type: SB, SH, SW.
// B-type: BEQ, BNE, BLT, BGE, BLTU, BGEU.
// U-type: LUI, AUIPC.
// J-type: JAL.
// Memory ordering: FENCE, FENCE.I.
// System: ECALL, EBREAK, CSRRW, CSRRS, CSRRC, CSRRWI, CSRRSI, CSRRCI.
//
// The package describes the RV32I encoding formats; it does not imply that
// every listed instruction is implemented by a particular core.

`ifndef RISCV_INSTR_PKG_SV
`define RISCV_INSTR_PKG_SV

`define RISCV_OPCODE_LOAD       7'b0000011
`define RISCV_OPCODE_MISC_MEM   7'b0001111
`define RISCV_OPCODE_OP_IMM     7'b0010011
`define RISCV_OPCODE_AUIPC      7'b0010111
`define RISCV_OPCODE_STORE      7'b0100011
`define RISCV_OPCODE_OP         7'b0110011
`define RISCV_OPCODE_LUI        7'b0110111
`define RISCV_OPCODE_BRANCH     7'b1100011
`define RISCV_OPCODE_JALR       7'b1100111
`define RISCV_OPCODE_JAL        7'b1101111
`define RISCV_OPCODE_SYSTEM     7'b1110011

`define RISCV_FUNCT3_ADD_SUB    3'b000
`define RISCV_FUNCT3_SLL        3'b001
`define RISCV_FUNCT3_SLT        3'b010
`define RISCV_FUNCT3_SLTU       3'b011
`define RISCV_FUNCT3_XOR        3'b100
`define RISCV_FUNCT3_SHIFT_RIGHT 3'b101
`define RISCV_FUNCT3_OR         3'b110
`define RISCV_FUNCT3_AND        3'b111
`define RISCV_FUNCT3_BEQ        3'b000
`define RISCV_FUNCT3_BNE        3'b001
`define RISCV_FUNCT3_BLT        3'b100
`define RISCV_FUNCT3_BGE        3'b101
`define RISCV_FUNCT3_BLTU       3'b110
`define RISCV_FUNCT3_BGEU       3'b111
`define RISCV_FUNCT3_LB         3'b000
`define RISCV_FUNCT3_LH         3'b001
`define RISCV_FUNCT3_LW         3'b010
`define RISCV_FUNCT3_LBU        3'b100
`define RISCV_FUNCT3_LHU        3'b101
`define RISCV_FUNCT3_SB         3'b000
`define RISCV_FUNCT3_SH         3'b001
`define RISCV_FUNCT3_SW         3'b010
`define RISCV_FUNCT3_JALR       3'b000
`define RISCV_FUNCT3_FENCE      3'b000
`define RISCV_FUNCT3_FENCE_I    3'b001
`define RISCV_FUNCT3_CSRRW      3'b001
`define RISCV_FUNCT3_CSRRS      3'b010
`define RISCV_FUNCT3_CSRRC      3'b011
`define RISCV_FUNCT3_CSRRWI     3'b101
`define RISCV_FUNCT3_CSRRSI     3'b110
`define RISCV_FUNCT3_CSRRCI     3'b111
`define RISCV_FUNCT3_ECALL      3'b000
`define RISCV_FUNCT3_EBREAK     3'b000

`define RISCV_FUNCT12_ECALL     12'b000000000000
`define RISCV_FUNCT12_EBREAK    12'b000000000001
`define RISCV_FUNCT7_BASE       7'b0000000
`define RISCV_FUNCT7_SUB_SRA    7'b0100000

package riscv_instr_pkg;
  localparam int RISCV_FIELD_COUNT = 7;
  localparam int RISCV_FIELD_OPCODE = 0;
  localparam int RISCV_FIELD_RD = 1;
  localparam int RISCV_FIELD_FUNCT3 = 2;
  localparam int RISCV_FIELD_RS1 = 3;
  localparam int RISCV_FIELD_RS2 = 4;
  localparam int RISCV_FIELD_FUNCT7 = 5;
  localparam int RISCV_FIELD_IMM = 6;

  // Every entry is zero-extended to 32 bits; IMM is a sign-extended
  // byte displacement/value, except U-type where it is shifted left 12.
  typedef logic [RISCV_FIELD_COUNT-1:0][31:0] riscv_instr_fields_t;

  function automatic logic [31:0] encode_r(
    input logic [6:0] funct7,
    input logic [4:0] rs2,
    input logic [4:0] rs1,
    input logic [2:0] funct3,
    input logic [4:0] rd,
    input logic [6:0] opcode
  );
    encode_r = {funct7, rs2, rs1, funct3, rd, opcode};
  endfunction

  function automatic logic [31:0] encode_i(
    input logic signed [11:0] imm,
    input logic [4:0] rs1,
    input logic [2:0] funct3,
    input logic [4:0] rd,
    input logic [6:0] opcode
  );
    encode_i = {imm[11:0], rs1, funct3, rd, opcode};
  endfunction

  function automatic logic [31:0] encode_s(
    input logic signed [11:0] imm,
    input logic [4:0] rs2,
    input logic [4:0] rs1,
    input logic [2:0] funct3,
    input logic [6:0] opcode
  );
    encode_s = {imm[11:5], rs2, rs1, funct3, imm[4:0], opcode};
  endfunction

  function automatic logic [31:0] encode_b(
    input logic signed [12:0] offset,
    input logic [4:0] rs2,
    input logic [4:0] rs1,
    input logic [2:0] funct3,
    input logic [6:0] opcode
  );
    encode_b = {offset[12], offset[10:5], rs2, rs1, funct3,
                offset[4:1], offset[11], opcode};
  endfunction

  function automatic logic [31:0] encode_u(
    input logic [19:0] imm20,
    input logic [4:0] rd,
    input logic [6:0] opcode
  );
    encode_u = {imm20, rd, opcode};
  endfunction

  function automatic logic [31:0] encode_j(
    input logic signed [20:0] offset,
    input logic [4:0] rd,
    input logic [6:0] opcode
  );
    encode_j = {offset[20], offset[10:1], offset[11], offset[19:12],
                rd, opcode};
  endfunction

  function automatic riscv_instr_fields_t decode_r(input logic [31:0] instr);
    decode_r = '0;
    decode_r[RISCV_FIELD_OPCODE] = {25'b0, instr[6:0]};
    decode_r[RISCV_FIELD_RD] = {27'b0, instr[11:7]};
    decode_r[RISCV_FIELD_FUNCT3] = {29'b0, instr[14:12]};
    decode_r[RISCV_FIELD_RS1] = {27'b0, instr[19:15]};
    decode_r[RISCV_FIELD_RS2] = {27'b0, instr[24:20]};
    decode_r[RISCV_FIELD_FUNCT7] = {25'b0, instr[31:25]};
  endfunction

  function automatic riscv_instr_fields_t decode_i(input logic [31:0] instr);
    decode_i = decode_r(instr);
    decode_i[RISCV_FIELD_IMM] = {{20{instr[31]}}, instr[31:20]};
  endfunction

  function automatic riscv_instr_fields_t decode_s(input logic [31:0] instr);
    decode_s = decode_r(instr);
    decode_s[RISCV_FIELD_IMM] = {{20{instr[31]}}, instr[31:25], instr[11:7]};
  endfunction

  function automatic riscv_instr_fields_t decode_b(input logic [31:0] instr);
    decode_b = decode_r(instr);
    decode_b[RISCV_FIELD_IMM] = {{19{instr[31]}}, instr[31], instr[7],
                                 instr[30:25], instr[11:8], 1'b0};
  endfunction

  function automatic riscv_instr_fields_t decode_u(input logic [31:0] instr);
    decode_u = decode_r(instr);
    decode_u[RISCV_FIELD_IMM] = {instr[31:12], 12'b0};
  endfunction

  function automatic riscv_instr_fields_t decode_j(input logic [31:0] instr);
    decode_j = decode_r(instr);
    decode_j[RISCV_FIELD_IMM] = {{11{instr[31]}}, instr[31], instr[19:12],
                                 instr[20], instr[30:21], 1'b0};
  endfunction
endpackage

`endif
