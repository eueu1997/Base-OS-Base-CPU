`timescale 1ns/1ps

module tomasulo_issue_tb;
  import riscv_instr_pkg::*;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic issue_valid = 1'b0;
  logic issue_ready;
  logic illegal;
  logic [31:0] instr = '0;
  logic [7:0] fu_ready = '0;
  logic [7:0][31:0] fu_source1, fu_source2;
  logic [7:0] fu_en;
  logic [7:0][31:0] result_value = '0;
  logic [7:0][2:0] result_dest = '0;
  logic [7:0] result_valid = '0;
  logic branch_taken = 1'b0;

  tomasulo_top #(.RS_SIZE(1)) dut (
    .clk_i(clk), .rst_i(rst_n), .instr_i(instr), .pc_i('0),
    .issue_valid_i(issue_valid), .issue_ready_o(issue_ready),
    .fu_ready_i(fu_ready), .source_value1_to_fu_o(fu_source1),
    .source_value2_to_fu_o(fu_source2), .destination_o(), .fu_en_o(fu_en),
    .rs_accept_o(), .instr_o(), .pc_o(), .commit_valid_o(), .commit_rd_o(),
    .commit_value_o(), .illegal_instr_o(illegal), .pc_redirect_valid_o(),
    .pc_redirect_addr_o(), .result_value_i(result_value),
    .result_dest_i(result_dest), .result_en_i(result_valid),
    .branch_taken_i(branch_taken), .jump_target_i('0)
  );

  task automatic tick;
    #5 clk = 1'b1;
    #1;
    #4 clk = 1'b0;
  endtask

  task automatic reset_dut;
    rst_n = 1'b0;
    issue_valid = 1'b0;
    instr = '0;
    fu_ready = '0;
    result_valid = '0;
    branch_taken = 1'b0;
    tick();
    rst_n = 1'b1;
  endtask

  task automatic issue(input logic [31:0] instruction);
    instr = instruction;
    issue_valid = 1'b1;
    #1;
    if (!issue_ready || illegal)
      $fatal(1, "Instruction %h was not ready for issue", instruction);
    tick();
    issue_valid = 1'b0;
  endtask

  task automatic check_unused_inputs(input string name, input logic [31:0] instruction,
                                    input int lane);
    reset_dut();
    dut.rf_i.rat_en_s[1] = 1'b1;
    dut.rf_i.rat_q[1] = 3'd3;
    dut.rf_i.rat_en_s[2] = 1'b1;
    dut.rf_i.rat_q[2] = 3'd4;
    fu_ready[lane] = 1'b1;
    issue(instruction);
    #1;
    if (!fu_en[lane])
      $fatal(1, "%s waited for unused instruction fields", name);
  endtask

  initial begin
    reset_dut();
    rst_n = 1'b0;
    #1;
    if (dut.rst_rs_s !== 1'b0 || dut.rst_rat_s !== 1'b0)
      $fatal(1, "Flush outputs were not inactive during reset");
    tick();
    rst_n = 1'b1;
    instr = encode_b(13'sd8, 0, 0, `RISCV_FUNCT3_BEQ, `RISCV_OPCODE_BRANCH);
    tick();
    instr = encode_j(21'sd8, 1, `RISCV_OPCODE_JAL);
    tick();
    if ((dut.rob_i.last_p_s !== 0) || dut.gen_rs[5].rs_i.gen_rs[0].u_tomasulo_RS.busy_s ||
        dut.gen_rs[6].rs_i.gen_rs[0].u_tomasulo_RS.busy_s || illegal)
      $fatal(1, "Invalid issue allocated a branch or jump");

    instr = 32'hffff_ffff;
    issue_valid = 1'b1;
    #1;
    if (!illegal || !issue_ready)
      $fatal(1, "Unsupported instruction was not reported");
    tick();
    if (dut.rob_i.last_p_s !== 0 || dut.rf_i.rat_en_s !== '0)
      $fatal(1, "Unsupported instruction was allocated");

    reset_dut();
    issue(encode_i(12'sd1, 0, `RISCV_FUNCT3_ADD_SUB, 1, `RISCV_OPCODE_OP_IMM));
    instr = encode_i(12'sd2, 0, `RISCV_FUNCT3_ADD_SUB, 2, `RISCV_OPCODE_OP_IMM);
    issue_valid = 1'b1;
    #1;
    if (issue_ready)
      $fatal(1, "Full RS accepted another instruction");
    repeat (2) tick();
    if ((dut.rob_i.last_p_s !== 1) || dut.rf_i.rat_en_s[2])
      $fatal(1, "RS stall allocated in ROB or RAT");
    fu_ready[0] = 1'b1;
    tick();
    #1;
    if (!issue_ready)
      $fatal(1, "RS did not become ready after dispatch");
    tick();
    issue_valid = 1'b0;
    if ((dut.rob_i.last_p_s !== 2) || !dut.rf_i.rat_en_s[2] ||
        (dut.rf_i.rat_q[2] !== 3'd1))
      $fatal(1, "Retried instruction was not allocated atomically");

    reset_dut();
    issue(encode_i(0, 0, `RISCV_FUNCT3_ADD_SUB, 0, `RISCV_OPCODE_OP_IMM));
    issue(encode_r(`RISCV_FUNCT7_SUB_SRA, 0, 0, `RISCV_FUNCT3_ADD_SUB, 0, `RISCV_OPCODE_OP));
    issue(encode_r(`RISCV_FUNCT7_BASE, 0, 0, `RISCV_FUNCT3_SLL, 0, `RISCV_OPCODE_OP));
    issue(encode_r(`RISCV_FUNCT7_BASE, 0, 0, `RISCV_FUNCT3_XOR, 0, `RISCV_OPCODE_OP));
    issue(encode_r(`RISCV_FUNCT7_BASE, 0, 0, `RISCV_FUNCT3_SLT, 0, `RISCV_OPCODE_OP));
    issue(encode_b(13'sd8, 0, 0, `RISCV_FUNCT3_BEQ, `RISCV_OPCODE_BRANCH));
    issue(encode_j(21'sd8, 0, `RISCV_OPCODE_JAL));
    instr = encode_i(0, 0, `RISCV_FUNCT3_LW, 9, `RISCV_OPCODE_LOAD);
    issue_valid = 1'b1;
    #1;
    if (issue_ready)
      $fatal(1, "Full ROB accepted an instruction");
    tick();
    if (dut.rf_i.rat_en_s[9] || dut.gen_rs[7].rs_i.gen_rs[0].u_tomasulo_RS.busy_s)
      $fatal(1, "ROB stall allocated in RS or RAT");
    result_valid[0] = 1'b1;
    result_dest[0] = 0;
    tick();
    result_valid = '0;
    tick();
    #1;
    if (!issue_ready)
      $fatal(1, "ROB did not accept after retirement freed space");
    tick();
    issue_valid = 1'b0;
    if (!dut.rf_i.rat_en_s[9] || (dut.rf_i.rat_q[9] !== 3'd7))
      $fatal(1, "ROB-stalled instruction was not retried");

    check_unused_inputs("JAL", (32'd1 << 15) | (32'd2 << 20) |
                        (32'd9 << 7) | `RISCV_OPCODE_JAL, 6);
    check_unused_inputs("LUI", (32'd1 << 15) | (32'd2 << 20) |
                        (32'd9 << 7) | `RISCV_OPCODE_LUI, 0);
    check_unused_inputs("ADDI", encode_i(12'd2, 0, `RISCV_FUNCT3_ADD_SUB, 9,
                        `RISCV_OPCODE_OP_IMM), 0);
    check_unused_inputs("LW", encode_i(12'd2, 0, `RISCV_FUNCT3_LW, 9,
                        `RISCV_OPCODE_LOAD), 7);

    reset_dut();
    dut.rf_i.rat_en_s[1] = 1'b1;
    dut.rf_i.rat_q[1] = 3'd3;
    dut.rf_i.rat_en_s[2] = 1'b1;
    dut.rf_i.rat_q[2] = 3'd4;
    fu_ready[6] = 1'b1;
    issue(encode_i(12'd2, 1, `RISCV_FUNCT3_JALR, 9, `RISCV_OPCODE_JALR));
    #1;
    if (fu_en[6])
      $fatal(1, "JALR did not wait for rs1");
    result_dest[0] = 3'd3;
    result_value[0] = 32'h1234_5678;
    result_valid[0] = 1'b1;
    tick();
    result_valid = '0;
    #1;
    if (!fu_en[6] || (fu_source1[6] !== 32'h1234_5678))
      $fatal(1, "JALR did not wake on its actual rs1");

    reset_dut();
    dut.rf_i.rat_en_s[1] = 1'b1;
    dut.rf_i.rat_q[1] = 3'd3;
    dut.rf_i.rat_en_s[2] = 1'b1;
    dut.rf_i.rat_q[2] = 3'd4;
    fu_ready[5] = 1'b1;
    issue(encode_b(13'sd8, 2, 1, `RISCV_FUNCT3_BEQ, `RISCV_OPCODE_BRANCH));
    result_dest[0] = 3'd3;
    result_value[0] = 32'h1111;
    result_valid[0] = 1'b1;
    tick();
    result_valid = '0;
    #1;
    if (fu_en[5])
      $fatal(1, "Branch did not wait for both source registers");
    result_dest[0] = 3'd4;
    result_value[0] = 32'h2222;
    result_valid[0] = 1'b1;
    tick();
    result_valid = '0;
    #1;
    if (!fu_en[5] || (fu_source1[5] !== 32'h1111) || (fu_source2[5] !== 32'h2222))
      $fatal(1, "Branch did not wake on both actual source registers");

    reset_dut();
    issue(encode_b(13'sd8, 0, 0, `RISCV_FUNCT3_BEQ, `RISCV_OPCODE_BRANCH));
    branch_taken = 1'b1;
    result_dest[5] = 0;
    result_valid[5] = 1'b1;
    tick();
    result_valid = '0;
    instr = encode_i(12'd1, 0, `RISCV_FUNCT3_ADD_SUB, 5, `RISCV_OPCODE_OP_IMM);
    issue_valid = 1'b1;
    #1;
    if (issue_ready)
      $fatal(1, "Issue was allowed during ROB redirect flush");
    tick();
    if (issue_ready || dut.rf_i.rat_en_s[5])
      $fatal(1, "Issue was allowed during the redirect cycle");

    reset_dut();
    issue(encode_i(12'd1, 0, `RISCV_FUNCT3_ADD_SUB, 7, `RISCV_OPCODE_OP_IMM));
    fu_ready[0] = 1'b1;
    result_dest[0] = 0;
    result_value[0] = 32'h1234_5678;
    result_valid[0] = 1'b1;
    issue(encode_b(13'sd8, 0, 0, `RISCV_FUNCT3_BEQ, `RISCV_OPCODE_BRANCH));
    result_valid = '0;
    fu_ready[5] = 1'b1;
    branch_taken = 1'b1;
    result_dest[5] = 1;
    result_value[5] = 32'h8;
    result_valid[5] = 1'b1;
    issue(encode_s(12'sd0, 0, 0, `RISCV_FUNCT3_SW, `RISCV_OPCODE_STORE));
    result_valid = '0;
    fu_ready[7] = 1'b1;
    #1;
    if (!dut.rst_rs_s || !dut.rst_rat_s || issue_ready || fu_en[7] ||
        !dut.gen_rs[7].rs_i.gen_rs[0].u_tomasulo_RS.busy_s ||
        !dut.rf_i.we_commit_i)
      $fatal(1, "Redirect did not block a queued store alongside an older commit");
    tick();
    if (dut.rf_i.rf_q[7] !== 32'h1234_5678 || dut.rf_i.rat_en_s !== '0 ||
        dut.gen_rs[7].rs_i.gen_rs[0].u_tomasulo_RS.busy_s)
      $fatal(1, "Flush lost an older commit or failed to clear RAT/RS");

    reset_dut();
    issue(encode_i(12'd1, 0, `RISCV_FUNCT3_ADD_SUB, 5, `RISCV_OPCODE_OP_IMM));
    fu_ready[0] = 1'b1;
    result_dest[0] = 0;
    result_value[0] = 32'h55;
    result_valid[0] = 1'b1;
    tick();
    result_valid = '0;
    tick();
    issue(encode_i(12'd2, 0, `RISCV_FUNCT3_ADD_SUB, 5, `RISCV_OPCODE_OP_IMM));
    if (!dut.rf_i.rat_en_s[5] || (dut.rf_i.rat_q[5] !== 3'd1))
      $fatal(1, "Older commit removed a simultaneously issued newer rename");

    $display("PASS: atomic issue, stalls, operand dependencies and concurrent rename");
    $finish;
  end
endmodule
