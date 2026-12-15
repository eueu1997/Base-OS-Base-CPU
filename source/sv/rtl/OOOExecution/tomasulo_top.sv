// Module      : tomasulo_top
// File        : tomasulo_top.sv
// Author      : Eugenio Ressa
// Date        : 2026-09-24
// Version     : v1.0
// Functionality: Connects ROB/RF/RS and dispatches RV32I instructions by FU class.
// RS mapping  : 0=ADD/ADDI/LUI/AUIPC, 1=SUB, 2=shifts, 3=bitwise,
//               4=SLT/SLTU/SLTI/SLTIU, 5=branches, 6=JAL/JALR, 7=loads/stores.
//               Unsupported encodings assert illegal_instr_o with no RS load.
module tomasulo_top # (
  parameter int FUNC_UNIT_N = 8,
  parameter int ROB_SIZE = 8,
  parameter int RS_SIZE = 4
)
(
  input logic clk_i,
  input logic rst_i,
  input logic [31:0]                      instr_i,
  input logic [31:0]                      pc_i,
  input logic                              issue_valid_i,
  output logic                             issue_ready_o,
  input logic [FUNC_UNIT_N-1:0]            fu_ready_i,
  // Output to functional units
  output logic [FUNC_UNIT_N - 1:0] [31:0] source_value1_to_fu_o,
  output logic [FUNC_UNIT_N - 1:0] [31:0] source_value2_to_fu_o,
  output logic [FUNC_UNIT_N - 1:0] [$clog2(ROB_SIZE)-1:0] destination_o, // ROB position of destination register 
  output logic [FUNC_UNIT_N - 1:0]        fu_en_o,                       // Enable of FU's
  output logic [FUNC_UNIT_N - 1:0]        rs_accept_o,                   // UNUSED
  output logic [FUNC_UNIT_N - 1:0] [31:0] instr_o,                       // Instruction to FU's
  output logic [FUNC_UNIT_N - 1:0] [31:0] pc_o,                          // PC to FU's
  output logic                            commit_valid_o,                // UNUSED
  output logic [4:0]                      commit_rd_o,                   // UNUSED
  output logic [31:0]                     commit_value_o,                // UNUSED
  output logic                            illegal_instr_o,
  // Output for PC redirect
  output logic                            pc_redirect_valid_o,
  output logic [31:0]                     pc_redirect_addr_o,
  // Input results from functional units
  input logic [FUNC_UNIT_N - 1:0] [31:0]  result_value_i,
  input logic [FUNC_UNIT_N - 1:0] [$clog2(ROB_SIZE)-1:0] result_dest_i,  // ROB position of destination register
  input logic [FUNC_UNIT_N - 1:0]         result_en_i,
  input logic                             branch_taken_i,
  input logic [31:0]                      jump_target_i

);

  import riscv_instr_pkg::*;

  logic [$clog2(ROB_SIZE)-1 : 0]  rob_pos_issued_inst_s;
  logic [$clog2(ROB_SIZE)-1 : 0]  rob_head_s;
  logic                           rob_head_valid_s;
  logic [4:0]                     rdest_commit_s;
  logic [31:0]                    rvalue_commit_s;
  logic [31:0]                    pc_target_commit_s;
  logic [$clog2(ROB_SIZE)-1 : 0]  rob_pos_commit_s;
  logic                           ren_commit_s;
  logic                           rd_write_commit_s;
  logic [31:0]                    rsource1_value_s;
  logic [31:0]                    rsource2_value_s;
  logic [$clog2(ROB_SIZE)-1:0]    rsource1_rob_s;
  logic [$clog2(ROB_SIZE)-1:0]    rsource2_rob_s;
  logic                           rsource1_en_s;
  logic                           rsource2_en_s;
  // Signal for decode
  localparam int RS_ADD = 0;
  localparam int RS_SUB = 1;
  localparam int RS_SHIFT = 2;
  localparam int RS_BITWISE = 3;
  localparam int RS_COMPARE = 4;
  localparam int RS_BRANCH = 5;
  localparam int RS_JUMP = 6;
  localparam int RS_MEMORY = 7;

  logic [FUNC_UNIT_N-1:0] instr_load_s;
  logic [FUNC_UNIT_N-1:0] instr_select_s;
  logic [FUNC_UNIT_N-1:0] fu_en_s;
  logic rob_issue_ready_s;
  logic issue_fire_s;
  logic decode_illegal_s;
  logic uses_rs1_s;
  logic uses_rs2_s;
  logic rd_write_s;
  riscv_instr_class_t instr_class_s;
  riscv_instr_class_t instr_class_commit_s;
  logic [6:0] opcode;
  logic [2:0] funct3;
  logic [6:0] funct7;
  logic [4:0] rd_s;
  logic [4:0] rs1_s;
  logic [4:0] rs2_s;
  riscv_instr_fields_t decoded_r_s;
  logic rst_rat_s;
  logic rst_rs_s;

  assign commit_valid_o = ren_commit_s;
  assign commit_rd_o = rdest_commit_s;
  assign commit_value_o = rvalue_commit_s;

  // Instruction decoding
  assign decoded_r_s = decode_r(instr_i);

  assign rd_s = decoded_r_s[RISCV_FIELD_RD][4:0];
  assign rs1_s = decoded_r_s[RISCV_FIELD_RS1][4:0];
  assign rs2_s = decoded_r_s[RISCV_FIELD_RS2][4:0];

  assign opcode = decoded_r_s[RISCV_FIELD_OPCODE][6:0];
  assign funct3 = decoded_r_s[RISCV_FIELD_FUNCT3][2:0];
  assign funct7 = decoded_r_s[RISCV_FIELD_FUNCT7][6:0];
  tomasulo_ROB #
  (
    .ROB_SIZE(ROB_SIZE),
    .FUNC_UNIT_N(FUNC_UNIT_N),
    .FU_BRANCH(RS_BRANCH),
    .FU_JUMP(RS_JUMP)
  )
  rob_i
  (
    .clk_i(clk_i),
    .rst_i(rst_i),
    .reg_dest_i(rd_s),
    .instr_i(instr_i),
    .issue_valid_i(issue_fire_s),
    .rd_write_i(rd_write_s),
    .instr_class_i(instr_class_s),
    .branch_taken_i(branch_taken_i),
    .jump_target_i(jump_target_i),
    .rob_pos_o(rob_pos_issued_inst_s),
    .issue_ready_o(rob_issue_ready_s),
    .head_pos_o(rob_head_s),
    .head_valid_o(rob_head_valid_s),
    .rdest_commit_o(rdest_commit_s),
    .rvalue_commit_o(rvalue_commit_s),
    .pc_target_commit_o(pc_target_commit_s),
    .rob_pos_commit_o(rob_pos_commit_s),
    .ren_commit_o(ren_commit_s),
    .rd_write_commit_o(rd_write_commit_s),
    .instr_class_o(instr_class_commit_s),
    .rst_rat_o(rst_rat_s),
    .rst_rs_o(rst_rs_s),
    .rdest_i(result_dest_i),
    .rvalue_i(result_value_i),
    .ren_i(result_en_i)

  );

  // Output of new PC of branch/jump instructions
  assign pc_redirect_valid_o = rst_i && (instr_class_commit_s == RISCV_INSTR_CLASS_CONTROL) && ren_commit_s;
  assign pc_redirect_addr_o = pc_target_commit_s;

  tomasulo_RF #
