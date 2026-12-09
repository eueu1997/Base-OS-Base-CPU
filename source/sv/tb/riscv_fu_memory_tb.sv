`timescale 1ns/1ps

module riscv_fu_memory_tb;
  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic enable = 1'b0;
  logic [31:0] instr = '0;
  logic [31:0] op_a = '0;
  logic [31:0] op_b = '0;
  logic [2:0] dest = '0;
  logic req_ready = 1'b0;
  logic resp_valid = 1'b0;
  logic [31:0] resp_rdata = '0;
  logic resp_error = 1'b0;
  logic [31:0] result;
  logic [2:0] result_dest;
  logic result_valid;
  logic busy;
  logic load_pending;
  logic [4:0] load_rd;
  logic illegal;

  riscv_cache_if cache_if();
  assign cache_if.req_ready = req_ready;
  assign cache_if.resp_valid = resp_valid;
  assign cache_if.resp_rdata = resp_rdata;
  assign cache_if.resp_error = resp_error;
  assign cache_if.stall = 1'b0;

  riscv_fu_memory u_dut (
    .clk_i(clk),
    .rst_ni(rst_n),
    .enable_i(enable),
    .instr_i(instr),
    .op_a_i(op_a),
    .op_b_i(op_b),
    .dest_i(dest),
    .result_o(result),
    .dest_o(result_dest),
    .valid_o(result_valid),
    .busy_o(busy),
    .load_pending_o(load_pending),
    .load_rd_o(load_rd),
    .illegal_instr_o(illegal),
    .cache_if(cache_if)
  );

  always #5 clk = ~clk;

  initial begin
    repeat (2) @(negedge clk);
    rst_n = 1'b1;

    instr = 32'h0000a183; // lw x3, 0(x1)
    op_a = 32'h00000100;
    dest = 3'd5;
    enable = 1'b1;
    @(posedge clk);
    #1 enable = 1'b0;

    if (!busy || !cache_if.req_valid || cache_if.req_addr != 32'h00000100 ||
        cache_if.req_write || cache_if.req_width != 2'b10 ||
        !load_pending || load_rd != 5'd3 || result_valid)
      $fatal(1, "Load request was not latched and held correctly");

    repeat (2) begin
      @(posedge clk);
      #1;
      if (!cache_if.req_valid || !busy || result_valid)
        $fatal(1, "FU did not hold an unaccepted cache request");
    end

    req_ready = 1'b1;
    @(posedge clk);
    #1 req_ready = 1'b0;
    if (cache_if.req_valid || !busy || result_valid)
      $fatal(1, "FU did not wait for the cache response after request acceptance");

    resp_rdata = 32'h12345678;
    resp_valid = 1'b1;
    #1;
    if (!result_valid || result != 32'h12345678 || result_dest != 3'd5 ||
        !cache_if.resp_ready)
      $fatal(1, "Load response was not returned with the latched ROB tag");
    @(posedge clk);
    #1 resp_valid = 1'b0;
    if (busy || result_valid || load_pending)
      $fatal(1, "FU did not release after accepting the response");

    instr = 32'h0020a023; // sw x2, 0(x1)
    op_a = 32'h00000200;
    op_b = 32'hcafebabe;
    dest = 3'd2;
    enable = 1'b1;
    @(posedge clk);
    #1 enable = 1'b0;
    if (!cache_if.req_valid || !cache_if.req_write ||
        cache_if.req_addr != 32'h00000200 ||
        cache_if.req_wdata != 32'hcafebabe || load_pending)
      $fatal(1, "Store request fields were not latched correctly");

    req_ready = 1'b1;
    @(posedge clk);
    #1 req_ready = 1'b0;
    resp_valid = 1'b1;
    resp_rdata = '0;
    #1;
    if (!result_valid || result != '0 || result_dest != 3'd2)
      $fatal(1, "Store completion was not reported through the result path");
    @(posedge clk);
    #1;
    if (busy || result_valid)
      $fatal(1, "Store FU did not return to idle");

    $display("PASS: OOO memory FU request/response handshake");
    $finish;
  end
endmodule
