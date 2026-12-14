`timescale 1ns/1ps

module tomasulo_jump_tb;
  import riscv_instr_pkg::*;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic valid = 1'b0;
  logic [31:0] pc = '0;
  logic [31:0] instr = 32'h0000_0013;
  logic redirect_valid;
  logic [31:0] redirect_addr;
  riscv_cache_if d_cache_if();

  assign d_cache_if.req_ready = 1'b1;
  assign d_cache_if.resp_valid = 1'b0;
  assign d_cache_if.resp_rdata = '0;
  assign d_cache_if.resp_error = 1'b0;
  assign d_cache_if.stall = 1'b0;

  riscv_id_ex_stage dut (
    .clk_i(clk),
    .rst_ni(rst_n),
    .valid_i(valid),
    .issue_ready_o(),
    .hold_i(1'b0),
    .pc_i(pc),
    .instr_i(instr),
    .pc_redirect_valid_o(redirect_valid),
    .pc_redirect_addr_o(redirect_addr),
    .illegal_instr_o(),
    .load_valid_o(),
    .load_rd_o(),
    .d_cache_if(d_cache_if)
  );

  task automatic tick;
    #5 clk = 1'b1;
    #1;
    #4 clk = 1'b0;
  endtask

  task automatic check_jump(
    input logic [31:0] instruction,
    input logic [31:0] instruction_pc,
    input logic [31:0] rs1_value,
    input logic [4:0] rd,
    input logic [31:0] expected_target
  );
    logic seen_result;
    logic seen_redirect;
    logic [31:0] expected_link;
    expected_link = instruction_pc + 32'd4;
    seen_result = 1'b0;
    seen_redirect = 1'b0;
    rst_n = 1'b0;
    valid = 1'b0;
    instr = 32'h0000_0013;
    tick();
    rst_n = 1'b1;
    dut.u_tomasulo.rf_i.rf_q[2] = rs1_value;
    pc = instruction_pc;
    instr = instruction;
    valid = 1'b1;
    tick();
    valid = 1'b0;
    instr = 32'h0000_0013;

    repeat (8) begin
      #1;
      if (dut.fu_result_valid[6]) begin
        seen_result = 1'b1;
        if ((dut.fu_result[6] !== expected_link) ||
            (dut.jump_target !== expected_target))
          $fatal(1, "Jump FU result=%h target=%h expected=%h/%h",
                 dut.fu_result[6], dut.jump_target, expected_link, expected_target);
      end
      if (redirect_valid) begin
        seen_redirect = 1'b1;
        if (redirect_addr !== expected_target)
          $fatal(1, "Jump redirect=%h expected=%h", redirect_addr, expected_target);
      end
      tick();
    end
    if (!seen_result || !seen_redirect)
      $fatal(1, "Jump did not execute and redirect");
    if (dut.u_tomasulo.rf_i.rf_q[rd] !== ((rd == 0) ? 32'b0 : expected_link))
      $fatal(1, "Jump x%0d=%h expected=%h", rd,
             dut.u_tomasulo.rf_i.rf_q[rd], (rd == 0) ? 32'b0 : expected_link);
  endtask

  initial begin
    check_jump(encode_j(21'sd32, 5'd5, `RISCV_OPCODE_JAL),
               32'h0000_0100, '0, 5'd5, 32'h0000_0120);
    check_jump(encode_i(-12'sd4, 5'd2, `RISCV_FUNCT3_JALR, 5'd3, `RISCV_OPCODE_JALR),
               32'h0000_0200, 32'h0000_0105, 5'd3, 32'h0000_0100);
    check_jump(encode_j(21'sd8, 5'd0, `RISCV_OPCODE_JAL),
               32'hffff_fffc, '0, 5'd0, 32'h0000_0004);
    $display("PASS: JAL/JALR link results and ROB redirects");
    $finish;
  end
endmodule
