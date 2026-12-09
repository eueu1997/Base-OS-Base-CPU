module riscv_inorder_top_legacy #(
  parameter int IMEM_WORDS = 1024,
  parameter int LINE_WORDS = 8,
  parameter int LINE_LENGTH = 2**LINE_WORDS,
  parameter string IMEM_HEX_FILE = ""
) (
  input logic clk_i,
  input logic rst_ni,
  input logic en_i,
  output logic illegal_instr_o
);
  riscv_top #(
    .USE_OOO(1'b0),
    .IMEM_WORDS(IMEM_WORDS),
    .LINE_WORDS(LINE_WORDS),
    .LINE_LENGTH(LINE_LENGTH),
    .IMEM_HEX_FILE(IMEM_HEX_FILE)
  ) u_top (
    .clk_i(clk_i),
    .rst_ni(rst_ni),
    .en_i(en_i),
    .illegal_instr_o(illegal_instr_o)
  );
endmodule
