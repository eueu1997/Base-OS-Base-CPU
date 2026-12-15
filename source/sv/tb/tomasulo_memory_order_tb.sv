`timescale 1ns/1ps

module tomasulo_memory_order_tb;
  import riscv_instr_pkg::*;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic issue_valid = 1'b0;
  logic issue_ready;
  logic [31:0] instr = '0;
  logic [7:0] fu_ready = '0;
  logic [7:0] fu_en;
  logic [7:0][2:0] fu_dest;
  logic [7:0][31:0] fu_source1, fu_source2;
  logic [7:0][31:0] result_value = '0;
  logic [7:0][2:0] result_dest = '0;
  logic [7:0] result_valid = '0;
  logic branch_taken = 1'b0;
  string vcd_file;

  tomasulo_top #(.RS_SIZE(4)) dut (
    .clk_i(clk), .rst_i(rst_n), .instr_i(instr), .pc_i('0),
    .issue_valid_i(issue_valid), .issue_ready_o(issue_ready),
    .fu_ready_i(fu_ready), .source_value1_to_fu_o(fu_source1),
    .source_value2_to_fu_o(fu_source2), .destination_o(fu_dest), .fu_en_o(fu_en),
    .rs_accept_o(), .instr_o(), .pc_o(), .commit_valid_o(), .commit_rd_o(),
    .commit_value_o(), .illegal_instr_o(), .pc_redirect_valid_o(),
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
    if (!issue_ready) $fatal(1, "Instruction %h stalled at issue", instruction);
    tick();
    issue_valid = 1'b0;
  endtask

  task automatic complete(input int lane, input logic [2:0] tag,
                          input logic [31:0] value);
    result_dest[lane] = tag;
    result_value[lane] = value;
    result_valid[lane] = 1'b1;
    tick();
    result_valid[lane] = 1'b0;
  endtask

  initial begin
    if ($value$plusargs("vcd=%s", vcd_file)) begin
      $dumpfile(vcd_file);
      $dumpvars(0, tomasulo_memory_order_tb);
    end

    reset_dut();
    issue(encode_i(12'sd1, 0, `RISCV_FUNCT3_ADD_SUB, 1, `RISCV_OPCODE_OP_IMM));
    issue(encode_s(12'sd0, 1, 0, `RISCV_FUNCT3_SW, `RISCV_OPCODE_STORE));
    issue(encode_i(12'sd0, 0, `RISCV_FUNCT3_LW, 2, `RISCV_OPCODE_LOAD));
    fu_ready[7] = 1'b1;
    fu_ready[0] = 1'b1;
    #1;
    if (fu_en[7] || !fu_en[0])
      $fatal(1, "Younger load bypassed an older unresolved store or ALU stalled");
    complete(0, 0, 32'h1234_5678);
    tick();
    #1;
    if (!fu_en[7] || fu_dest[7] != 1 || fu_source2[7] != 32'h1234_5678)
      $fatal(1, "Oldest store was not dispatched with its resolved operand");
    tick();
    fu_ready[7] = 1'b0;
    repeat (3) tick();
    if (dut.rob_i.first_p_s != 1)
      $fatal(1, "Store retired before the memory response");
    complete(7, 1, '0);
    tick();
    fu_ready[7] = 1'b1;
    #1;
    if (!fu_en[7] || fu_dest[7] != 2)
      $fatal(1, "Younger load did not wait for the store to retire");
    $display("PASS: dependent store precedes younger load");

    reset_dut();
    issue(encode_i(12'sd0, 0, `RISCV_FUNCT3_LW, 1, `RISCV_OPCODE_LOAD));
    issue(encode_s(12'sd4, 0, 0, `RISCV_FUNCT3_SW, `RISCV_OPCODE_STORE));
    fu_ready[7] = 1'b1;
    #1;
    if (!fu_en[7] || fu_dest[7] != 0)
      $fatal(1, "First load was not selected");
    tick();
    fu_ready[7] = 1'b0;
    issue(encode_i(12'sd8, 0, `RISCV_FUNCT3_LW, 2, `RISCV_OPCODE_LOAD));
    complete(7, 0, 32'h55);
    tick();
    fu_ready[7] = 1'b1;
    #1;
    if (!fu_en[7] || fu_dest[7] != 1)
      $fatal(1, "Younger low-index slot bypassed the ROB-head store");
    tick();
    fu_ready[7] = 1'b0;
    complete(7, 1, '0);
    tick();
    fu_ready[7] = 1'b1;
    #1;
    if (!fu_en[7] || fu_dest[7] != 2)
      $fatal(1, "Queued younger load did not make progress");
    $display("PASS: ROB age overrides reservation-station slot index");

    reset_dut();
    issue(encode_b(13'sd8, 0, 0, `RISCV_FUNCT3_BEQ, `RISCV_OPCODE_BRANCH));
    issue(encode_s(12'sd0, 0, 0, `RISCV_FUNCT3_SW, `RISCV_OPCODE_STORE));
    issue(encode_i(12'sd0, 0, `RISCV_FUNCT3_LW, 2, `RISCV_OPCODE_LOAD));
    fu_ready[5] = 1'b1;
    fu_ready[7] = 1'b1;
    #1;
    if (fu_en[7] || !fu_en[5])
      $fatal(1, "Wrong-path memory operation dispatched before older branch");
    branch_taken = 1'b1;
    complete(5, 0, 32'h8);
    #1;
    if (fu_en[7]) $fatal(1, "Wrong-path memory dispatched during redirect");
    tick();
    if (!dut.gen_rs[7].rs_i.empty_rs_o)
      $fatal(1, "Redirect did not discard queued memory operations");
    tick();
    issue(encode_i(12'sd0, 0, `RISCV_FUNCT3_LW, 3, `RISCV_OPCODE_LOAD));
    #1;
    if (!fu_en[7] || fu_dest[7] != 0)
      $fatal(1, "Memory dispatch did not recover after redirect");
    $display("PASS: wrong-path loads and stores remain queued until redirect");

    reset_dut();
    fu_ready[0] = 1'b1;
    for (int tag = 0; tag < 7; tag++) begin
      issue(encode_i(12'sd1, 0, `RISCV_FUNCT3_ADD_SUB, 0, `RISCV_OPCODE_OP_IMM));
      #1;
      if (!fu_en[0] || (fu_dest[0] != 3'(tag)))
        $fatal(1, "ALU operation did not dispatch while advancing ROB");
      complete(0, 3'(tag), 32'd1);
      tick();
      tick();
    end
    issue(encode_i(12'sd0, 0, `RISCV_FUNCT3_LW, 1, `RISCV_OPCODE_LOAD));
    issue(encode_s(12'sd0, 0, 0, `RISCV_FUNCT3_SB, `RISCV_OPCODE_STORE));
    fu_ready[7] = 1'b1;
    #1;
    if (!fu_en[7] || (fu_dest[7] != 7))
      $fatal(1, "Memory operation at the last ROB entry did not dispatch first");
    tick();
    fu_ready[7] = 1'b0;
    complete(7, 7, '0);
    tick();
    fu_ready[7] = 1'b1;
    #1;
    if (!fu_en[7] || (fu_dest[7] != 0))
      $fatal(1, "Memory operation was lost when the ROB wrapped");
    $display("PASS: memory order is preserved across ROB wraparound");

    if (vcd_file != "") $dumpflush;
    $finish;
  end
endmodule
