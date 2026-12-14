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
import riscv_instr_pkg::*;
module tomasulo_ROB #
  (
    parameter int ROB_SIZE = 8,
    parameter int FUNC_UNIT_N = 8,
    parameter int FU_BRANCH = 5,
    parameter int FU_JUMP = 6
  ) (
    input logic                           clk_i,
    input logic                           rst_i,
    // Issuing register destination
    input logic [4:0]                     reg_dest_i,
    input logic [31:0]                    instr_i,
    input logic                           issue_valid_i,
    input riscv_instr_class_t             instr_class_i,
    input logic                           branch_taken_i,
    // Position in ROB of issued instruction
    output logic [$clog2(ROB_SIZE)-1 : 0] rob_pos_o,
    // Data to commit from ROB to RF
    output logic [4:0]                    rdest_commit_o,
    output logic [31:0]                   rvalue_commit_o,
    output logic [$clog2(ROB_SIZE)-1 : 0] rob_pos_commit_o,
    output logic                          ren_commit_o,
    output riscv_instr_class_t            instr_class_o,
    // Tuples {ROB destination,value} from all the FU
    input logic  [FUNC_UNIT_N -1 : 0][$clog2(ROB_SIZE) -1 : 0]           rdest_i,
    input logic  [FUNC_UNIT_N -1 : 0][31:0]                              rvalue_i,
    input logic  [FUNC_UNIT_N -1 : 0]                                    ren_i

    // Internal ROB storage and pointers
    // It's capable of sampling results from multiple functional units simultaneously.
    // It commit one instruction at a time

  );
    

  logic               [ROB_SIZE-1:0] [4:0]        dest_rob_s;
  logic               [ROB_SIZE-1:0] [31:0]       value_rob_s;
  logic               [ROB_SIZE-1:0]              commit_rob_s;

  riscv_instr_class_t [ROB_SIZE-1:0]              instr_class_rob_s;
  // Branch taken status for each ROB entry: 1 if the branch was taken, 0 otherwise
  logic               [ROB_SIZE-1:0]              branch_rob_s;
  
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
      commit_rob_s <= '0;
      last_p_s <= '0;
      branch_rob_s <= '0;
      instr_class_rob_s <= '0;
    end else begin
      if ((commit_rob_s[first_p_s]) && (instr_class_rob_s[first_p_s] == RISCV_INSTR_CLASS_CONTROL) && (branch_rob_s[first_p_s])) begin
        // Branch is taken, reset the ROB pointer to start 
        dest_rob_s <= '0;
        value_rob_s <= '0;
        commit_rob_s <= '0;
        last_p_s <= '0;
        branch_rob_s <= '0;
        instr_class_rob_s <= '0;
      end else if(issue_valid_i && !rob_full_s) begin // If ROB is full, we cannot accept new instruction
        dest_rob_s[last_p_s] <= reg_dest_i;
        commit_rob_s[last_p_s] <= 1'b0;
        last_p_s <= last_p_s + 1 ;
        // Save type of instruction : control, register or memory
        instr_class_rob_s[last_p_s] <= instr_class_i;
      end
      for ( int i = 0; i< FUNC_UNIT_N ; i++)begin
        if(ren_i[i])begin // If FU has completed an instruction, we can write the result in the ROB and set the flag to commit
          value_rob_s[rdest_i[i]] <=rvalue_i[i];
          commit_rob_s[rdest_i[i]] <= 1'b1; // TODO: check if this should consider both the operand
          // If the branch FU has completed, update the branch taken status in the ROB
          if (ren_i[FU_BRANCH]) 
            branch_rob_s[rdest_i[i]] <= branch_taken_i;
          else if (ren_i[FU_JUMP]) 
            branch_rob_s[rdest_i[i]] <= 1'b1;
          else
            branch_rob_s[rdest_i[i]] <= 1'b0;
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
      if(commit_rob_s[first_p_s]) begin // If the instruction at the head of the ROB is ready to commit
        // Out the destination register and its value for commit
        rdest_commit_o <= dest_rob_s[first_p_s];
        rvalue_commit_o <= value_rob_s[first_p_s];
        rob_pos_commit_o <= first_p_s;
        instr_class_o <= instr_class_rob_s[first_p_s];
        // Check if the instruction is a branch and is taken
        if (instr_class_rob_s[first_p_s] == RISCV_INSTR_CLASS_CONTROL)begin
          if(branch_rob_s[first_p_s]) begin
            // Branch is taken, reset the ROB pointer to start and commit the new PC computed in FU
            first_p_s <= '0;
            ren_commit_o <= 1'b1;
          end else begin
            // Branch is not taken, continue with the next instruction and not commit new PC
            first_p_s <= first_p_s + 1'b1;
            ren_commit_o <= 1'b0;
          end
        end else begin
          ren_commit_o <= 1'b1;
          first_p_s <= first_p_s + 1'b1;
        end
      end else
        ren_commit_o <= 1'b0;
    end
  end

endmodule