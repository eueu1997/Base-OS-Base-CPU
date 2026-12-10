// -----------------------------------------------------------------------------
// Module      : tomasulo_ROB
// File        : tomasulo_ROB.sv
// Author      : Eugenio Ressa
// Date        : 2026-12-10
// Version     : v1.0
//
// Functionality
// - Tracks issued instructions and commits completed results in order.
// -----------------------------------------------------------------------------
module tomasulo_ROB #
  (
    parameter int ROB_SIZE = 8,
    parameter int FUNC_UNIT_N = 8
  ) (
    input logic                           clk_i,
    input logic                           rst_i,
    // Issuing register destination
    input logic [4:0]                     reg_dest_i,
    input logic                           issue_valid_i,
    // Position in ROB of issued instruction
    output logic [$clog2(ROB_SIZE)-1 : 0] rob_pos_o,
    // Data to commit from ROB to RF
    output logic [4:0]                    rdest_commit_o,
    output logic [31:0]                   rvalue_commit_o,
    output logic [$clog2(ROB_SIZE)-1 : 0] rob_pos_commit_o,
    output logic                          ren_commit_o,
    // Tuples {ROB destination,value} from all the FU
    input logic  [FUNC_UNIT_N -1 : 0][$clog2(ROB_SIZE) -1 : 0]           rdest_i,
    input logic  [FUNC_UNIT_N -1 : 0][31:0]                              rvalue_i,
    input logic  [FUNC_UNIT_N -1 : 0]                                    ren_i

    // Internal ROB storage and pointers
    // It's capable of sampling results from multiple functional units simultaneously.
    // It commit one instruction at a time

  );
  logic [ROB_SIZE-1:0] [4:0]   dest_rob_s;
  logic [ROB_SIZE-1:0] [31:0]  value_rob_s;
  logic [ROB_SIZE-1:0]         spec_rob_s;
  logic [ROB_SIZE-1:0]         commit_rob_s;
  logic                      rob_full_s;


  logic [$clog2(ROB_SIZE)-1 : 0] first_p_s, last_p_s;

  // The tail identifies the ROB entry allocated by the instruction currently
  // presented for issue. Keep it combinational so the RS captures this tag on
  // the same edge that the ROB allocates the entry.
  assign rob_pos_o = last_p_s;

  always_comb begin
    if (($clog2(ROB_SIZE)'(last_p_s + 1) == first_p_s))
        rob_full_s = 1'b1;
      else
        rob_full_s = 1'b0;
  end
  // new entry from instruction fetch
  always_ff @(posedge clk_i or negedge rst_i)begin

    if (!rst_i)begin
      dest_rob_s <= '0;
      value_rob_s <= '0;
      spec_rob_s <= '0;
      commit_rob_s <= '0;
      last_p_s <= '0;
    end else begin
      if(issue_valid_i && !rob_full_s) begin // If ROB is full, we cannot accept new instruction
        dest_rob_s[last_p_s] <= reg_dest_i;
        commit_rob_s[last_p_s] <= 1'b0;
        last_p_s <= last_p_s + 1 ;
      end
      for ( int i = 0; i< FUNC_UNIT_N ; i++)begin
        if(ren_i[i])begin // If FU has completed an instruction, we can write the result in the ROB and set the flag to commit
          value_rob_s[rdest_i[i]] <=rvalue_i[i];
          commit_rob_s[rdest_i[i]] <= 1'b1;
        end
        if(commit_rob_s[($clog2(ROB_SIZE)'(first_p_s-1))]) begin // Clean the commit flag after 1 cc, to avoid committing the same instruction multiple times
          // Reset commit signal after 1 cc
          commit_rob_s[($clog2(ROB_SIZE)'(first_p_s-1))] <= 1'b0;
        end
      end
    end
  end
  // Data valid to commit
  always_ff @(posedge clk_i or negedge rst_i)begin
    if (!rst_i) begin
      first_p_s <= '0;
      rdest_commit_o <= '0;
      rvalue_commit_o <= '0;
      ren_commit_o <= 1'b0;
      rob_pos_commit_o <= '0;
    end else begin
      if(commit_rob_s[first_p_s]) begin
        rdest_commit_o <= dest_rob_s[first_p_s];
        rvalue_commit_o <= value_rob_s[first_p_s];
        rob_pos_commit_o <= first_p_s;
        ren_commit_o <= 1'b1;
        first_p_s <= first_p_s + 1'b1;
      end else
        ren_commit_o <= 1'b0;
    end
  end

  // data coming from FUs

endmodule