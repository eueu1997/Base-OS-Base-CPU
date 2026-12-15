`timescale 1ns/1ps

module riscv_ooo_issue_tb;
  import riscv_instr_pkg::*;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic d_resp_valid = 1'b0;
  logic d_req_ready = 1'b1;
  logic [31:0] d_resp_data = 32'h0000_1234;
  logic memory_pair = 1'b0;
  logic load_dependency = 1'b0;
  logic ordered_memory = 1'b0;
  logic illegal;
  int issued = 0;
  int memory_requests = 0;
  riscv_cache_if i_cache_if();
  riscv_cache_if d_cache_if();

  function automatic logic [31:0] program_word(input logic [31:0] addr);
    logic [4:0] index;
    index = addr[6:2];
    if (index == 0)
      return encode_i(12'd0, 0, `RISCV_FUNCT3_LW, 1, `RISCV_OPCODE_LOAD);
    if (ordered_memory) begin
      case (index)
        1: return encode_s(12'd4, 1, 0, `RISCV_FUNCT3_SW, `RISCV_OPCODE_STORE);
        2: return encode_i(12'd4, 0, `RISCV_FUNCT3_LW, 2, `RISCV_OPCODE_LOAD);
        3: return encode_i(12'd7, 0, `RISCV_FUNCT3_ADD_SUB, 3, `RISCV_OPCODE_OP_IMM);
        default: return encode_i(12'd0, 0, `RISCV_FUNCT3_ADD_SUB, 0, `RISCV_OPCODE_OP_IMM);
      endcase
    end
    if (memory_pair && (index == 1))
      return encode_i(12'd4, 0, `RISCV_FUNCT3_LW, 2, `RISCV_OPCODE_LOAD);
    if (load_dependency && (index == 1))
      return encode_i(12'd1, 1, `RISCV_FUNCT3_ADD_SUB, 2, `RISCV_OPCODE_OP_IMM);
    return encode_i({7'b0, index}, 0, `RISCV_FUNCT3_ADD_SUB, index + 5'd1,
                    `RISCV_OPCODE_OP_IMM);
  endfunction

  assign i_cache_if.req_ready = 1'b1;
  assign i_cache_if.resp_valid = 1'b1;
  assign i_cache_if.resp_rdata = program_word(i_cache_if.req_addr);
  assign i_cache_if.resp_error = 1'b0;
  assign i_cache_if.stall = 1'b0;
  assign d_cache_if.req_ready = d_req_ready;
  assign d_cache_if.resp_valid = d_resp_valid;
  assign d_cache_if.resp_rdata = d_resp_data;
  assign d_cache_if.resp_error = 1'b0;
  assign d_cache_if.stall = 1'b0;

  riscv_ooo dut (
    .clk_i(clk), .rst_ni(rst_n), .illegal_instr_o(illegal),
    .i_cache_if(i_cache_if), .d_cache_if(d_cache_if)
  );

  task automatic tick;
    #4;
    if (rst_n && dut.u_id_ex_stage.u_tomasulo.issue_fire_s) begin
      if ((dut.if_pc_q !== 32'(issued * 4)) ||
          (dut.if_instr_q !== program_word(32'(issued * 4))))
        $fatal(1, "Issue %0d lost or duplicated: pc=%h instr=%h",
               issued, dut.if_pc_q, dut.if_instr_q);
      issued++;
    end
    if (rst_n && d_cache_if.req_valid && d_cache_if.req_ready)
      memory_requests++;
    #1 clk = 1'b1;
    #1;
    #4 clk = 1'b0;
  endtask

  initial begin
    logic [31:0] held_pc, held_instr, held_fetch_pc;
    int cycles;
    tick();
    rst_n = 1'b1;
    cycles = 0;
    while (!dut.issue_stall && (cycles < 40)) begin
      tick();
      cycles++;
    end
    if (!dut.issue_stall || !dut.u_id_ex_stage.u_tomasulo.rob_i.rob_full_s ||
        !d_cache_if.resp_ready || (issued != 7))
      $fatal(1, "Expected a full-ROB stall behind the outstanding load");
    held_pc = dut.if_pc_q;
    held_instr = dut.if_instr_q;
    held_fetch_pc = dut.u_if_stage.pc_q;
    repeat (5) begin
      tick();
      if ((dut.if_pc_q !== held_pc) || (dut.if_instr_q !== held_instr) ||
          (dut.u_if_stage.pc_q !== held_fetch_pc) || (issued != 7))
        $fatal(1, "Fetch did not hold the unaccepted instruction");
    end
    d_resp_valid = 1'b1;
    tick();
    d_resp_valid = 1'b0;
    cycles = 0;
    while ((issued < 12) && (cycles < 50)) begin
      tick();
      cycles++;
    end
    if (issued < 12)
      $fatal(1, "Fetch did not resume after ROB space became available");
    repeat (5) tick();
    if (dut.u_id_ex_stage.u_tomasulo.rf_i.rf_q[1] !== 32'h0000_1234)
      $fatal(1, "Outstanding load did not commit after the stall");

    rst_n = 1'b0;
    tick();
    issued = 0;
    memory_requests = 0;
    memory_pair = 1'b1;
    rst_n = 1'b1;
    cycles = 0;
    while (((issued < 2) || !d_cache_if.resp_ready) && (cycles < 30)) begin
      tick();
      cycles++;
    end
    if ((issued < 2) || !d_cache_if.resp_ready || (memory_requests != 1))
      $fatal(1, "Two-load test did not reach the pending first response");
    repeat (4) begin
      tick();
      if ((memory_requests != 1) || dut.u_id_ex_stage.fu_enable[7])
        $fatal(1, "Second memory operation dispatched to a busy FU");
    end
    d_resp_valid = 1'b1;
    tick();
    d_resp_valid = 1'b0;
    cycles = 0;
    while (((memory_requests < 2) || !d_cache_if.resp_ready) && (cycles < 30)) begin
      tick();
      cycles++;
    end
    if ((memory_requests != 2) || !d_cache_if.resp_ready)
      $fatal(1, "Second memory operation was lost while the FU was busy");
    d_resp_data = 32'h0000_5678;
    d_resp_valid = 1'b1;
    tick();
    d_resp_valid = 1'b0;
    repeat (12) tick();
    if ((dut.u_id_ex_stage.u_tomasulo.rf_i.rf_q[1] !== 32'h0000_1234) ||
        (dut.u_id_ex_stage.u_tomasulo.rf_i.rf_q[2] !== 32'h0000_5678))
      $fatal(1, "Back-to-back loads did not retain both results");

    rst_n = 1'b0;
    tick();
    issued = 0;
    memory_requests = 0;
    memory_pair = 1'b0;
    load_dependency = 1'b1;
    d_resp_data = 32'h0000_1234;
    rst_n = 1'b1;
    cycles = 0;
    while (((issued < 2) || !d_cache_if.resp_ready) && (cycles < 30)) begin
      tick();
      cycles++;
    end
    if ((issued < 2) || !d_cache_if.resp_ready)
      $fatal(1, "Load-dependent instruction was not issued");
    repeat (5) tick();
    if (dut.u_id_ex_stage.u_tomasulo.rf_i.rf_q[2] !== 32'b0)
      $fatal(1, "Load-dependent instruction committed before the load completed");
    d_resp_valid = 1'b1;
    tick();
    d_resp_valid = 1'b0;
    cycles = 0;
    while ((dut.u_id_ex_stage.u_tomasulo.rf_i.rf_q[2] !== 32'h0000_1235) &&
           (cycles < 30)) begin
      tick();
      cycles++;
    end
    if (dut.u_id_ex_stage.u_tomasulo.rf_i.rf_q[2] !== 32'h0000_1235)
      $fatal(1, "Load-dependent instruction did not receive the load result");

    rst_n = 1'b0;
    tick();
    issued = 0;
    memory_requests = 0;
    load_dependency = 1'b0;
    ordered_memory = 1'b1;
    d_req_ready = 1'b0;
    d_resp_data = 32'h0000_1234;
    rst_n = 1'b1;
    cycles = 0;
    while ((!d_cache_if.req_valid || (issued < 4) ||
            !dut.u_id_ex_stage.u_tomasulo.rob_i.commit_rob_s[3]) &&
           (cycles < 40)) begin
      tick();
      cycles++;
    end
    if (!d_cache_if.req_valid || (issued < 4) ||
        !dut.u_id_ex_stage.u_tomasulo.rob_i.commit_rob_s[3] ||
        d_cache_if.req_write || (d_cache_if.req_addr != 0) ||
        (memory_requests != 0))
      $fatal(1, "Pending load blocked independent ALU or changed its request");
    repeat (3) begin
      tick();
      if (!d_cache_if.req_valid || d_cache_if.req_write ||
          (d_cache_if.req_addr != 0) || (memory_requests != 0))
        $fatal(1, "First load was not held during cache backpressure");
    end
    d_req_ready = 1'b1;
    tick();
    d_req_ready = 1'b0;
    repeat (3) tick();
    if ((memory_requests != 1) || !d_cache_if.resp_ready)
      $fatal(1, "Younger memory request bypassed the first load");
    d_resp_valid = 1'b1;
    tick();
    d_resp_valid = 1'b0;

    cycles = 0;
    while (!d_cache_if.req_valid && (cycles < 30)) begin
      tick();
      cycles++;
    end
    if (!d_cache_if.req_valid || !d_cache_if.req_write ||
        (d_cache_if.req_addr != 4) || (d_cache_if.req_wdata != 32'h1234))
      $fatal(1, "Older store was bypassed or lost its dependent data");
    repeat (3) tick();
    if (!d_cache_if.req_valid || !d_cache_if.req_write ||
        (d_cache_if.req_addr != 4) || (d_cache_if.req_wdata != 32'h1234) ||
        (memory_requests != 1))
      $fatal(1, "Store was not held during cache backpressure");
    d_req_ready = 1'b1;
    tick();
    d_req_ready = 1'b0;
    repeat (3) tick();
    if ((memory_requests != 2) || !d_cache_if.resp_ready)
      $fatal(1, "Younger load bypassed an outstanding store");
    d_resp_valid = 1'b1;
    tick();
    d_resp_valid = 1'b0;

    cycles = 0;
    while (!d_cache_if.req_valid && (cycles < 30)) begin
      tick();
      cycles++;
    end
    if (!d_cache_if.req_valid || d_cache_if.req_write ||
        (d_cache_if.req_addr != 4))
      $fatal(1, "Younger load was not requested after the store");
    d_req_ready = 1'b1;
    tick();
    d_resp_valid = 1'b1;
    tick();
    d_resp_valid = 1'b0;
    repeat (12) tick();
    if ((memory_requests != 3) ||
        (dut.u_id_ex_stage.u_tomasulo.rf_i.rf_q[2] !== 32'h0000_1234) ||
        (dut.u_id_ex_stage.u_tomasulo.rf_i.rf_q[3] !== 32'd7))
      $fatal(1, "Ordered memory program did not retire the expected results");
    $display("PASS: fetch holds and retries after a full ROB");
    $display("PASS: busy memory FU retains the next queued operation");
    $display("PASS: dependent instruction waits for its load result");
    $display("PASS: ordered cache requests tolerate stalls while independent ALU executes");
    $finish;
  end
endmodule
