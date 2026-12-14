`timescale 1ns/1ps

module riscv_id_ex_stage_selfcheck_tb;
  import riscv_instr_pkg::*;

  localparam time CLK_PERIOD = 10ns;
  localparam logic [31:0] NOP = 32'h00000013;
  localparam int REGISTER_TIMEOUT = 80;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic valid = 1'b0;
  logic issue_ready;
  logic [31:0] instr = NOP;
  logic [31:0] pc = 32'h00001000;
  logic pc_redirect_valid;
  logic [31:0] pc_redirect_addr;
  logic illegal_instr;
  logic load_valid;
  logic [4:0] load_rd;
  logic [31:0] next_pc = 32'h00001000;
  logic [31:0] last_issued_pc;
  riscv_cache_if d_cache_if();
  logic d_resp_valid_q;
  logic [31:0] d_resp_data_q;
  logic [31:0] memory_model [0:255];

  assign d_cache_if.req_ready = 1'b1;
  assign d_cache_if.resp_valid = d_resp_valid_q;
  assign d_cache_if.resp_rdata = d_resp_data_q;
  assign d_cache_if.resp_error = 1'b0;
  assign d_cache_if.stall = 1'b0;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      d_resp_valid_q <= 1'b0;
      d_resp_data_q <= '0;
      for (int word_index = 0; word_index < 256; word_index++)
        memory_model[word_index] <= '0;
    end else begin
      if (d_resp_valid_q && d_cache_if.resp_ready)
        d_resp_valid_q <= 1'b0;
      if (d_cache_if.req_valid && d_cache_if.req_ready) begin
        d_resp_valid_q <= 1'b1;
        if (d_cache_if.req_write) begin
          memory_model[d_cache_if.req_addr[9:2]] <= d_cache_if.req_wdata;
          d_resp_data_q <= '0;
        end else begin
          d_resp_data_q <= memory_model[d_cache_if.req_addr[9:2]];
        end
      end

    end
  end

  riscv_id_ex_stage u_dut (
    .clk_i(clk),
    .rst_ni(rst_n),
    .valid_i(valid),
    .issue_ready_o(issue_ready),
    .hold_i(1'b0),
    .pc_i(pc),
    .instr_i(instr),
    .pc_redirect_valid_o(pc_redirect_valid),
    .pc_redirect_addr_o(pc_redirect_addr),
    .illegal_instr_o(illegal_instr),
    .load_valid_o(load_valid),
    .load_rd_o(load_rd),
    .d_cache_if(d_cache_if)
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
    enc_i = encode_i(imm[11:0], rs1, funct3, rd, opcode);
  endfunction

  function automatic logic [31:0] enc_r(
    input logic [6:0] funct7,
    input logic [4:0] rs2,
    input logic [4:0] rs1,
    input logic [2:0] funct3,
    input logic [4:0] rd
  );
    enc_r = encode_r(funct7, rs2, rs1, funct3, rd, `RISCV_OPCODE_OP);
  endfunction

  function automatic logic [31:0] enc_s(
    input integer signed imm,
    input logic [4:0] rs2,
    input logic [4:0] rs1,
    input logic [2:0] funct3
  );
    enc_s = encode_s(imm[11:0], rs2, rs1, funct3, `RISCV_OPCODE_STORE);
  endfunction

  function automatic logic [31:0] enc_b(
    input integer signed offset,
    input logic [4:0] rs2,
    input logic [4:0] rs1,
    input logic [2:0] funct3
  );
    enc_b = encode_b(offset[12:0], rs2, rs1, funct3, `RISCV_OPCODE_BRANCH);
  endfunction

  function automatic logic [31:0] enc_j(
    input integer signed offset,
    input logic [4:0] rd
  );
    enc_j = encode_j(offset[20:0], rd, `RISCV_OPCODE_JAL);
  endfunction

  task automatic check_instruction_package;
    riscv_instr_fields_t fields;
    begin
      fields = decode_r(encode_r(`RISCV_FUNCT7_SUB_SRA, 5'd3, 5'd2,
                                 `RISCV_FUNCT3_ADD_SUB, 5'd1, `RISCV_OPCODE_OP));
      if ((fields[RISCV_FIELD_OPCODE][6:0] != `RISCV_OPCODE_OP) ||
          (fields[RISCV_FIELD_RD][4:0] != 5'd1) ||
          (fields[RISCV_FIELD_RS1][4:0] != 5'd2) ||
          (fields[RISCV_FIELD_RS2][4:0] != 5'd3) ||
          (fields[RISCV_FIELD_FUNCT7][6:0] != `RISCV_FUNCT7_SUB_SRA))
        $fatal(1, "R-type encoder/decoder check failed");

      fields = decode_i(encode_i(-12'sd12, 5'd2, `RISCV_FUNCT3_ADD_SUB,
                                 5'd1, `RISCV_OPCODE_OP_IMM));
      if (fields[RISCV_FIELD_IMM] != 32'hffff_fff4)
        $fatal(1, "I-type immediate decode check failed");

      fields = decode_s(encode_s(-12'sd16, 5'd3, 5'd2, `RISCV_FUNCT3_SW,
                                 `RISCV_OPCODE_STORE));
      if (fields[RISCV_FIELD_IMM] != 32'hffff_fff0)
        $fatal(1, "S-type immediate decode check failed");

      fields = decode_b(encode_b(13'sd8, 5'd3, 5'd2, `RISCV_FUNCT3_BEQ,
                                 `RISCV_OPCODE_BRANCH));
      if (fields[RISCV_FIELD_IMM] != 32'd8)
        $fatal(1, "B-type immediate decode check failed");

      fields = decode_u(encode_u(20'hab_cde, 5'd1, `RISCV_OPCODE_LUI));
      if (fields[RISCV_FIELD_IMM] != 32'habcd_e000)
        $fatal(1, "U-type immediate decode check failed");

      fields = decode_j(encode_j(-21'sd4, 5'd1, `RISCV_OPCODE_JAL));
      if (fields[RISCV_FIELD_IMM] != 32'hffff_fffc)
        $fatal(1, "J-type immediate decode check failed");
    end
  endtask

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
    int wait_cycles;
    begin
      @(negedge clk);
      instr = instruction;
      valid = 1'b1;
      pc = next_pc;
      wait_cycles = 0;
      #1;
      while (!issue_ready && (wait_cycles < REGISTER_TIMEOUT)) begin
        @(negedge clk);
        wait_cycles++;
        #1;
      end
      if (!issue_ready)
        $fatal(1, "Timed out waiting to issue instruction %h", instruction);
      last_issued_pc = next_pc;
      next_pc = next_pc + 32'd4;
      @(posedge clk);
      #1;
      valid = 1'b0;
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

  task automatic wait_for_load(input logic [4:0] expected_rd);
    integer cycles;
    bit found;
    begin
      cycles = 0;
      found = 1'b0;
      while ((cycles < REGISTER_TIMEOUT) && !found) begin
        @(posedge clk);
        #1;
        found = (load_valid && (load_rd == expected_rd));
        cycles++;
      end
      if (!found)
        $fatal(1, "Load metadata for x%0d was not presented", expected_rd);
    end
  endtask

  task automatic check_redirect(input logic [31:0] expected, input string test_name);
    int cycles;
    begin
      cycles = 0;
      while (!pc_redirect_valid && (cycles < REGISTER_TIMEOUT)) begin
        nop_cycle();
        cycles++;
      end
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
    check_instruction_package();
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
    wait_for_load(5'd3);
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
