`timescale 1ns/1ps

module tomasulo_rf_commit_tb;
  import riscv_instr_pkg::*;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic issue_valid = 1'b0;
  logic [31:0] instr = 32'h0000_0013;
  logic [7:0][31:0] result_value = '0;
  logic [7:0][2:0] result_dest = '0;
  logic [7:0] result_valid = '0;
  logic branch_taken = 1'b0;
  logic redirect_valid;
  logic [31:0] redirect_addr;

  tomasulo_top dut (
    .clk_i(clk),
    .rst_i(rst_n),
    .instr_i(instr),
    .pc_i('0),
    .issue_valid_i(issue_valid),
    .issue_ready_o(),
    .fu_ready_i('0),
    .source_value1_to_fu_o(),
    .source_value2_to_fu_o(),
    .destination_o(),
    .fu_en_o(),
    .rs_accept_o(),
    .instr_o(),
    .pc_o(),
    .commit_valid_o(),
    .commit_rd_o(),
    .commit_value_o(),
    .illegal_instr_o(),
    .pc_redirect_valid_o(redirect_valid),
    .pc_redirect_addr_o(redirect_addr),
    .result_value_i(result_value),
    .result_dest_i(result_dest),
    .result_en_i(result_valid),
    .branch_taken_i(branch_taken),
    .jump_target_i(32'h0000_0040)
  );

  task automatic tick;
    #5 clk = 1'b1;
    #1;
    #4 clk = 1'b0;
  endtask

  task automatic check_instruction(
    input string name,
    input logic [31:0] instruction,
    input int fu,
    input logic taken,
    input logic writes_rd,
    input logic redirects
  );
    rst_n = 1'b0;
    issue_valid = 1'b0;
    instr = 32'h0000_0013;
    result_valid = '0;
    tick();
    rst_n = 1'b1;
    dut.rf_i.rf_q[8] = 32'h1234_5678;
    instr = instruction;
    issue_valid = 1'b1;
    tick();
    if (dut.rf_i.rat_en_s[8] !== writes_rd)
      $fatal(1, "%s incorrectly renamed x8", name);

    issue_valid = 1'b0;
    instr = 32'h0000_0013;
    result_dest[fu] = 3'd0;
    result_value[fu] = 32'h0000_0020;
    result_valid[fu] = 1'b1;
    branch_taken = taken;
    tick();
    result_valid = '0;
    tick();
    if (dut.rf_i.we_commit_i !== writes_rd)
      $fatal(1, "%s RF write enable=%b expected=%b",
             name, dut.rf_i.we_commit_i, writes_rd);
    if (dut.gen_rs[0].rs_i.ren_commit_i !== writes_rd)
      $fatal(1, "%s register-result forwarding enable is incorrect", name);
    if (redirect_valid !== redirects)
      $fatal(1, "%s redirect=%b expected=%b", name, redirect_valid, redirects);
    if (redirects && (redirect_addr !== ((fu == 6) ? 32'h40 : 32'h20)))
      $fatal(1, "%s incorrect redirect address %h", name, redirect_addr);
    tick();
    if (dut.rf_i.rf_q[8] !== (writes_rd ? 32'h20 : 32'h1234_5678))
      $fatal(1, "%s modified x8 incorrectly: %h", name, dut.rf_i.rf_q[8]);
    if (dut.rf_i.rat_en_s[8] !== 1'b0)
      $fatal(1, "%s left a pending x8 rename", name);
  endtask

  task automatic check_pending_rename(input string name, input logic [31:0] instruction);
    rst_n = 1'b0;
    issue_valid = 1'b0;
    result_valid = '0;
    tick();
    rst_n = 1'b1;
    issue_valid = 1'b1;
    instr = encode_i(12'sd1, 0, `RISCV_FUNCT3_ADD_SUB, 8, `RISCV_OPCODE_OP_IMM);
    tick();
    instr = instruction;
    tick();
    if ((dut.rf_i.rat_en_s[8] !== 1'b1) || (dut.rf_i.rat_q[8] !== 3'd0))
      $fatal(1, "%s overwrote an older x8 rename", name);
  endtask

  initial begin
    check_instruction("taken BEQ", encode_b(13'sd8, 0, 0, `RISCV_FUNCT3_BEQ,
                      `RISCV_OPCODE_BRANCH), 5, 1, 0, 1);
    check_instruction("not-taken BEQ", encode_b(13'sd8, 0, 0, `RISCV_FUNCT3_BEQ,
                      `RISCV_OPCODE_BRANCH), 5, 0, 0, 0);
    check_instruction("SW", encode_s(12'sd8, 0, 0, `RISCV_FUNCT3_SW,
                      `RISCV_OPCODE_STORE), 7, 0, 0, 0);
    check_instruction("ADDI", encode_i(12'sd1, 0, `RISCV_FUNCT3_ADD_SUB, 8,
                      `RISCV_OPCODE_OP_IMM), 0, 0, 1, 0);
    check_instruction("JAL", encode_j(21'sd32, 8, `RISCV_OPCODE_JAL),
                      6, 0, 1, 1);
    check_instruction("JALR", encode_i(12'sd0, 0, `RISCV_FUNCT3_JALR, 8,
                      `RISCV_OPCODE_JALR), 6, 0, 1, 1);
    check_pending_rename("BEQ", encode_b(13'sd8, 0, 0, `RISCV_FUNCT3_BEQ,
                         `RISCV_OPCODE_BRANCH));
    check_pending_rename("SW", encode_s(12'sd8, 0, 0, `RISCV_FUNCT3_SW,
                         `RISCV_OPCODE_STORE));
    rst_n = 1'b0;
    issue_valid = 1'b0;
    tick();
    rst_n = 1'b1;
    issue_valid = 1'b1;
    instr = encode_j(21'sd8, 0, `RISCV_OPCODE_JAL);
    tick();
    if (dut.rf_i.rat_en_s[0] !== 1'b0)
      $fatal(1, "JAL x0 incorrectly renamed x0");
    $display("PASS: RF write and rename masks");
    $finish;
  end
endmodule
