`timescale 1ns/1ps

module riscv_inorder_id_ex_stage_pkg_tb;
  import riscv_instr_pkg::*;

  localparam time CLK_PERIOD = 10ns;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic valid = 1'b0;
  logic [31:0] pc = '0;
  logic [31:0] instr = '0;
  logic [31:0] rs1_data = '0;
  logic [31:0] rs2_data = '0;

  logic wb_valid;
  logic [4:0] wb_rd;
  logic [31:0] wb_data;
  logic wb_we;
  logic pc_redirect_valid;
  logic [31:0] pc_redirect_addr;
  logic illegal_instr;
  logic mem_req;
  logic [31:0] mem_addr;
  logic mem_we;
  logic [1:0] mem_width;
  logic mem_sign_ext;
  logic [31:0] mem_wdata;
  logic load_valid;
  logic [4:0] load_rd;

  riscv_id_ex_stage u_dut (
    .clk_i(clk),
    .rst_ni(rst_n),
    .valid_i(valid),
    .hold_i(1'b0),
    .pc_i(pc),
    .instr_i(instr),
    .rs1_data_i(rs1_data),
    .rs2_data_i(rs2_data),
    .wb_valid_o(wb_valid),
    .wb_rd_o(wb_rd),
    .wb_data_o(wb_data),
    .wb_we_o(wb_we),
    .pc_redirect_valid_o(pc_redirect_valid),
    .pc_redirect_addr_o(pc_redirect_addr),
    .illegal_instr_o(illegal_instr),
    .mem_req_o(mem_req),
    .mem_addr_o(mem_addr),
    .mem_we_o(mem_we),
    .mem_width_o(mem_width),
    .mem_sign_ext_o(mem_sign_ext),
    .mem_wdata_o(mem_wdata),
    .load_valid_o(load_valid),
    .load_rd_o(load_rd)
  );

  always #(CLK_PERIOD / 2) clk = ~clk;

  task automatic issue(
    input logic [31:0] instruction,
    input logic [31:0] source1,
    input logic [31:0] source2,
    input logic [31:0] instruction_pc
  );
    begin
      @(negedge clk);
      instr = instruction;
      rs1_data = source1;
      rs2_data = source2;
      pc = instruction_pc;
      valid = 1'b1;
      @(posedge clk);
      #1;
    end
  endtask

  initial begin
    repeat (2) @(negedge clk);
    rst_n = 1'b1;

    issue(encode_i(-12'sd3, 5'd1, `RISCV_FUNCT3_ADD_SUB, 5'd3,
                   `RISCV_OPCODE_OP_IMM), 32'd5, '0, 32'h1000);
    if (!wb_we || (wb_rd != 5'd3) || (wb_data != 32'd2) || illegal_instr)
      $fatal(1, "ADDI decode/execute failed");

    issue(encode_r(`RISCV_FUNCT7_BASE, 5'd2, 5'd1,
                   `RISCV_FUNCT3_ADD_SUB, 5'd4, `RISCV_OPCODE_OP),
          32'd7, 32'd6, 32'h1004);
    if (!wb_we || (wb_rd != 5'd4) || (wb_data != 32'd13) || illegal_instr)
      $fatal(1, "ADD decode/execute failed");

    issue(encode_u(20'h12345, 5'd5, `RISCV_OPCODE_LUI), '0, '0, 32'h1008);
    if (!wb_we || (wb_rd != 5'd5) || (wb_data != 32'h1234_5000) || illegal_instr)
      $fatal(1, "LUI decode/execute failed");

    issue(encode_b(13'sd8, 5'd2, 5'd1, `RISCV_FUNCT3_BEQ,
                   `RISCV_OPCODE_BRANCH), 32'd9, 32'd9, 32'h100c);
    if (!pc_redirect_valid || (pc_redirect_addr != 32'h1014) || illegal_instr)
      $fatal(1, "BEQ decode/redirect failed");

    issue(encode_j(21'sd12, 5'd6, `RISCV_OPCODE_JAL), '0, '0, 32'h1010);
    if (!pc_redirect_valid || (pc_redirect_addr != 32'h101c) ||
        !wb_we || (wb_rd != 5'd6) || (wb_data != 32'h1014) || illegal_instr)
      $fatal(1, "JAL decode/redirect failed");

    issue(encode_s(-12'sd4, 5'd2, 5'd1, `RISCV_FUNCT3_SW,
                   `RISCV_OPCODE_STORE), 32'h200, 32'hdead_beef, 32'h1014);
    if (!mem_req || !mem_we || (mem_addr != 32'h1fc) ||
        (mem_width != 2'b10) || (mem_wdata != 32'hdead_beef) || illegal_instr)
      $fatal(1, "SW decode/address failed");

    issue(encode_i(12'sd8, 5'd1, `RISCV_FUNCT3_LW, 5'd7,
                   `RISCV_OPCODE_LOAD), 32'h100, '0, 32'h1018);
    if (!mem_req || mem_we || (mem_addr != 32'h108) ||
        (mem_width != 2'b10) || mem_sign_ext || !load_valid ||
        (load_rd != 5'd7) || illegal_instr)
      $fatal(1, "LW decode/address failed");

    issue(encode_i(12'd0, 5'd0, `RISCV_FUNCT3_ECALL, 5'd0, `RISCV_OPCODE_SYSTEM),
          '0, '0, 32'h101c);
    if (!illegal_instr || wb_we)
      $fatal(1, "Unsupported SYSTEM instruction was not rejected");

    $display("PASS: in-order instruction package integration checks completed");
    $finish;
  end
endmodule
