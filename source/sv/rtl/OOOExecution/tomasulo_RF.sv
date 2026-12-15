// -----------------------------------------------------------------------------
// Module      : tomasulo_RF
// File        : tomasulo_RF.sv
// Author      : Eugenio Ressa
// Date        : 2026-12-10
// Version     : v1.0
//
// Functionality
// - Provides the register file and register renaming state for Tomasulo execution.
// -----------------------------------------------------------------------------
module tomasulo_RF #(
  parameter int ROB_SIZE = 8
)
(
  input logic                   clk_i,
  input logic                   rst_ni,
  input logic                   rst_rat_i,  // Reset signal for RAT after missprediction of branch
  input logic [4:0]             rsource1_issue_i,  // Register source 1 during issue phase
  input logic [4:0]             rsource2_issue_i,  // Register source 2 during issue phase
  input logic [4:0]             rdest_issue_i,     // Register destination to be saved in RAT with rob_inst
  input logic                   we_issue_i,
  input logic [$clog2(ROB_SIZE)-1 : 0]  rob_inst_issue_i,       // ROB position of register destination of issuing instruction
  input logic [4:0]             rdest_commit_i,    // Register destination of committing instruction
  input logic [31:0]            value_commit_i,    // Register value of committing instruction
  input logic [$clog2(ROB_SIZE)-1 : 0]  rob_inst_commit_i, // ROB position of committing instruction
  input logic                   we_commit_i,       // Write enable of committing instruction
  output logic [31:0]           rsource1_value_o,
  output logic [31:0]           rsource2_value_o,
  output logic [$clog2(ROB_SIZE)-1:0] rsource1_rob_o,
  output logic [$clog2(ROB_SIZE)-1:0] rsource2_rob_o,
  output logic                  rsource1_en_o,
  output logic                  rsource2_en_o
);

  // Integer register file storage (x0..x31).
  logic [31:0]                           rat_en_s;
  logic [31:0][$clog2(ROB_SIZE)-1 : 0]   rat_q ;
  logic [31:0][31:0]                     rf_q ;
  integer i;

  // Read operands combinationally from the instruction being issued. The RS
  // samples these values, availability bits and the current ROB tag together.
  always_comb begin
    rsource1_value_o = '0;
    rsource2_value_o = '0;
    rsource1_rob_o = '0;
    rsource2_rob_o = '0;
    rsource1_en_o = 1'b0;
    rsource2_en_o = 1'b0;

    if (rst_ni) begin
      if (rsource1_issue_i == 5'd0) begin
        rsource1_en_o = 1'b1;
      end else if (!rat_en_s[rsource1_issue_i]) begin
        rsource1_value_o = rf_q[rsource1_issue_i];
        rsource1_en_o = 1'b1;
      end else if (we_commit_i &&
                   (rdest_commit_i == rsource1_issue_i) &&
                   (rat_q[rsource1_issue_i] == rob_inst_commit_i)) begin
        rsource1_value_o = value_commit_i;
        rsource1_en_o = 1'b1;
      end else begin
        rsource1_rob_o = rat_q[rsource1_issue_i];
      end

      if (rsource2_issue_i == 5'd0) begin
        rsource2_en_o = 1'b1;
      end else if (!rat_en_s[rsource2_issue_i]) begin
        rsource2_value_o = rf_q[rsource2_issue_i];
        rsource2_en_o = 1'b1;
      end else if (we_commit_i &&
                   (rdest_commit_i == rsource2_issue_i) &&
                   (rat_q[rsource2_issue_i] == rob_inst_commit_i)) begin
        rsource2_value_o = value_commit_i;
        rsource2_en_o = 1'b1;
      end else begin
        rsource2_rob_o = rat_q[rsource2_issue_i];
      end
    end
  end


  // Synchronous register/RAT writes and reset initialization.
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      for (i = 0; i < 32; i = i + 1) begin
        rf_q[i] <= 32'h0000_0000;
      end
      rat_q <= '{default: '0};
      rat_en_s <= '0;
    end else begin
      if (we_commit_i) begin
        if (rdest_commit_i != 5'd0)
          rf_q[rdest_commit_i] <= value_commit_i;
        else
          rf_q[rdest_commit_i] <= '0;
      end
      if (rst_rat_i) begin
        rat_q <= '{default: '0};
        rat_en_s <= '0;
      end else begin
        if (we_issue_i) begin
          rat_q[rdest_issue_i] <= rob_inst_issue_i;
          rat_en_s[rdest_issue_i] <= 1'b1;
        end
        if (we_commit_i && (rdest_commit_i != 5'd0) &&
            (rat_q[rdest_commit_i] == rob_inst_commit_i) &&
            !(we_issue_i && (rdest_issue_i == rdest_commit_i)))
          rat_en_s[rdest_commit_i] <= 1'b0;
      end
    end
  end



endmodule