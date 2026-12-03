`timescale 1ns/1ps

module riscv_id_ex_stage_selfcheck_tb;
  localparam time CLK_PERIOD = 10ns;
  localparam logic [31:0] NOP = 32'h00000013;
  localparam int REGISTER_TIMEOUT = 80;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic valid = 1'b0;
  logic [31:0] instr = NOP;
  logic [31:0] pc = 32'h00001000;
  logic pc_redirect_valid;
  logic [31:0] pc_redirect_addr;
  logic illegal_instr;
  logic load_valid;
  logic [4:0] load_rd;
  logic [31:0] next_pc = 32'h00001000;
  logic [31:0] last_issued_pc;

  riscv_id_ex_stage u_dut (
    .clk_i(clk),
    .rst_ni(rst_n),
    .valid_i(valid),
    .hold_i(1'b0),
    .pc_i(pc),
    .instr_i(instr),
    .pc_redirect_valid_o(pc_redirect_valid),
    .pc_redirect_addr_o(pc_redirect_addr),
    .illegal_instr_o(illegal_instr),
    .load_valid_o(load_valid),
    .load_rd_o(load_rd)
  );

  always #(CLK_PERIOD / 2) clk = ~clk;

  initial begin
    $dumpfile("riscv_id_ex_stage_selfcheck_tb.vcd");
    $dumpvars(0, riscv_id_ex_stage_selfcheck_tb);
  end

  function automatic logic [31:0] enc_i(
    input integer signed imm,
    input logic [4:0] rs1,
    input logic [2:0] funct3,
    input logic [4:0] rd,
    input logic [6:0] opcode
  );
    enc_i = {imm[11:0], rs1, funct3, rd, opcode};
  endfunction

  function automatic logic [31:0] enc_r(
    input logic [6:0] funct7,
    input logic [4:0] rs2,
    input logic [4:0] rs1,
    input logic [2:0] funct3,
    input logic [4:0] rd
  );
    enc_r = {funct7, rs2, rs1, funct3, rd, 7'b0110011};
  endfunction

  function automatic logic [31:0] enc_s(
    input integer signed imm,
    input logic [4:0] rs2,
    input logic [4:0] rs1,
    input logic [2:0] funct3
  );
    enc_s = {imm[11:5], rs2, rs1, funct3, imm[4:0], 7'b0100011};
  endfunction

  function automatic logic [31:0] enc_b(
    input integer signed offset,
    input logic [4:0] rs2,
    input logic [4:0] rs1,
    input logic [2:0] funct3
  );
    enc_b = {offset[12], offset[10:5], rs2, rs1, funct3,
             offset[4:1], offset[11], 7'b1100011};
  endfunction

  function automatic logic [31:0] enc_j(
    input integer signed offset,
    input logic [4:0] rd
  );
    enc_j = {offset[20], offset[10:1], offset[11], offset[19:12],
             rd, 7'b1101111};
  endfunction

  task automatic reset_case;
    begin
      @(negedge clk);
      rst_n = 1'b0;
      valid = 1'b0;
      instr = NOP;
      pc = 32'h00001000;
      repeat (3) @(negedge clk);
      next_pc = 32'h00001000;
      rst_n = 1'b1;
    end
  endtask

  task automatic issue(input logic [31:0] instruction);
    begin
      @(negedge clk);
      instr = instruction;
      valid = 1'b1;
      pc = next_pc;
      last_issued_pc = next_pc;
      next_pc = next_pc + 32'd4;
      @(posedge clk);
      #1;
    end
  endtask

  task automatic nop_cycle;
    begin
      @(negedge clk);
      instr = NOP;
      valid = 1'b0;
      pc = next_pc;
      next_pc = next_pc + 32'd4;
      @(posedge clk);
      #1;
    end
  endtask

  task automatic wait_for_register(
    input logic [4:0] register_index,
    input logic [31:0] expected,
    input string test_name
  );
    integer cycles;
    bit found;
    begin
      cycles = 0;
      found = 1'b0;
      while ((cycles < REGISTER_TIMEOUT) && !found) begin
        nop_cycle();
        cycles = cycles + 1;
        found = (u_dut.u_tomasulo.rf_i.rf_q[register_index] === expected);
      end
      if (!found) begin
        $display("FAIL: %s | x%0d expected=%08h got=%08h after %0d cycles",
                 test_name, register_index, expected,
                 u_dut.u_tomasulo.rf_i.rf_q[register_index], cycles);
        $fatal(1, "Register check failed");
      end else begin
        $display("PASS: %s | x%0d expected=%08h got=%08h after %0d cycles",
                 test_name, register_index, expected,
                 u_dut.u_tomasulo.rf_i.rf_q[register_index], cycles);
      end
    end
  endtask

  task automatic check_redirect(input logic [31:0] expected, input string test_name);
    begin
      if ((pc_redirect_valid !== 1'b1) || (pc_redirect_addr !== expected)) begin
        $display("FAIL: %s | expected valid=1 addr=%08h got valid=%b addr=%08h",
                 test_name, expected, pc_redirect_valid, pc_redirect_addr);
        $fatal(1, "Redirect check failed");
      end else begin
        $display("PASS: %s | expected valid=1 addr=%08h got valid=%b addr=%08h",
                 test_name, expected, pc_redirect_valid, pc_redirect_addr);
      end
    end
  endtask

  initial begin
    reset_case();

    issue(enc_i(8, 5'd0, 3'b000, 5'd1, 7'b0010011));
    issue(enc_i(2, 5'd0, 3'b000, 5'd2, 7'b0010011));
    issue(enc_r(7'b0000000, 5'd2, 5'd1, 3'b000, 5'd3)); // ADD x3, x1, x2
    issue(enc_r(7'b0100000, 5'd2, 5'd1, 3'b000, 5'd4)); // SUB x4, x1, x2
    issue(enc_r(7'b0000000, 5'd2, 5'd2, 3'b001, 5'd5)); // SLL x5, x2, x2
    issue(enc_r(7'b0000000, 5'd2, 5'd1, 3'b100, 5'd6)); // XOR x6, x1, x2
    issue(enc_r(7'b0000000, 5'd1, 5'd2, 3'b010, 5'd7)); // SLT x7, x2, x1
    wait_for_register(5'd3, 32'd10, "ADD FU");
    wait_for_register(5'd4, 32'd6, "SUB FU");
    wait_for_register(5'd5, 32'd8, "SHIFT FU");
    wait_for_register(5'd6, 32'd10, "BITWISE FU");
    wait_for_register(5'd7, 32'd1, "COMPARE FU");

    reset_case();
    issue(enc_i(5, 5'd0, 3'b000, 5'd1, 7'b0010011)); // x1 = 5
    issue(enc_i(3, 5'd1, 3'b000, 5'd2, 7'b0010011)); // x2 = x1 + 3
    issue(enc_i(4, 5'd2, 3'b000, 5'd3, 7'b0010011)); // x3 = x2 + 4
    wait_for_register(5'd1, 32'd5, "RAW chain first result");
    wait_for_register(5'd2, 32'd8, "RAW chain second result");
    wait_for_register(5'd3, 32'd12, "RAW chain final result");

    reset_case();
    issue(enc_i(1, 5'd5, 3'b000, 5'd4, 7'b0010011)); // reads old x5 = 0
    issue(enc_i(9, 5'd0, 3'b000, 5'd5, 7'b0010011)); // later write to x5
    wait_for_register(5'd4, 32'd1, "WAR reader");
    wait_for_register(5'd5, 32'd9, "WAR writer");

    reset_case();
    issue(enc_i(7, 5'd0, 3'b000, 5'd6, 7'b0010011));  // first write x6
    issue(enc_i(11, 5'd0, 3'b000, 5'd6, 7'b0010011)); // younger write x6
    issue(enc_i(1, 5'd6, 3'b000, 5'd7, 7'b0010011));  // reads youngest x6
    wait_for_register(5'd6, 32'd11, "WAW youngest write");
    wait_for_register(5'd7, 32'd12, "WAW dependent read");

    reset_case();
    issue(enc_i(4, 5'd0, 3'b000, 5'd1, 7'b0010011));
    issue(enc_i(4, 5'd0, 3'b000, 5'd2, 7'b0010011));
    wait_for_register(5'd2, 32'd4, "branch operands");
    issue(enc_b(8, 5'd2, 5'd1, 3'b000)); // BEQ x1, x2, +8
    check_redirect(last_issued_pc + 32'd8, "taken BEQ");

    reset_case();
    issue(enc_j(12, 5'd5));
    check_redirect(last_issued_pc + 32'd12, "JAL");
    wait_for_register(5'd5, last_issued_pc + 32'd4, "JAL link");

    reset_case();
    issue(enc_i(256, 5'd0, 3'b000, 5'd1, 7'b0010011));
    wait_for_register(5'd1, 32'h00000100, "JALR base");
    issue(enc_i(3, 5'd1, 3'b000, 5'd6, 7'b1100111));
    check_redirect(32'h00000102, "JALR clears target bit zero");
    wait_for_register(5'd6, last_issued_pc + 32'd4, "JALR link");

    reset_case();
    issue(enc_i(256, 5'd0, 3'b000, 5'd1, 7'b0010011)); // base address
    issue(enc_i(90, 5'd0, 3'b000, 5'd2, 7'b0010011));  // data
    wait_for_register(5'd2, 32'd90, "memory operands");
    issue(enc_s(0, 5'd2, 5'd1, 3'b010)); // SW x2, 0(x1)
    issue(enc_i(0, 5'd1, 3'b010, 5'd3, 7'b0000011)); // LW x3, 0(x1)
    if ((load_valid !== 1'b1) || (load_rd !== 5'd3)) begin
      $display("FAIL: LW output | expected valid=1 rd=x3 got valid=%b rd=x%0d",
               load_valid, load_rd);
      $fatal(1, "Load output check failed");
    end else begin
      $display("PASS: LW output | expected valid=1 rd=x3 got valid=%b rd=x%0d",
               load_valid, load_rd);
    end
    wait_for_register(5'd3, 32'd90, "MEMORY load after store");

    if (illegal_instr !== 1'b0) begin
      $display("FAIL: illegal instruction | expected=0 got=%b", illegal_instr);
      $fatal(1, "Unexpected illegal instruction");
    end else begin
      $display("PASS: illegal instruction | expected=0 got=%b", illegal_instr);
    end

    $display("PASS: all self-checks completed");
    $finish;
  end
endmodule
