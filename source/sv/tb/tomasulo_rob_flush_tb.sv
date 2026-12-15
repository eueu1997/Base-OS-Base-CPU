`timescale 1ns/1ps

module tomasulo_rob_flush_tb;
  import riscv_instr_pkg::*;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic issue_valid = 1'b0;
  logic rd_write = 1'b0;
  riscv_instr_class_t instr_class = RISCV_INSTR_CLASS_NONE;
  logic branch_taken = 1'b0;
  logic [31:0] jump_target = '0;
  logic [7:0][2:0] result_dest = '0;
  logic [7:0][31:0] result_value = '0;
  logic [7:0] result_valid = '0;
  logic [31:0] commit_value;
  logic [31:0] commit_target;
  logic commit_valid;
  logic rst_rat, rst_rs;
  riscv_instr_class_t commit_class;

  tomasulo_ROB dut (
    .clk_i(clk),
    .rst_i(rst_n),
    .reg_dest_i(5'd1),
    .instr_i('0),
    .issue_valid_i(issue_valid),
    .rd_write_i(rd_write),
    .instr_class_i(instr_class),
    .branch_taken_i(branch_taken),
    .jump_target_i(jump_target),
    .rob_pos_o(),
    .issue_ready_o(),
    .head_pos_o(),
    .head_valid_o(),
    .rdest_commit_o(),
    .rvalue_commit_o(commit_value),
    .pc_target_commit_o(commit_target),
    .rob_pos_commit_o(),
    .ren_commit_o(commit_valid),
    .rd_write_commit_o(),
    .instr_class_o(commit_class),
    .rst_rat_o(rst_rat),
    .rst_rs_o(rst_rs),
    .rdest_i(result_dest),
    .rvalue_i(result_value),
    .ren_i(result_valid)
  );

  task automatic tick;
    #5 clk = 1'b1;
    #1;
    #4 clk = 1'b0;
  endtask

  task automatic check_simultaneous_control_results(input logic taken);
    rst_n = 1'b0;
    issue_valid = 1'b0;
    result_valid = '0;
    tick();
    rst_n = 1'b1;
    issue_valid = 1'b1;
    instr_class = RISCV_INSTR_CLASS_CONTROL;
    rd_write = 1'b0;
    tick();
    rd_write = 1'b1;
    tick();
    instr_class = RISCV_INSTR_CLASS_REGISTER;
    tick();

    issue_valid = 1'b0;
    branch_taken = taken;
    result_dest[5] = 3'd0;
    result_dest[6] = 3'd1;
    result_dest[0] = 3'd2;
    result_value[5] = 32'h0000_0020;
    result_value[6] = 32'h0000_0004;
    jump_target = 32'h0000_0040;
    result_value[0] = 32'h0000_1234;
    result_valid[5] = 1'b1;
    result_valid[6] = 1'b1;
    result_valid[0] = 1'b1;
    tick();
    result_valid = '0;
    if ((dut.branch_rob_s[0] !== taken) ||
        (dut.branch_rob_s[1] !== 1'b1) ||
        (dut.branch_rob_s[2] !== 1'b0))
      $fatal(1, "Simultaneous FU results recorded wrong outcomes: taken=%b flags=%b",
             taken, dut.branch_rob_s);
    if ((dut.value_rob_s[0] !== 32'h0000_0020) ||
        (dut.value_rob_s[1] !== 32'h0000_0004) ||
        (dut.value_rob_s[2] !== 32'h0000_1234))
      $fatal(1, "Simultaneous FU results were not recorded at their tags");
    if (rst_rat !== taken || rst_rs !== taken)
      $fatal(1, "Flush outputs did not match the branch outcome");

    if (!taken) begin
      tick();
      if (commit_valid !== 1'b0)
        $fatal(1, "Not-taken branch generated a redirect");
      tick();
      if ((commit_valid !== 1'b1) || (commit_value !== 32'h0000_0004) ||
          (commit_target !== 32'h0000_0040) ||
          (commit_class !== RISCV_INSTR_CLASS_CONTROL))
        $fatal(1, "Jump after not-taken branch did not retire with its target");
    end
  endtask

  initial begin
    tick();
    if (rst_rat !== 1'b0 || rst_rs !== 1'b0)
      $fatal(1, "Flush outputs are not inactive during reset");
    rst_n = 1'b1;
    issue_valid = 1'b1;
    instr_class = RISCV_INSTR_CLASS_CONTROL;
    rd_write = 1'b0;
    tick();
    instr_class = RISCV_INSTR_CLASS_REGISTER;
    rd_write = 1'b1;
    tick();

    issue_valid = 1'b0;
    result_valid[5] = 1'b1;
    result_dest[5] = 3'd0;
    result_value[5] = 32'h0000_0100;
    branch_taken = 1'b1;
    tick();
    if ((dut.commit_rob_s[0] !== 1'b1) ||
        (dut.value_rob_s[0] !== 32'h0000_0100))
      $fatal(1, "Branch result was not recorded before flush");
    if (rst_rat !== 1'b1 || rst_rs !== 1'b1)
      $fatal(1, "Flush outputs were not asserted before the redirect edge");

    result_valid = '0;
    result_valid[0] = 1'b1;
    result_dest[0] = 3'd1;
    result_value[0] = 32'hdead_beef;
    issue_valid = 1'b1;
    tick();
    if ((dut.commit_rob_s !== '0) || (dut.value_rob_s !== '0) ||
        (dut.branch_rob_s !== '0) || (dut.first_p_s !== '0) ||
        (dut.last_p_s !== '0))
      $fatal(1, "Flush did not override simultaneous FU result and issue");
    if (rst_rat !== 1'b0 || rst_rs !== 1'b0)
      $fatal(1, "Flush outputs remained asserted after ROB clear");
    if ((commit_valid !== 1'b1) ||
        (commit_value !== 32'h0000_0100) ||
        (commit_target !== 32'h0000_0100) ||
        (commit_class !== RISCV_INSTR_CLASS_CONTROL))
      $fatal(1, "Flush did not preserve the retiring control result");

    issue_valid = 1'b0;
    result_valid = '0;
    tick();
    if (commit_valid !== 1'b0)
      $fatal(1, "Flushed ROB committed an extra instruction");
    $display("PASS: ROB flush takes priority over simultaneous FU result");

    check_simultaneous_control_results(1'b0);
    check_simultaneous_control_results(1'b1);
    $display("PASS: Simultaneous branch, jump and ALU outcomes");
    $finish;
  end
endmodule
