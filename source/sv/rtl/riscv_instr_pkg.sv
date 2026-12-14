// -----------------------------------------------------------------------------
// Package     : riscv_instr_pkg
// File        : riscv_instr_pkg.sv
// Author      : Eugenio Ressa
// Date        : 2026-12-10
// Version     : v1.0
//
// Functionality
// - Defines instruction encodings, fields, and decode helpers for the processor.
// -----------------------------------------------------------------------------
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
//
// RV32I Instruction Structure (32-bit)
// - opcode : instr[6:0]   -> major instruction class
// - rd     : instr[11:7]  -> destination register
// - funct3 : instr[14:12] -> sub-operation selector
// - rs1    : instr[19:15] -> source register 1
// - rs2    : instr[24:20] -> source register 2 (R-type)
// - funct7 : instr[31:25] -> extended sub-operation selector (R-type)
// - imm    : immediate field encoding depends on instruction type
//
// Instruction Types Used in This Module
// - I-type: ALU-immediate operations (example: ADDI)
// - R-type: ALU register-register operations (examples: ADD, SUB)
// - U-type: upper-immediate operations (example: LUI)
//
// Legacy In-Order Execution Decode Reference (not OOO implementation status)
// Format:
// INSTR   | Description                             | opcode | funct3 | funct7/funct12 | Status
//
// R-type integer ALU
// - ADD   | rd = rs1 + rs2                          | 0110011 | 000 | 0000000 | implemented
// - SUB   | rd = rs1 - rs2                          | 0110011 | 000 | 0100000 | implemented
// - SLL   | rd = rs1 << rs2[4:0]                    | 0110011 | 001 | 0000000 | implemented
// - SLT   | rd = (rs1 < rs2) signed                 | 0110011 | 010 | 0000000 | implemented
// - SLTU  | rd = (rs1 < rs2) unsigned               | 0110011 | 011 | 0000000 | implemented
// - XOR   | rd = rs1 ^ rs2                          | 0110011 | 100 | 0000000 | implemented
// - SRL   | rd = rs1 >> rs2[4:0] logical            | 0110011 | 101 | 0000000 | implemented
// - SRA   | rd = rs1 >>> rs2[4:0] arithmetic        | 0110011 | 101 | 0100000 | implemented
// - OR    | rd = rs1 | rs2                          | 0110011 | 110 | 0000000 | implemented
// - AND   | rd = rs1 & rs2                          | 0110011 | 111 | 0000000 | implemented
//
// I-type integer ALU
// - ADDI  | rd = rs1 + imm                          | 0010011 | 000 | n/a     | implemented
// - SLTI  | rd = (rs1 < imm) signed                 | 0010011 | 010 | n/a     | implemented
// - SLTIU | rd = (rs1 < imm) unsigned               | 0010011 | 011 | n/a     | implemented
// - XORI  | rd = rs1 ^ imm                          | 0010011 | 100 | n/a     | implemented
// - ORI   | rd = rs1 | imm                          | 0010011 | 110 | n/a     | implemented
// - ANDI  | rd = rs1 & imm                          | 0010011 | 111 | n/a     | implemented
// - SLLI  | rd = rs1 << shamt                       | 0010011 | 001 | 0000000 | implemented
// - SRLI  | rd = rs1 >> shamt logical               | 0010011 | 101 | 0000000 | implemented
// - SRAI  | rd = rs1 >>> shamt arithmetic           | 0010011 | 101 | 0100000 | implemented
//
// U/J/B-type control and PC-relative
// - LUI   | rd = imm20 << 12                        | 0110111 | n/a | n/a     | implemented
// - AUIPC | rd = pc + (imm20 << 12)                 | 0010111 | n/a | n/a     | implemented
// - JAL   | rd = pc+4; pc = pc + offset             | 1101111 | n/a | n/a     | implemented
// - JALR  | rd = pc+4; pc = (rs1 + imm) & ~1        | 1100111 | 000 | n/a     | implemented
// - BEQ   | if (rs1 == rs2) branch                  | 1100011 | 000 | n/a     | implemented
// - BNE   | if (rs1 != rs2) branch                  | 1100011 | 001 | n/a     | implemented
// - BLT   | if (rs1 < rs2) signed branch            | 1100011 | 100 | n/a     | implemented
// - BGE   | if (rs1 >= rs2) signed branch           | 1100011 | 101 | n/a     | implemented
// - BLTU  | if (rs1 < rs2) unsigned branch          | 1100011 | 110 | n/a     | implemented
// - BGEU  | if (rs1 >= rs2) unsigned branch         | 1100011 | 111 | n/a     | implemented
//
// Load/store
// - LB    | load byte, sign-extend                  | 0000011 | 000 | n/a     | implemented
// - LH    | load halfword, sign-extend              | 0000011 | 001 | n/a     | implemented
// - LW    | load word                               | 0000011 | 010 | n/a     | implemented
// - LBU   | load byte, zero-extend                  | 0000011 | 100 | n/a     | implemented
// - LHU   | load halfword, zero-extend              | 0000011 | 101 | n/a     | implemented
// - SB    | store byte                              | 0100011 | 000 | n/a     | implemented
// - SH    | store halfword                          | 0100011 | 001 | n/a     | implemented
// - SW    | store word                              | 0100011 | 010 | n/a     | implemented
//
// System/CSR/fence
// - ECALL | environment call trap                   | 1110011 | 000 | 000000000000 | planned
// - EBREAK| breakpoint trap                         | 1110011 | 000 | 000000000001 | planned
// - CSRRW | CSR read/write                          | 1110011 | 001 | CSR      | planned
// - CSRRS | CSR read/set                            | 1110011 | 010 | CSR      | planned
// - CSRRC | CSR read/clear                          | 1110011 | 011 | CSR      | planned
// - CSRRWI| CSR immediate write                     | 1110011 | 101 | CSR      | planned
// - CSRRSI| CSR immediate set                       | 1110011 | 110 | CSR      | planned
// - CSRRCI| CSR immediate clear                     | 1110011 | 111 | CSR      | planned
// - FENCE | memory ordering barrier                 | 0001111 | 000 | pred/succ| planned
// - FENCE.I| instruction fetch barrier              | 0001111 | 001 | immediate| planned
//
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

`define RISCV_FUNCT12_ECALL     12'b000000000000
`define RISCV_FUNCT12_EBREAK    12'b000000000001
`define RISCV_FUNCT7_BASE       7'b0000000
`define RISCV_FUNCT7_SUB_SRA    7'b0100000

package riscv_instr_pkg;
  typedef enum logic [1:0] {
    RISCV_INSTR_CLASS_NONE,
    RISCV_INSTR_CLASS_REGISTER,
    RISCV_INSTR_CLASS_CONTROL,
    RISCV_INSTR_CLASS_STORE
  } riscv_instr_class_t;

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