(
  .ROB_SIZE(ROB_SIZE)
) rf_i (
  .clk_i(clk_i),
  .rst_ni(rst_i),
  .rsource1_issue_i(rs1_s),
  .rsource2_issue_i(rs2_s),
  .rdest_issue_i(rd_s),
  .we_issue_i(issue_fire_s && rd_write_s),
  .rob_inst_issue_i(rob_pos_issued_inst_s),
  .rdest_commit_i(rdest_commit_s),
  .value_commit_i(rvalue_commit_s),
  .rob_inst_commit_i(rob_pos_commit_s),
  .we_commit_i(rd_write_commit_s),
  .rst_rat_i(rst_rat_s),
  .rsource1_value_o(rsource1_value_s),
  .rsource2_value_o(rsource2_value_s),
  .rsource1_rob_o(rsource1_rob_s),
  .rsource2_rob_o(rsource2_rob_s),
  .rsource1_en_o(rsource1_en_s),
  .rsource2_en_o(rsource2_en_s)
);

generate
  for(genvar rs_index = 0; rs_index < FUNC_UNIT_N; rs_index++)begin : gen_rs
    logic full_rs_s;
    assign rs_accept_o[rs_index] = !full_rs_s;

    tomasulo_RS_top #(
      .ROB_SIZE(ROB_SIZE),
      .FUNC_UNIT_N(FUNC_UNIT_N),
      .RS_SIZE(RS_SIZE),
      .ORDERED_BY_ROB(rs_index == RS_MEMORY)
    ) rs_i (
    .clk_i(clk_i),
    .rst_ni(rst_i),
    .register_value1_i(rsource1_value_s),
    .register_value2_i(rsource2_value_s),
    .register1_avail_i(rsource1_en_s || !uses_rs1_s),
    .register2_avail_i(rsource2_en_s || !uses_rs2_s),
    .rob_value1_s(rsource1_rob_s),
    .rob_value2_s(rsource2_rob_s),
    .instr_load_i(instr_load_s[rs_index]),
    .rob_dest_i(rob_pos_issued_inst_s),
    .instr_i(instr_i),
    .pc_i(pc_i),
    .instr_o(instr_o[rs_index]),
    .pc_o(pc_o[rs_index]),

    .fu_dest_i(result_dest_i),
    .fu_value_i(result_value_i),
    .fu_valid_i(result_en_i),
    .rdest_commit_i(rdest_commit_s),
    .rvalue_commit_i(rvalue_commit_s),
    .rob_pos_commit_i(rob_pos_commit_s),
    .ren_commit_i(rd_write_commit_s),
    .rst_rs_i(rst_rs_s),
    .rob_head_i(rob_head_s),
    .rob_head_valid_i(rob_head_valid_s),
    .full_rs_o(full_rs_s),
    .empty_rs_o(),
    .fu_en_i(fu_ready_i[rs_index] && !rst_rs_s),

    .fu_exe_en_o(fu_en_s[rs_index]),
    .rs1_o(source_value1_to_fu_o[rs_index]),
    .rs2_o(source_value2_to_fu_o[rs_index]),
    .rd_o(destination_o[rs_index])
    );
  end
