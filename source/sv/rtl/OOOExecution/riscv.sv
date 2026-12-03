module riscv # (
  parameter int LINE_WORDS = 8,
  parameter int LINE_LENGTH = 2**LINE_WORDS,
  parameter int MEMORY_BYTES = 4096,
  parameter logic [31:0] MEMORY_BASE_ADDR = 32'h0000_0000
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  output logic        illegal_instr_o,

  // Read-only AHB-Lite master port toward the system bus (instruction fetch).
  output logic [31:0] ahb_haddr_o,
  output logic [1:0]  ahb_htrans_o,
  output logic        ahb_hwrite_o,
  output logic [2:0]  ahb_hsize_o,
  input  logic [LINE_LENGTH-1:0] ahb_hrdata_i,
  input  logic        ahb_hready_i,
  input  logic        ahb_hresp_i,

  // Legacy data AHB-Lite port; OOO memory accesses use the internal model.
  output logic [31:0] dahb_haddr_o,
  output logic [1:0]  dahb_htrans_o,
  output logic        dahb_hwrite_o,
  output logic [2:0]  dahb_hsize_o,
  output logic [LINE_LENGTH-1:0] dahb_hwdata_o,
  input  logic [LINE_LENGTH-1:0] dahb_hrdata_i,
  input  logic        dahb_hready_i,
  input  logic        dahb_hresp_i
);

  import riscv_instr_pkg::*;

  // IF stage outputs.
  logic        if_valid_q;
  logic [31:0] if_pc_q;
  logic [31:0] if_instr_q;

  // Source addresses for the load-use interlock.
  logic [4:0] rs1_addr;
  logic [4:0] rs2_addr;
  riscv_instr_fields_t if_instr_fields_s;
  logic        load_use_stall;

  logic        id_pc_redirect_valid_q;
  logic [31:0] id_pc_redirect_addr_q;

  logic        load_valid_q;
  logic [4:0]  load_rd_q;

  // IF stage: compute instruction address and sequential next PC.
  riscv_if_stage #(
    .LINE_WORDS    (LINE_WORDS),
    .LINE_LENGTH   (LINE_LENGTH)
  ) u_if_stage (
    .clk_i               (clk_i),               // Core clock domain for IF/ID stage registers.
    .rst_ni              (rst_ni),               // Active-low reset for IF stage state.
    .pc_redirect_valid_i (id_pc_redirect_valid_q), // Registered branch/jump redirect request from ID/EX stage.
    .pc_redirect_addr_i  (id_pc_redirect_addr_q),  // Registered branch/jump redirect target from ID/EX stage.
    .stall_i             (load_use_stall),
    .flush_i             (id_pc_redirect_valid_q & if_valid_q), // Flush IF/ID register on taken branch/jump from ID/EX.
    .if_valid_o          (if_valid_q),           // Registered IF/ID valid consumed by ID/EX stage.
    .if_pc_o             (if_pc_q),              // Registered IF/ID PC consumed by ID/EX stage.
    .if_instr_o          (if_instr_q),           // Registered IF/ID instruction consumed by ID/EX stage.
    .ahb_haddr_o         (ahb_haddr_o),          // Instruction fetch AHB-Lite address phase, passed through to top.
    .ahb_htrans_o        (ahb_htrans_o),         // Instruction fetch AHB-Lite transfer type, passed through to top.
    .ahb_hwrite_o        (ahb_hwrite_o),         // Tied low: instruction fetch is read-only.
    .ahb_hsize_o         (ahb_hsize_o),          // Instruction fetch AHB-Lite transfer size (word).
    .ahb_hrdata_i        (ahb_hrdata_i),         // Instruction fetch AHB-Lite read data from the system bus.
    .ahb_hready_i        (ahb_hready_i),         // Instruction fetch AHB-Lite transfer-done/wait-state input.
    .ahb_hresp_i         (ahb_hresp_i)           // Instruction fetch AHB-Lite response (not evaluated in v1).
  );

  assign if_instr_fields_s = decode_r(if_instr_q);
  assign rs1_addr = if_instr_fields_s[RISCV_FIELD_RS1][4:0];
  assign rs2_addr = if_instr_fields_s[RISCV_FIELD_RS2][4:0];

  // Load-use interlock: stall one cycle when a load destination is consumed
  // by the instruction currently held in IF/ID.
  assign load_use_stall = load_valid_q & (load_rd_q != 5'd0) &
                          ((load_rd_q == rs1_addr) | (load_rd_q == rs2_addr));


  // ID/EX stage: decode and execute minimal RV32I operations.
  riscv_id_ex_stage #(
    .MEMORY_BYTES(MEMORY_BYTES),
    .MEMORY_BASE_ADDR(MEMORY_BASE_ADDR)
  ) u_id_ex_stage (
    .clk_i              (clk_i),                  // Core clock for stage output registers.
    .rst_ni             (rst_ni),                 // Active-low reset for ID/EX outputs.
    .hold_i             (1'b0),
    .valid_i            (if_valid_q & ~load_use_stall & ~id_pc_redirect_valid_q), // Kill wrong-path instruction on redirect and inject bubble on load-use interlock.
    .pc_i               (if_pc_q),                // IF/ID PC used by AUIPC/JAL/JALR/BRANCH address generation.
    .instr_i            (if_instr_q),             // IF/ID instruction word to decode.
    .pc_redirect_valid_o(id_pc_redirect_valid_q), // Registered branch/jump redirect request to top-level PC logic.
    .pc_redirect_addr_o (id_pc_redirect_addr_q),  // Registered redirect target address to top-level PC logic.
    .illegal_instr_o    (illegal_instr_o),        // Registered illegal-instruction flag exported at top level.
    // Load-use interlock interface
    .load_valid_o       (load_valid_q),           // Active load marker for the interlock.
    .load_rd_o          (load_rd_q)               // Load destination compared with the next instruction's sources.
  );

  assign dahb_haddr_o = '0;
  assign dahb_htrans_o = 2'b00;
  assign dahb_hwrite_o = 1'b0;
  assign dahb_hsize_o = '0;
  assign dahb_hwdata_o = '0;

endmodule
