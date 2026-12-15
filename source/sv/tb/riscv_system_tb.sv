`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// Module      : riscv_system_tb
// File        : riscv_system_tb.sv
// Author      : Eugenio Ressa
// Date        : 2026-12-10
// Version     : v1.0
//
// Functionality
// - Runs independent programs from backing RAM on either processor core.
// - Checks architectural results, control flow and cache/RAM transactions.
// -----------------------------------------------------------------------------
module riscv_system_tb #(
  parameter bit USE_OOO = 1'b0
);
  import riscv_instr_pkg::*;

  localparam logic [31:0] NOP = 32'h0000_0013;
  localparam logic [31:0] DATA_ADDR = 32'h0000_0400;
  localparam int PROGRAM_WORDS = 256;
  localparam int CASE_CYCLES = 180;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic illegal_instr;
  logic [31:0] pc_probe, issue_pc, redirect_addr;
  logic issue_valid, redirect_valid, commit_valid;
  logic [4:0] commit_rd;
  wire [31:0] rf_probe [0:31];

  int program_size;
  logic [31:0] end_pc;
  bit [PROGRAM_WORDS-1:0] issued;
  bit [PROGRAM_WORDS-1:0] pc_seen;
  bit [31:0] written;
  bit illegal_seen, bus_error_seen, cache_response_seen, cache_error_seen;
  int redirects;
  logic [31:0] last_redirect;
  int data_writes, data_load_requests, second_load_reads, reload_reads;
  bit cache_hit_data_addr;
  int checks = 0;
  int failures = 0;
  string vcd_file;

  initial begin
    if ($value$plusargs("vcd=%s", vcd_file)) begin
      $dumpfile(vcd_file);
      $dumpvars(0, riscv_system_tb);
    end
  end

  riscv_top #(.USE_OOO(USE_OOO)) u_dut (
    .clk_i(clk), .rst_ni(rst_n), .en_i(1'b1),
    .illegal_instr_o(illegal_instr)
  );

  generate
    if (USE_OOO) begin : gen_ooo_probe
      assign pc_probe = u_dut.gen_ooo_core.u_core.u_if_stage.pc_q;
      assign issue_pc = u_dut.gen_ooo_core.u_core.if_pc_q;
      assign issue_valid = u_dut.gen_ooo_core.u_core.u_id_ex_stage.valid_i;
      assign redirect_valid = u_dut.gen_ooo_core.u_core.id_pc_redirect_valid_q;
      assign redirect_addr = u_dut.gen_ooo_core.u_core.id_pc_redirect_addr_q;
      assign commit_valid = u_dut.gen_ooo_core.u_core.u_id_ex_stage.u_tomasulo.commit_valid_o;
      assign commit_rd = u_dut.gen_ooo_core.u_core.u_id_ex_stage.u_tomasulo.commit_rd_o;
      for (genvar r = 0; r < 32; r++) begin : gen_rf
        assign rf_probe[r] = u_dut.gen_ooo_core.u_core.u_id_ex_stage.u_tomasulo.rf_i.rf_q[r];
      end
    end else begin : gen_io_probe
      assign pc_probe = u_dut.gen_inorder_core.u_core.u_if_stage.pc_q;
      assign issue_pc = u_dut.gen_inorder_core.u_core.if_pc_q;
      assign issue_valid = u_dut.gen_inorder_core.u_core.u_id_ex_stage.valid_i &&
                           !u_dut.gen_inorder_core.u_core.mem_stall;
      assign redirect_valid = u_dut.gen_inorder_core.u_core.id_pc_redirect_valid_q;
      assign redirect_addr = u_dut.gen_inorder_core.u_core.id_pc_redirect_addr_q;
      assign commit_valid = u_dut.gen_inorder_core.u_core.wb_rf_we;
      assign commit_rd = u_dut.gen_inorder_core.u_core.wb_rf_waddr;
      for (genvar r = 0; r < 32; r++) begin : gen_rf
        assign rf_probe[r] = u_dut.gen_inorder_core.u_core.u_regfile.rf_q[r];
      end
    end
  endgenerate

  always #5ns clk = ~clk;

  always @(posedge clk) begin
    if (!rst_n) begin
      issued = '0;
      pc_seen = '0;
      written = '0;
      illegal_seen = 1'b0;
      bus_error_seen = 1'b0;
      cache_response_seen = 1'b0;
      cache_error_seen = 1'b0;
      redirects = 0;
      last_redirect = '0;
      data_writes = 0;
      data_load_requests = 0;
      second_load_reads = 0;
      reload_reads = 0;
      cache_hit_data_addr = 1'b0;
    end else begin
      if (pc_probe < PROGRAM_WORDS * 4)
        pc_seen[pc_probe[31:2]] = 1'b1;
      if (issue_valid && issue_pc < PROGRAM_WORDS * 4)
        issued[issue_pc[31:2]] = 1'b1;
      if (commit_valid && commit_rd != 0)
        written[commit_rd] = 1'b1;
      if (illegal_instr)
        illegal_seen = 1'b1;
      if (redirect_valid && redirect_addr != end_pc) begin
        redirects++;
        last_redirect = redirect_addr;
      end
      if (u_dut.d_cache_if.req_valid && u_dut.d_cache_if.req_ready &&
          !u_dut.d_cache_if.req_write && u_dut.d_cache_if.req_addr == DATA_ADDR)
        data_load_requests++;
      if (u_dut.u_memory_subsystem.u_dcache_ctrl.ram_rd_ack &&
          u_dut.u_memory_subsystem.u_dcache_ctrl.ahb_haddr_q == DATA_ADDR) begin
        if (u_dut.u_memory_subsystem.d_ahb_if.ahb_hresp_i)
          bus_error_seen = 1'b1;
        if (data_load_requests == 2)
          second_load_reads++;
        if (data_load_requests >= 1 && data_writes > 0)
          reload_reads++;
      end
      if (u_dut.d_cache_if.resp_valid && u_dut.d_cache_if.resp_ready) begin
        cache_response_seen = 1'b1;
        if (u_dut.d_cache_if.resp_error)
          cache_error_seen = 1'b1;
      end
      if (u_dut.u_memory_subsystem.u_dcache_ctrl.ram_wr_ack &&
          u_dut.u_memory_subsystem.u_dcache_ctrl.ahb_haddr_q == DATA_ADDR)
        data_writes++;
      if (u_dut.u_memory_subsystem.u_dcache_ctrl.dc_en &&
          !u_dut.u_memory_subsystem.u_dcache_ctrl.dc_we &&
          u_dut.u_memory_subsystem.u_dcache_ctrl.dc_addr == DATA_ADDR &&
          data_load_requests == 1 &&
          u_dut.u_memory_subsystem.u_dcache_ctrl.dc_hit)
        cache_hit_data_addr = 1'b1;
    end
  end

  task automatic put_word(input int unsigned addr, input logic [31:0] value);
    int unsigned line_index, lane;
    line_index = addr >> 5;
    lane = (addr >> 2) & 7;
    if (!u_dut.u_memory_subsystem.u_ahb_ram_slave.u_ram.ram_sparse.exists(line_index))
      u_dut.u_memory_subsystem.u_ahb_ram_slave.u_ram.ram_sparse[line_index] = '0;
    u_dut.u_memory_subsystem.u_ahb_ram_slave.u_ram.ram_sparse[line_index][lane*32 +: 32] = value;
  endtask

  function automatic logic [31:0] ram_word(input int unsigned addr);
    int unsigned line_index, lane;
    line_index = addr >> 5;
    lane = (addr >> 2) & 7;
    if (u_dut.u_memory_subsystem.u_ahb_ram_slave.u_ram.ram_sparse.exists(line_index))
      return u_dut.u_memory_subsystem.u_ahb_ram_slave.u_ram.ram_sparse[line_index][lane*32 +: 32];
    return '0;
  endfunction

  task automatic begin_case;
    @(negedge clk);
    rst_n = 1'b0;
    u_dut.u_memory_subsystem.u_ahb_ram_slave.u_ram.ram_sparse.delete();
    for (int i = 0; i < PROGRAM_WORDS; i++)
      put_word(i * 4, NOP);
    program_size = 0;
    repeat (3) @(negedge clk);
  endtask

  task automatic emit(input logic [31:0] instr);
    if (program_size >= PROGRAM_WORDS - 1)
      $fatal(1, "Test program exceeds RAM program window");
    put_word(program_size * 4, instr);
    program_size++;
  endtask

  task automatic run_case;
    end_pc = program_size * 4;
    emit(encode_j(21'sd0, 5'd0, `RISCV_OPCODE_JAL));
    rst_n = 1'b1;
    repeat (CASE_CYCLES) @(negedge clk);
  endtask

  task automatic report(
    input string name, input string inputs,
    input logic [31:0] expected, input logic [31:0] actual,
    input bit prerequisites
  );
    bit pass;
    pass = prerequisites && (actual === expected);
    checks++;
    if (!pass) failures++;
    $display("[%s] %s | input: %s | expected=%08h actual=%08h | prerequisites=%0b",
             pass ? "PASS" : "FAIL", name, inputs, expected, actual, prerequisites);
  endtask

  task automatic check_reg(
    input string name, input string inputs, input int instr_index,
    input int rd, input logic [31:0] expected
  );
    report(name, inputs, expected, rf_probe[rd],
           issued[instr_index] && ((rd == 0) || written[rd]));
  endtask

  task automatic check_control(
    input string name, input string inputs, input int instruction_index,
    input bit taken, input logic [31:0] target
  );
    report({name, " redirect"}, inputs, taken ? target : 32'hffff_ffff,
           redirects == 0 ? 32'hffff_ffff : last_redirect,
           issued[instruction_index] && (taken ? (redirects == 1) : (redirects == 0)));
    report({name, " PC"}, inputs, target,
           pc_seen[target >> 2] ? target : 32'hffff_ffff,
           issued[instruction_index] && issued[target >> 2]);
  endtask

  task automatic load_case(input string name, input logic [2:0] funct3,
                           input logic signed [11:0] offset,
                           input logic [31:0] expected);
    begin_case();
    put_word(DATA_ADDR, 32'h80ff_817f);
    emit(encode_i(12'sh400, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(offset, 5'd1, funct3, 5'd3, `RISCV_OPCODE_LOAD));
    run_case();
    check_reg(name, $sformatf("RAM[0x400]=80ff817f offset=%0d rd=x3", offset),
              1, 3, expected);
  endtask

  task automatic partial_store_case(input string name, input logic [2:0] funct3,
                                    input logic signed [11:0] offset,
                                    input logic signed [11:0] value,
                                    input logic [31:0] expected);
    begin_case();
    put_word(DATA_ADDR, 32'hffff_ffff);
    emit(encode_i(12'sh400, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(value, 5'd0, 3'b000, 5'd2, `RISCV_OPCODE_OP_IMM));
    emit(encode_s(offset, 5'd2, 5'd1, funct3, `RISCV_OPCODE_STORE));
    emit(encode_i(12'sd0, 5'd1, 3'b010, 5'd3, `RISCV_OPCODE_LOAD));
    run_case();
    check_reg(name, $sformatf("RAM[0x400]=ffffffff store=%03h offset=%0d; LW",
                              value, offset), 3, 3, expected);
  endtask

  task automatic alu_r(input string name, input logic [6:0] funct7,
                       input logic [2:0] funct3, input logic [31:0] expected);
    begin_case();
    emit(encode_i(-12'sd8, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sd3, 5'd0, 3'b000, 5'd2, `RISCV_OPCODE_OP_IMM));
    emit(encode_r(funct7, 5'd2, 5'd1, funct3, 5'd3, `RISCV_OPCODE_OP));
    run_case();
    check_reg(name, "rs1=-8 rs2=3 rd=x3", 2, 3, expected);
  endtask

  task automatic alu_i(input string name, input logic [2:0] funct3,
                       input logic signed [11:0] imm, input logic [31:0] expected);
    begin_case();
    emit(encode_i(-12'sd8, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(imm, 5'd1, funct3, 5'd3, `RISCV_OPCODE_OP_IMM));
    run_case();
    check_reg(name, $sformatf("rs1=-8 imm=0x%03h rd=x3", imm), 1, 3, expected);
  endtask

  task automatic branch_case(input string name, input logic [2:0] funct3,
                             input logic signed [11:0] a, b, input bit taken);
    string inputs;
    inputs = $sformatf("rs1=%0d rs2=%0d offset=12 taken=%0b", a, b, taken);
    begin_case();
    emit(encode_i(a, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(b, 5'd0, 3'b000, 5'd2, `RISCV_OPCODE_OP_IMM));
    emit(encode_b(13'sd12, 5'd2, 5'd1, funct3, `RISCV_OPCODE_BRANCH));
    emit(encode_i(12'sd85, 5'd0, 3'b000, 5'd5, `RISCV_OPCODE_OP_IMM));
    emit(NOP);
    emit(encode_i(12'sd7, 5'd0, 3'b000, 5'd6, `RISCV_OPCODE_OP_IMM));
    run_case();
    check_control(name, inputs, 2, taken, 32'd20);
    report({name, " wrong-path"}, inputs, taken ? 32'd0 : 32'd85, rf_probe[5],
           issued[2] && issued[5] && (taken || written[5]));
    check_reg({name, " target"}, inputs, 5, 6, 32'd7);
  endtask

  initial begin
    #1ns;
    $display("=== RISC-V system tests: USE_OOO=%0d ===", USE_OOO);
    alu_r("ADD",  7'h00, 3'b000, 32'hffff_fffb);
    alu_r("SUB",  7'h20, 3'b000, 32'hffff_fff5);
    alu_r("SLL",  7'h00, 3'b001, 32'hffff_ffc0);
    alu_r("SLT",  7'h00, 3'b010, 32'd1);
    alu_r("SLTU", 7'h00, 3'b011, 32'd0);
    alu_r("XOR",  7'h00, 3'b100, 32'hffff_fffb);
    alu_r("SRL",  7'h00, 3'b101, 32'h1fff_ffff);
    alu_r("SRA",  7'h20, 3'b101, 32'hffff_ffff);
    alu_r("OR",   7'h00, 3'b110, 32'hffff_fffb);
    alu_r("AND",  7'h00, 3'b111, 32'd0);

    alu_i("ADDI",  3'b000, 12'sd3, 32'hffff_fffb);
    alu_i("SLTI",  3'b010, 12'sd3, 32'd1);
    alu_i("SLTIU", 3'b011, 12'sd3, 32'd0);
    alu_i("XORI",  3'b100, 12'sd3, 32'hffff_fffb);
    alu_i("ORI",   3'b110, 12'sd3, 32'hffff_fffb);
    alu_i("ANDI",  3'b111, 12'sd3, 32'd0);
    alu_i("SLLI",  3'b001, 12'sd3, 32'hffff_ffc0);
    alu_i("SRLI",  3'b101, 12'sd3, 32'h1fff_ffff);
    alu_i("SRAI",  3'b101, 12'sh403, 32'hffff_ffff);

    begin_case();
    emit(encode_u(20'h12345, 5'd3, `RISCV_OPCODE_LUI));
    emit(encode_u(20'h00001, 5'd4, `RISCV_OPCODE_AUIPC));
    run_case();
    check_reg("LUI", "imm=0x12345 rd=x3", 0, 3, 32'h1234_5000);
    check_reg("AUIPC", "pc=4 imm=0x1000 rd=x4", 1, 4, 32'h0000_1004);
    report("U-type sequential PC", "LUI at 0; AUIPC at 4", 32'd8,
           pc_seen[2] ? 32'd8 : 32'hffff_ffff, issued[0] && issued[1]);
    report("U-type no redirect", "LUI at 0; AUIPC at 4", 32'd0,
           32'(redirects), issued[0] && issued[1]);

    begin_case();
    emit(encode_j(21'sd12, 5'd3, `RISCV_OPCODE_JAL));
    emit(encode_i(12'sd85, 5'd0, 3'b000, 5'd5, `RISCV_OPCODE_OP_IMM));
    emit(NOP);
    emit(encode_i(12'sd7, 5'd0, 3'b000, 5'd6, `RISCV_OPCODE_OP_IMM));
    run_case();
    check_control("JAL", "pc=0 offset=12", 0, 1'b1, 32'd12);
    check_reg("JAL link", "pc=0 rd=x3", 0, 3, 32'd4);
    report("JAL wrong-path", "skipped write x5=85", 32'd0, rf_probe[5], issued[0] && issued[3]);

    begin_case();
    emit(encode_i(12'sd17, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sd0, 5'd1, 3'b000, 5'd3, `RISCV_OPCODE_JALR));
    emit(encode_i(12'sd85, 5'd0, 3'b000, 5'd5, `RISCV_OPCODE_OP_IMM));
    emit(NOP);
    emit(encode_i(12'sd7, 5'd0, 3'b000, 5'd6, `RISCV_OPCODE_OP_IMM));
    run_case();
    check_control("JALR", "pc=4 rs1=17 imm=0", 1, 1'b1, 32'd16);
    check_reg("JALR link", "pc=4 rd=x3", 1, 3, 32'd8);
    report("JALR wrong-path", "skipped write x5=85", 32'd0, rf_probe[5], issued[1] && issued[4]);

    branch_case("BEQ taken",     3'b000,  4,  4, 1);
    branch_case("BEQ not taken", 3'b000,  4,  3, 0);
    branch_case("BNE taken",     3'b001,  4,  3, 1);
    branch_case("BNE not taken", 3'b001,  4,  4, 0);
    branch_case("BLT taken",     3'b100, -1,  1, 1);
    branch_case("BLT not taken", 3'b100,  1, -1, 0);
    branch_case("BGE taken",     3'b101,  1, -1, 1);
    branch_case("BGE not taken", 3'b101, -1,  1, 0);
    branch_case("BLTU taken",    3'b110,  1, -1, 1);
    branch_case("BLTU not taken",3'b110, -1,  1, 0);
    branch_case("BGEU taken",    3'b111, -1,  1, 1);
    branch_case("BGEU not taken",3'b111,  1, -1, 0);

    begin_case();
    emit(encode_i(12'sd5, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sd3, 5'd1, 3'b000, 5'd2, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sd4, 5'd2, 3'b000, 5'd3, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sd1, 5'd5, 3'b000, 5'd4, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sd9, 5'd0, 3'b000, 5'd5, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sd7, 5'd0, 3'b000, 5'd6, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sd11, 5'd0, 3'b000, 5'd6, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sd1, 5'd6, 3'b000, 5'd7, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sd99, 5'd0, 3'b000, 5'd0, `RISCV_OPCODE_OP_IMM));
    run_case();
    check_reg("RAW chain", "x1=5; x2=x1+3; x3=x2+4", 2, 3, 32'd12);
    check_reg("WAR reader", "x4=x5+1 before x5=9", 3, 4, 32'd1);
    check_reg("WAR writer", "x5=9", 4, 5, 32'd9);
    check_reg("WAW youngest", "x6=7; x6=11", 6, 6, 32'd11);
    check_reg("WAW consumer", "x7=x6+1", 7, 7, 32'd12);
    check_reg("x0 immutable", "ADDI x0,x0,99", 8, 0, 32'd0);

    begin_case();
    for (int i = 1; i <= 12; i++)
      emit(encode_i(12'(i), 5'd0, 3'b000, 5'(i), `RISCV_OPCODE_OP_IMM));
    run_case();
    for (int i = 1; i <= 12; i++)
      check_reg($sformatf("issue/retire capacity x%0d", i),
                $sformatf("12 consecutive independent ADDI; x%0d=%0d", i, i),
                i - 1, i, 32'(i));

    begin_case();
    emit(encode_i(12'sd3, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(-12'sd1, 5'd1, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_b(-13'sd4, 5'd0, 5'd1, 3'b001, `RISCV_OPCODE_BRANCH));
    emit(encode_i(12'sd1, 5'd1, 3'b000, 5'd3, `RISCV_OPCODE_OP_IMM));
    run_case();
    report("backward branch PC", "x1=3; decrement; BNE x1,x0,-4",
           32'd4, redirects > 0 ? last_redirect : 32'hffff_ffff,
           issued[2] && issued[3] && pc_seen[1] && redirects >= 2);
    check_reg("backward branch completion", "3 iterations; x3=x1+1", 3, 3, 32'd1);

    load_case("LB isolated",  3'b000, 12'sd1, 32'hffff_ff81);
    load_case("LBU isolated", 3'b100, 12'sd1, 32'h0000_0081);
    load_case("LH isolated",  3'b001, 12'sd2, 32'hffff_80ff);
    load_case("LHU isolated", 3'b101, 12'sd2, 32'h0000_80ff);
    load_case("LW isolated",  3'b010, 12'sd0, 32'h80ff_817f);
    partial_store_case("SB isolated", 3'b000, 12'sd1, 12'sh012, 32'hffff_12ff);
    partial_store_case("SH isolated", 3'b001, 12'sd2, 12'sh345, 32'h0345_ffff);

    begin_case();
    put_word(DATA_ADDR, 32'h1234_5678);
    emit(encode_i(12'sh404, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(-12'sd4, 5'd1, 3'b010, 5'd3, `RISCV_OPCODE_LOAD));
    run_case();
    check_reg("LW negative offset", "x1=0x404; LW x3,-4(x1); RAM[0x400]=12345678",
              1, 3, 32'h1234_5678);

    begin_case();
    put_word(DATA_ADDR, 32'h80ff_817f);
    emit(encode_i(12'sh400, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sd1, 5'd1, 3'b000, 5'd3, `RISCV_OPCODE_LOAD));
    emit(encode_i(12'sd1, 5'd1, 3'b100, 5'd4, `RISCV_OPCODE_LOAD));
    emit(encode_i(12'sd2, 5'd1, 3'b001, 5'd5, `RISCV_OPCODE_LOAD));
    emit(encode_i(12'sd2, 5'd1, 3'b101, 5'd6, `RISCV_OPCODE_LOAD));
    emit(encode_i(12'sd0, 5'd1, 3'b010, 5'd7, `RISCV_OPCODE_LOAD));
    emit(encode_i(12'sd1, 5'd7, 3'b000, 5'd8, `RISCV_OPCODE_OP_IMM));
    run_case();
    check_reg("LB", "RAM[0x401]=0x81 signed", 1, 3, 32'hffff_ff81);
    check_reg("LBU", "RAM[0x401]=0x81 unsigned", 2, 4, 32'h0000_0081);
    check_reg("LH", "RAM[0x402]=0x80ff signed", 3, 5, 32'hffff_80ff);
    check_reg("LHU", "RAM[0x402]=0x80ff unsigned", 4, 6, 32'h0000_80ff);
    check_reg("LW", "RAM[0x400]=0x80ff817f", 5, 7, 32'h80ff_817f);
    check_reg("load-use hazard", "x8=LW(x1)+1", 6, 8, 32'h80ff_8180);

    begin_case();
    emit(encode_i(12'sh400, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sh123, 5'd0, 3'b000, 5'd2, `RISCV_OPCODE_OP_IMM));
    emit(encode_s(12'sd0, 5'd2, 5'd1, 3'b010, `RISCV_OPCODE_STORE));
    emit(encode_i(12'sd0, 5'd1, 3'b010, 5'd4, `RISCV_OPCODE_LOAD));
    emit(encode_s(12'sd32, 5'd2, 5'd1, 3'b010, `RISCV_OPCODE_STORE));
    emit(encode_s(12'sd64, 5'd2, 5'd1, 3'b010, `RISCV_OPCODE_STORE));
    emit(encode_s(12'sd96, 5'd2, 5'd1, 3'b010, `RISCV_OPCODE_STORE));
    emit(encode_s(12'sd128, 5'd2, 5'd1, 3'b010, `RISCV_OPCODE_STORE));
    emit(encode_i(12'sd0, 5'd1, 3'b010, 5'd5, `RISCV_OPCODE_LOAD));
    run_case();
    check_reg("SW then cache LW", "SW 0x123 to 0x400; LW x4", 3, 4, 32'h123);
    report("D-cache hit", "load after SW at 0x400", 32'd1, {31'd0, cache_hit_data_addr}, issued[3]);
    report("dirty eviction writeback", "five same-set SW; victim 0x400", 32'h123,
           ram_word(DATA_ADDR), issued[7] && (data_writes > 0));
    check_reg("reload evicted word", "LW x5 from 0x400 after eviction", 8, 5, 32'h123);
    report("RAM refill observed", "read 0x400 after writeback", 32'd1,
           {31'd0, (reload_reads > 0)}, issued[8] && (data_writes > 0));

    begin_case();
    emit(encode_i(12'sh400, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sh123, 5'd0, 3'b000, 5'd2, `RISCV_OPCODE_OP_IMM));
    emit(encode_s(12'sd0, 5'd2, 5'd1, 3'b010, `RISCV_OPCODE_STORE));
    emit(encode_s(12'sd32, 5'd2, 5'd1, 3'b010, `RISCV_OPCODE_STORE));
    emit(encode_s(12'sd64, 5'd2, 5'd1, 3'b010, `RISCV_OPCODE_STORE));
    emit(encode_s(12'sd96, 5'd2, 5'd1, 3'b010, `RISCV_OPCODE_STORE));
    emit(encode_i(12'sd0, 5'd1, 3'b010, 5'd4, `RISCV_OPCODE_LOAD));
    emit(encode_s(12'sd128, 5'd2, 5'd1, 3'b010, `RISCV_OPCODE_STORE));
    emit(encode_i(12'sd1, 5'd0, 3'b000, 5'd5, `RISCV_OPCODE_OP_IMM));
    run_case();
    check_reg("LRU refresh read", "SW A,B,C,D; read A", 6, 4, 32'h123);
    report("LRU keeps recently read A", "SW A,B,C,D; read A; SW E", 32'd0,
           ram_word(DATA_ADDR), issued[7] && issued[8] &&
           written[4] && rf_probe[4] == 32'h123 && written[5] && rf_probe[5] == 32'd1);
    report("LRU evicts B", "SW A,B,C,D; read A; SW E", 32'h123,
           ram_word(DATA_ADDR + 32), issued[7] && issued[8] &&
           written[4] && rf_probe[4] == 32'h123 && written[5] && rf_probe[5] == 32'd1);
    check_reg("LRU sequence completed", "marker following SW E", 8, 5, 32'd1);

    begin_case();
    emit(encode_i(12'sh400, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(-12'sd1, 5'd0, 3'b000, 5'd2, `RISCV_OPCODE_OP_IMM));
    emit(encode_s(12'sd0, 5'd2, 5'd1, 3'b010, `RISCV_OPCODE_STORE));
    emit(encode_i(12'sd18, 5'd0, 3'b000, 5'd2, `RISCV_OPCODE_OP_IMM));
    emit(encode_s(12'sd1, 5'd2, 5'd1, 3'b000, `RISCV_OPCODE_STORE));
    emit(encode_i(12'sh345, 5'd0, 3'b000, 5'd2, `RISCV_OPCODE_OP_IMM));
    emit(encode_s(12'sd2, 5'd2, 5'd1, 3'b001, `RISCV_OPCODE_STORE));
    emit(encode_i(12'sd0, 5'd1, 3'b010, 5'd3, `RISCV_OPCODE_LOAD));
    run_case();
    check_reg("SB and SH merge", "SW ffffffff; SB 12 at +1; SH 0345 at +2", 7, 3, 32'h0345_12ff);

    begin_case();
    emit(encode_i(12'sh400, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sd5, 5'd0, 3'b000, 5'd2, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sd9, 5'd0, 3'b000, 5'd3, `RISCV_OPCODE_OP_IMM));
    emit(encode_s(12'sd0, 5'd2, 5'd1, 3'b010, `RISCV_OPCODE_STORE));
    emit(encode_s(12'sd0, 5'd3, 5'd1, 3'b010, `RISCV_OPCODE_STORE));
    emit(encode_i(12'sd0, 5'd1, 3'b010, 5'd4, `RISCV_OPCODE_LOAD));
    run_case();
    check_reg("back-to-back store ordering", "SW 5; SW 9; LW from 0x400", 5, 4, 32'd9);

    begin_case();
    put_word(DATA_ADDR, 32'h1234_5678);
    emit(encode_i(12'sh400, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sd0, 5'd1, 3'b010, 5'd3, `RISCV_OPCODE_LOAD));
    emit(encode_i(12'sd0, 5'd1, 3'b010, 5'd4, `RISCV_OPCODE_LOAD));
    run_case();
    check_reg("first read miss", "RAM[0x400]=12345678", 1, 3, 32'h1234_5678);
    check_reg("second read after refill", "LW same address twice", 2, 4, 32'h1234_5678);
    report("read-miss allocation", "second load of 0x400 must not read RAM",
           32'd0, second_load_reads,
           issued[1] && issued[2] && written[3] && written[4] && data_load_requests >= 2);

    begin_case();
    put_word(28, 32'h1234_5678);
    emit(encode_i(12'sd28, 5'd0, 3'b010, 5'd3, `RISCV_OPCODE_LOAD));
    run_case();
    check_reg("cold zero-tag valid bit", "RAM[0x1c]=12345678; cache reset", 0, 3, 32'h1234_5678);

    begin_case();
    put_word(DATA_ADDR, 32'h123);
    emit(encode_i(12'sh400, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sh05a, 5'd0, 3'b000, 5'd2, `RISCV_OPCODE_OP_IMM));
    emit(encode_b(13'sd12, 5'd0, 5'd0, 3'b000, `RISCV_OPCODE_BRANCH));
    emit(encode_s(12'sd0, 5'd2, 5'd1, 3'b010, `RISCV_OPCODE_STORE));
    emit(NOP);
    emit(encode_i(12'sd0, 5'd1, 3'b010, 5'd3, `RISCV_OPCODE_LOAD));
    run_case();
    check_reg("wrong-path store suppressed",
              "RAM[0x400]=123; taken BEQ skips SW 0x5a", 5, 3, 32'h123);

    begin_case();
    put_word(DATA_ADDR, 32'h1234_5678);
    emit(encode_i(12'sh400, 5'd0, 3'b000, 5'd1, `RISCV_OPCODE_OP_IMM));
    emit(encode_i(12'sd0, 5'd1, 3'b010, 5'd3, `RISCV_OPCODE_LOAD));
    force u_dut.u_memory_subsystem.d_ahb_if.ahb_hresp_i = 1'b1;
    run_case();
    release u_dut.u_memory_subsystem.d_ahb_if.ahb_hresp_i;
    report("AHB error propagation", "HRESP=ERROR on read of 0x400", 32'd1,
           {31'd0, cache_error_seen}, issued[1] && bus_error_seen && cache_response_seen);

    begin_case();
    emit(32'h0000_0073);
    run_case();
    report("unsupported ECALL", "instruction=00000073", 32'd1,
           {31'd0, illegal_seen}, issued[0]);

    $display("=== SUMMARY: USE_OOO=%0d checks=%0d passed=%0d failed=%0d ===",
             USE_OOO, checks, checks - failures, failures);
    if (vcd_file != "")
      $dumpflush;
    if (failures != 0)
      $fatal(1, "%0d system checks failed", failures);
    $finish;
  end
endmodule