endgenerate
  // Suppress dispatch throughout the redirect-commit cycle.
  assign fu_en_o = !rst_rs_s ? fu_en_s : '0;
  assign issue_ready_o = rob_issue_ready_s && !pc_redirect_valid_o &&
                         (decode_illegal_s || (|(instr_select_s & rs_accept_o)));
  assign illegal_instr_o = issue_valid_i && decode_illegal_s;
  assign issue_fire_s = issue_valid_i && issue_ready_o && !decode_illegal_s;
  assign instr_load_s = instr_select_s & {FUNC_UNIT_N{issue_fire_s}};
  assign uses_rs1_s = (opcode == `RISCV_OPCODE_OP) ||
                      (opcode == `RISCV_OPCODE_OP_IMM) ||
                      (opcode == `RISCV_OPCODE_LOAD) ||
                      (opcode == `RISCV_OPCODE_STORE) ||
                      (opcode == `RISCV_OPCODE_BRANCH) ||
                      (opcode == `RISCV_OPCODE_JALR);
  assign uses_rs2_s = (opcode == `RISCV_OPCODE_OP) ||
                      (opcode == `RISCV_OPCODE_STORE) ||
                      (opcode == `RISCV_OPCODE_BRANCH);

  always_comb begin
    instr_select_s = '0;
    decode_illegal_s = 1'b0;
    instr_class_s = RISCV_INSTR_CLASS_NONE;
    rd_write_s = 1'b0;

    unique case (opcode)
      `RISCV_OPCODE_OP: begin
        unique case ({funct7, funct3})
          {`RISCV_FUNCT7_BASE, `RISCV_FUNCT3_ADD_SUB}: instr_select_s[RS_ADD] = 1'b1;
          {`RISCV_FUNCT7_SUB_SRA, `RISCV_FUNCT3_ADD_SUB}: instr_select_s[RS_SUB] = 1'b1;
          {`RISCV_FUNCT7_BASE, `RISCV_FUNCT3_SLL},
          {`RISCV_FUNCT7_BASE, `RISCV_FUNCT3_SHIFT_RIGHT},
          {`RISCV_FUNCT7_SUB_SRA, `RISCV_FUNCT3_SHIFT_RIGHT}: instr_select_s[RS_SHIFT] = 1'b1;
          {`RISCV_FUNCT7_BASE, `RISCV_FUNCT3_XOR},
          {`RISCV_FUNCT7_BASE, `RISCV_FUNCT3_OR},
          {`RISCV_FUNCT7_BASE, `RISCV_FUNCT3_AND}: instr_select_s[RS_BITWISE] = 1'b1;
          {`RISCV_FUNCT7_BASE, `RISCV_FUNCT3_SLT},
          {`RISCV_FUNCT7_BASE, `RISCV_FUNCT3_SLTU}: instr_select_s[RS_COMPARE] = 1'b1;
          default: decode_illegal_s = 1'b1;
        endcase

      end

      `RISCV_OPCODE_OP_IMM: begin
        unique case (funct3)
          `RISCV_FUNCT3_ADD_SUB: instr_select_s[RS_ADD] = 1'b1;
          `RISCV_FUNCT3_SLT,
          `RISCV_FUNCT3_SLTU: instr_select_s[RS_COMPARE] = 1'b1;
          `RISCV_FUNCT3_XOR,
          `RISCV_FUNCT3_OR,
          `RISCV_FUNCT3_AND: instr_select_s[RS_BITWISE] = 1'b1;
          `RISCV_FUNCT3_SLL: begin
            if (funct7 == `RISCV_FUNCT7_BASE)
              instr_select_s[RS_SHIFT] = 1'b1;
            else
              decode_illegal_s = 1'b1;
          end
          `RISCV_FUNCT3_SHIFT_RIGHT: begin
            if ((funct7 == `RISCV_FUNCT7_BASE) || (funct7 == `RISCV_FUNCT7_SUB_SRA))
              instr_select_s[RS_SHIFT] = 1'b1;
            else
              decode_illegal_s = 1'b1;
          end
          default: decode_illegal_s = 1'b1;
        endcase

      end

      `RISCV_OPCODE_LUI,
      `RISCV_OPCODE_AUIPC: instr_select_s[RS_ADD] = 1'b1;

      `RISCV_OPCODE_BRANCH: begin
        unique case (funct3)
          `RISCV_FUNCT3_BEQ, `RISCV_FUNCT3_BNE,
          `RISCV_FUNCT3_BLT, `RISCV_FUNCT3_BGE,
          `RISCV_FUNCT3_BLTU, `RISCV_FUNCT3_BGEU:
            instr_select_s[RS_BRANCH] = 1'b1;
          default: decode_illegal_s = 1'b1;
        endcase
      end

      `RISCV_OPCODE_JAL: instr_select_s[RS_JUMP] = 1'b1;
      `RISCV_OPCODE_JALR: begin
        if (funct3 == `RISCV_FUNCT3_JALR)
          instr_select_s[RS_JUMP] = 1'b1;
        else
          decode_illegal_s = 1'b1;
      end

      `RISCV_OPCODE_LOAD: begin
        unique case (funct3)
          `RISCV_FUNCT3_LB, `RISCV_FUNCT3_LH, `RISCV_FUNCT3_LW,
          `RISCV_FUNCT3_LBU, `RISCV_FUNCT3_LHU:
            instr_select_s[RS_MEMORY] = 1'b1;
          default: decode_illegal_s = 1'b1;
        endcase
      end
      `RISCV_OPCODE_STORE: begin
        unique case (funct3)
          `RISCV_FUNCT3_SB, `RISCV_FUNCT3_SH, `RISCV_FUNCT3_SW:
            instr_select_s[RS_MEMORY] = 1'b1;
          default: decode_illegal_s = 1'b1;
        endcase
      end
      default: decode_illegal_s = 1'b1;
    endcase

    if (issue_valid_i && !decode_illegal_s) begin
      if (instr_select_s[RS_BRANCH] || instr_select_s[RS_JUMP])
        instr_class_s = RISCV_INSTR_CLASS_CONTROL;
      else if (opcode == `RISCV_OPCODE_STORE)
        instr_class_s = RISCV_INSTR_CLASS_STORE;
      else if (|instr_select_s)
        instr_class_s = RISCV_INSTR_CLASS_REGISTER;

      rd_write_s = (rd_s != 5'd0) &&
                   ((instr_class_s == RISCV_INSTR_CLASS_REGISTER) ||
                    instr_select_s[RS_JUMP]);
    end
  end

endmodule