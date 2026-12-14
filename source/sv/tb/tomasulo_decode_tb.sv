`timescale 1ns/1ps

module tomasulo_decode_tb;
  import riscv_instr_pkg::*;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic [31:0] instr;
  logic issue_valid = 1'b1;
  logic [7:0] fu_ready = '1;
  logic [7:0][31:0] result_value = '0;
  logic [7:0] result_en = '0;
  logic illegal_instr;
  wire [7:0] rs_load;
  int check_count = 0;

  tomasulo_top dut (
    .clk_i(clk),
    .rst_i(rst_n),
    .instr_i(instr),
    .pc_i('0),
    .issue_valid_i(issue_valid),
    .issue_ready_o(),
    .fu_ready_i(fu_ready),
    .instr_o(),
    .pc_o(),
    .commit_valid_o(),
    .commit_rd_o(),
    .commit_value_o(),
    .source_value1_to_fu_o(),
    .source_value2_to_fu_o(),
    .destination_o(),
    .fu_en_o(),
    .illegal_instr_o(illegal_instr),
    .result_value_i(result_value),
    .result_dest_i('0),
    .result_en_i(result_en),
    .jump_target_i('0)
  );

  for (genvar rs_index = 0; rs_index < 8; rs_index++) begin : gen_observe
    assign rs_load[rs_index] = dut.gen_rs[rs_index].rs_i.instr_load_i;
  end

  task automatic check(input logic [31:0] instruction, input logic [7:0] expected);
    riscv_instr_class_t expected_class;
    instr = instruction;
    #1;
    if ((rs_load !== expected) || (illegal_instr !== (expected == 8'h00)))
      $fatal(1, "instr=%h RS loads=%h expected=%h illegal=%b",
             instruction, rs_load, expected, illegal_instr);
    if (expected == 8'h00)
      expected_class = RISCV_INSTR_CLASS_NONE;
    else if ((expected == 8'h20) || (expected == 8'h40))
      expected_class = RISCV_INSTR_CLASS_CONTROL;
    else if (instruction[6:0] == `RISCV_OPCODE_STORE)
      expected_class = RISCV_INSTR_CLASS_STORE;
    else
      expected_class = RISCV_INSTR_CLASS_REGISTER;
    if (dut.rob_i.instr_class_i !== expected_class)
      $fatal(1, "instr=%h ROB class=%0d expected=%0d",
             instruction, dut.rob_i.instr_class_i, expected_class);
    check_count++;
  endtask

  task automatic check_rob_branch_detection;
    logic [2:0] branch_funct3 [6] = '{3'b000, 3'b001, 3'b100,
                                      3'b101, 3'b110, 3'b111};
    for (int i = 0; i < 6; i++) begin
      instr = {7'b0, 5'd2, 5'd1, branch_funct3[i], 5'b0, 7'b1100011};
      #1;
      if (dut.rob_i.branch_issue_s !== 1'b1)
        $fatal(1, "ROB failed to detect branch funct3=%b", branch_funct3[i]);
    end
    instr = 32'h002081b3;
    #1;
    if (dut.rob_i.branch_issue_s !== 1'b0)
      $fatal(1, "ROB detected ADD as a branch");
    instr = 32'h008001ef;
    #1;
    if (dut.rob_i.branch_issue_s !== 1'b0)
      $fatal(1, "ROB detected JAL as a branch");
    instr = 32'h0020a463;
    #1;
    if (dut.rob_i.branch_issue_s !== 1'b0)
      $fatal(1, "ROB detected reserved branch funct3=010");
    instr = 32'h0020b463;
    #1;
    if (dut.rob_i.branch_issue_s !== 1'b0)
      $fatal(1, "ROB detected reserved branch funct3=011");
    instr = 32'h00208463;
    issue_valid = 1'b0;
    #1;
    if (dut.rob_i.branch_issue_s !== 1'b0)
      $fatal(1, "ROB detected a branch without a valid issue");
    if (dut.rob_i.instr_class_i !== RISCV_INSTR_CLASS_NONE)
      $fatal(1, "Invalid issue received an instruction class");
    issue_valid = 1'b1;
  endtask

  task automatic check_branch_feedback;
    for (int taken = 0; taken < 2; taken++) begin
      rst_n = 1'b0;
      #1;
      clk = 1'b1;
      #1;
      clk = 1'b0;
      rst_n = 1'b1;
      issue_valid = 1'b1;
      instr = 32'h00208463;
      #1 clk = 1'b1;
      #1 clk = 1'b0;
      issue_valid = 1'b0;
      #1;
      if (dut.rob_i.possible_wrong_target_s !== 1'b1)
        $fatal(1, "ROB did not enter branch handling");
      if (dut.rob_i.branch_jump_rob_s[0] !== 1'b1)
        $fatal(1, "ROB did not record the control-flow class");

      result_value[5] = 32'(taken);
      result_en[5] = 1'b1;
      #1 clk = 1'b1;
      #1 clk = 1'b0;
      result_en = '0;
      #1;
      if (dut.rob_i.flush_rob_s !== (taken != 0))
        $fatal(1, "Branch outcome %0d did not reach ROB", taken);
      if ((taken == 0) && (dut.rob_i.possible_wrong_target_s !== 1'b0))
        $fatal(1, "Not-taken branch did not leave branch handling");
    end
    rst_n = 1'b0;
    #1 clk = 1'b1;
    #1 clk = 1'b0;
    rst_n = 1'b1;
    issue_valid = 1'b1;
    result_value = '0;
    #1;
    if ((dut.rob_i.possible_wrong_target_s !== 1'b0) ||
        (dut.rob_i.flush_rob_s !== 1'b0))
      $fatal(1, "Reset did not restore the normal branch state");
  endtask

  task automatic check_rob_full_branch;
    instr = 32'h002081b3;
    for (int i = 0; i < 8; i++) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
    end
    instr = 32'h00208463;
    #1;
    if (dut.rob_i.rob_full_s !== 1'b1)
      $fatal(1, "ROB did not fill during branch detection test");
    if (dut.rob_i.branch_issue_s !== 1'b0)
      $fatal(1, "ROB detected a branch while full");
  endtask

  task automatic check_consecutive_issue_routing;
    dut.rf_i.rf_q[1] = 32'h1111_1111;
    dut.rf_i.rf_q[2] = 32'h2222_2222;
    dut.rf_i.rf_q[4] = 32'h4444_4444;
    dut.rf_i.rf_q[5] = 32'h5555_5555;

    instr = 32'h005201b3;
    #1;
    clk = 1'b1;
    #1;
    if ((dut.gen_rs[0].rs_i.gen_rs[0].u_tomasulo_RS.vj_s !== 32'h4444_4444) ||
        (dut.gen_rs[0].rs_i.gen_rs[0].u_tomasulo_RS.vk_s !== 32'h5555_5555))
      $fatal(1, "ADD captured operands from the wrong instruction");
    if (dut.gen_rs[0].rs_i.gen_rs[0].u_tomasulo_RS.destination_s !== 3'd0)
      $fatal(1, "First issued instruction did not capture ROB tag 0");
    clk = 1'b0;
    #1;

    instr = 32'h0020c1b3;
    #1;
    clk = 1'b1;
    #1;
    if (dut.gen_rs[0].rs_i.gen_rs[0].u_tomasulo_RS.instr_s === 32'h0020c1b3)
      $fatal(1, "XOR was incorrectly stored in RS 0");
    if ((dut.gen_rs[0].rs_i.gen_rs[0].u_tomasulo_RS.busy_s !== 1'b0) ||
        (dut.gen_rs[0].rs_i.gen_rs[0].u_tomasulo_RS.instr_s !== 32'h005201b3))
      $fatal(1, "ADD did not dispatch from RS 0 with its instruction intact");
    if ((dut.gen_rs[3].rs_i.gen_rs[0].u_tomasulo_RS.busy_s !== 1'b1) ||
        (dut.gen_rs[3].rs_i.gen_rs[0].u_tomasulo_RS.instr_s !== 32'h0020c1b3))
      $fatal(1, "XOR was not stored in RS 3");
    if ((dut.gen_rs[3].rs_i.gen_rs[0].u_tomasulo_RS.vj_s !== 32'h1111_1111) ||
        (dut.gen_rs[3].rs_i.gen_rs[0].u_tomasulo_RS.vk_s !== 32'h2222_2222))
      $fatal(1, "XOR captured operands from the previous instruction");
    if (dut.gen_rs[3].rs_i.gen_rs[0].u_tomasulo_RS.destination_s !== 3'd1)
      $fatal(1, "Second issued instruction did not capture ROB tag 1");
    clk = 1'b0;
    #1;
  endtask

  initial begin
    check(32'h002081b3, 8'h01);
    check(32'h402081b3, 8'h02);
    check(32'h002091b3, 8'h04);
    check(32'h0020a1b3, 8'h10);
    check(32'h0020b1b3, 8'h10);
    check(32'h0020c1b3, 8'h08);
    check(32'h0020d1b3, 8'h04);
    check(32'h4020d1b3, 8'h04);
    check(32'h0020e1b3, 8'h08);
    check(32'h0020f1b3, 8'h08);

    check(32'hfff08193, 8'h01);
    check(32'hfff0a193, 8'h10);
    check(32'hfff0b193, 8'h10);
    check(32'hfff0c193, 8'h08);
    check(32'hfff0e193, 8'h08);
    check(32'hfff0f193, 8'h08);
    check(32'h01f09193, 8'h04);
    check(32'h01f0d193, 8'h04);
    check(32'h41f0d193, 8'h04);

    check(32'hfffff1b7, 8'h01);
    check(32'hfffff197, 8'h01);
    check(32'h008001ef, 8'h40);
    check(32'h0080006f, 8'h40);
    check(32'hffc081e7, 8'h40);

    check(32'h00208463, 8'h20);
    check(32'h00209463, 8'h20);
    check(32'h0020c463, 8'h20);
    check(32'h0020d463, 8'h20);
    check(32'h0020e463, 8'h20);
    check(32'h0020f463, 8'h20);

    check(32'hffc08183, 8'h80);
    check(32'hffc09183, 8'h80);
    check(32'hffc0a183, 8'h80);
    check(32'hffc0c183, 8'h80);
    check(32'hffc0d183, 8'h80);
    check(32'hfe208e23, 8'h80);
    check(32'hfe209e23, 8'h80);
    check(32'hfe20ae23, 8'h80);

    for (int upper_bits = 0; upper_bits < 128; upper_bits++) begin
      for (int subop = 0; subop < 8; subop++) begin
        if ((upper_bits != 0) &&
            !((upper_bits == 32) && ((subop == 0) || (subop == 5))))
          check({7'(upper_bits), 5'd2, 5'd1, 3'(subop), 5'd3, 7'b0110011}, 8'h00);
      end
      if (upper_bits != 0)
        check({7'(upper_bits), 5'd31, 5'd1, 3'b001, 5'd3, 7'b0010011}, 8'h00);
      if ((upper_bits != 0) && (upper_bits != 32))
        check({7'(upper_bits), 5'd31, 5'd1, 3'b101, 5'd3, 7'b0010011}, 8'h00);
    end

    check(32'h0020a463, 8'h00);
    check(32'h0020b463, 8'h00);
    check(32'h000091e7, 8'h00);
    check(32'h0000b183, 8'h00);
    check(32'h0000e183, 8'h00);
    check(32'h0000f183, 8'h00);
    check(32'h0020b023, 8'h00);
    check(32'h0020c023, 8'h00);
    check(32'h0020d023, 8'h00);
    check(32'h0020e023, 8'h00);
    check(32'h0020f023, 8'h00);
    check(32'h00000073, 8'h00);
    check(32'h0000000f, 8'h00);
    check(32'h00000000, 8'h00);
    check(32'hxxxxxxxx, 8'h00);
    check(32'h002081b3, 8'h01);

    instr = '0;
    #1;
    rst_n = 1'b1;
    #1;
    check_rob_branch_detection();
    check_branch_feedback();
    check_consecutive_issue_routing();
    check_rob_full_branch();

    $display("PASS: %0d Tomasulo dispatch checks", check_count);
    $finish;
  end
endmodule

module tomasulo_fu_tb;
  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic [7:0][31:0] dispatch_instr = '0;
  logic [7:0][31:0] dispatch_pc = '0;
  logic [7:0][31:0] dispatch_source1 = '0;
  logic [7:0][31:0] dispatch_source2 = '0;
  logic [7:0][2:0] dispatch_dest = '0;
  logic [7:0] dispatch_enable = '0;
  int check_count = 0;
  logic redirect_valid;
  logic [31:0] redirect_addr;
  logic load_valid;
  logic [4:0] load_rd;
  logic if_valid;
  logic [31:0] if_pc;
  logic [31:0] if_instr;
  riscv_cache_if d_cache_if();
  riscv_cache_if if_cache_if();
  logic d_resp_valid_q;
  logic [31:0] d_resp_data_q;
  logic [31:0] memory_model [0:255];

  assign d_cache_if.req_ready = 1'b1;
  assign d_cache_if.resp_valid = d_resp_valid_q;
  assign d_cache_if.resp_rdata = d_resp_data_q;
  assign d_cache_if.resp_error = 1'b0;
  assign d_cache_if.stall = 1'b0;
  assign if_cache_if.req_ready = 1'b1;
  assign if_cache_if.resp_valid = 1'b0;
  assign if_cache_if.resp_rdata = '0;
  assign if_cache_if.resp_error = 1'b0;
  assign if_cache_if.stall = 1'b0;

  function automatic logic [31:0] test_load_data(
    input logic [31:0] word,
    input logic [31:0] addr,
    input logic [1:0] width,
    input logic sign_ext
  );
    logic [7:0] byte_value;
    logic [15:0] half_value;
    begin
      byte_value = word[addr[1:0]*8 +: 8];
      half_value = word[addr[1]*16 +: 16];
      case (width)
        2'b00: test_load_data = sign_ext
          ? {{24{byte_value[7]}}, byte_value} : {24'b0, byte_value};
        2'b01: test_load_data = sign_ext
          ? {{16{half_value[15]}}, half_value} : {16'b0, half_value};
        default: test_load_data = word;
      endcase
    end
  endfunction

  function automatic logic [31:0] test_store_data(
    input logic [31:0] old_word,
    input logic [31:0] addr,
    input logic [1:0] width,
    input logic [31:0] new_data
  );
    logic [31:0] merged;
    begin
      merged = old_word;
      case (width)
        2'b00: merged[addr[1:0]*8 +: 8] = new_data[7:0];
        2'b01: merged[addr[1]*16 +: 16] = new_data[15:0];
        default: merged = new_data;
      endcase
      test_store_data = merged;
    end
  endfunction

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
          memory_model[d_cache_if.req_addr[9:2]] <= test_store_data(
            memory_model[d_cache_if.req_addr[9:2]], d_cache_if.req_addr,
            d_cache_if.req_width, d_cache_if.req_wdata);
          d_resp_data_q <= '0;
        end else begin
          d_resp_data_q <= test_load_data(
            memory_model[d_cache_if.req_addr[9:2]], d_cache_if.req_addr,
            d_cache_if.req_width, d_cache_if.req_sign_ext);
        end
      end
    end
  end

  riscv_id_ex_stage dut (
    .clk_i(clk),
    .rst_ni(rst_n),
    .valid_i(1'b1),
    .issue_ready_o(),
    .hold_i(1'b0),
    .pc_i(32'hdead0000),
    .instr_i(32'hffffffff),
    .pc_redirect_valid_o(redirect_valid), .pc_redirect_addr_o(redirect_addr),
    .illegal_instr_o(),
    .load_valid_o(load_valid), .load_rd_o(load_rd),
    .d_cache_if(d_cache_if)
  );

  always #5 clk = ~clk;

  riscv_if_stage redirect_if (
    .clk_i(clk),
    .rst_ni(rst_n),
    .pc_redirect_valid_i(redirect_valid),
    .pc_redirect_addr_i(redirect_addr),
    .stall_i(1'b0),
    .flush_i(redirect_valid),
    .if_valid_o(if_valid),
    .if_pc_o(if_pc),
    .if_instr_o(if_instr),
    .cache_if(if_cache_if)
  );

  task automatic check_alu(
    input int slot,
    input logic [31:0] instruction,
    input logic [31:0] source1,
    input logic [31:0] source2,
    input logic [31:0] expected
  );
    dispatch_instr[slot] = instruction;
    dispatch_source1[slot] = source1;
    dispatch_source2[slot] = source2;
    dispatch_enable = 8'b1 << slot;
    #1;
    if (dut.u_tomasulo.result_en_i !== dispatch_enable)
      $fatal(1, "FU valid mismatch for slot %0d", slot);
    if (dut.u_tomasulo.result_value_i[slot] !== expected)
      $fatal(1, "FU %0d instr=%h result=%h expected=%h", slot,
             instruction, dut.u_tomasulo.result_value_i[slot], expected);
    if (dut.u_tomasulo.result_dest_i[slot] !== dispatch_dest[slot])
      $fatal(1, "FU tag mismatch for slot %0d", slot);
    check_count++;
  endtask

  task automatic check_jump(
    input logic [31:0] instruction,
    input logic [31:0] pc,
    input logic [31:0] source1,
    input logic [31:0] expected_link,
    input logic [31:0] expected_target
  );
    @(negedge clk);
    dispatch_instr[6] = instruction;
    dispatch_pc[6] = pc;
    dispatch_source1[6] = source1;
    dispatch_enable = 8'h40;
    #1;
    if ((dut.u_tomasulo.result_en_i[6] !== 1'b1) ||
        (dut.u_tomasulo.result_value_i[6] !== expected_link) ||
        (redirect_valid !== 1'b1) || (redirect_addr !== expected_target))
      $fatal(1, "Jump instr=%h link=%h target=%h expected link=%h target=%h",
             instruction, dut.u_tomasulo.result_value_i[6], redirect_addr,
             expected_link, expected_target);
    @(posedge clk);
    #1;
    if (redirect_if.pc_q !== expected_target)
      $fatal(1, "IF did not redirect to %h", expected_target);
    dispatch_enable = '0;
    #1;
    if (redirect_valid !== 1'b0)
      $fatal(1, "Jump redirect remained asserted after dispatch was disabled");
    check_count++;
  endtask

  task automatic check_branch(
    input logic [31:0] instruction,
    input logic [31:0] pc,
    input logic [31:0] source1,
    input logic [31:0] source2,
    input logic expected_taken,
    input logic [31:0] expected_target
  );
    logic [31:0] prior_pc;

    @(negedge clk);
    prior_pc = redirect_if.pc_q;
    dispatch_instr[5] = instruction;
    dispatch_pc[5] = pc;
    dispatch_source1[5] = source1;
    dispatch_source2[5] = source2;
    dispatch_enable = 8'h20;
    #1;
    if ((dut.u_tomasulo.result_en_i[5] !== 1'b1) ||
        (dut.u_tomasulo.result_value_i[5] !== {31'b0, expected_taken}) ||
        (redirect_valid !== expected_taken) ||
        (expected_taken && redirect_addr !== expected_target))
      $fatal(1, "Branch instr=%h taken=%b target=%h expected taken=%b target=%h",
             instruction, dut.u_tomasulo.result_value_i[5], redirect_addr,
             expected_taken, expected_target);
    @(posedge clk);
    #1;
    if (redirect_if.pc_q !== (expected_taken ? expected_target : prior_pc))
      $fatal(1, "Branch redirect PC=%h expected=%h", redirect_if.pc_q,
             expected_taken ? expected_target : prior_pc);
    dispatch_enable = '0;
    #1;
    if (redirect_valid !== 1'b0)
      $fatal(1, "Branch redirect remained asserted after dispatch was disabled");
    check_count++;
  endtask

  task automatic check_memory(
    input logic [31:0] instruction,
    input logic [31:0] base,
    input logic [31:0] store_data,
    input logic [31:0] expected_data,
    input logic [31:0] expected_address,
    input logic [1:0] expected_width,
    input logic expected_store
  );
    @(negedge clk);
    dispatch_instr[7] = instruction;
    dispatch_source1[7] = base;
    dispatch_source2[7] = store_data;
    dispatch_enable = 8'h80;
    #1;
    if ((dut.fu_enable[7] !== 1'b1) || dut.model_illegal[7])
      $fatal(1, "Memory instruction was not dispatched: instr=%h", instruction);
    @(posedge clk);
    #1;
    if (!d_cache_if.req_valid || (d_cache_if.req_addr !== expected_address) ||
        (d_cache_if.req_write !== expected_store) ||
        (d_cache_if.req_width !== expected_width))
      $fatal(1, "Memory instr=%h req=%b addr=%h we=%b width=%b",
             instruction, d_cache_if.req_valid, d_cache_if.req_addr,
             d_cache_if.req_write, d_cache_if.req_width);
    if (expected_store) begin
      if (d_cache_if.req_wdata !== store_data || load_valid !== 1'b0)
        $fatal(1, "Store payload/load-valid mismatch for instr=%h", instruction);
    end else if ((load_valid !== 1'b1) || (load_rd !== instruction[11:7]) ||
                 (d_cache_if.req_sign_ext !==
                   ((instruction[14:12] == 3'b000) || (instruction[14:12] == 3'b001)))) begin
      $fatal(1, "Load request metadata mismatch for instr=%h", instruction);
    end

    @(posedge clk);
    #1;
    if ((dut.u_tomasulo.result_en_i[7] !== 1'b1) ||
        (dut.u_tomasulo.result_value_i[7] !== expected_data))
      $fatal(1, "Memory result instr=%h result=%h expected=%h",
             instruction, dut.u_tomasulo.result_value_i[7], expected_data);
    dispatch_enable = '0;
    @(posedge clk);
    #1;
    if (dut.memory_fu_busy)
      $fatal(1, "Memory FU did not release after response");
    check_count++;
  endtask

  task automatic check_invalid_memory_encoding;
    @(negedge clk);
    dispatch_instr[7] = 32'h0000b183;
    dispatch_source1[7] = 32'h0000_0020;
    dispatch_source2[7] = '0;
    dispatch_enable = 8'h80;
    #1;
    if ((dut.u_tomasulo.result_en_i[7] !== 1'b0) ||
        d_cache_if.req_valid || (dut.model_illegal[7] !== 1'b1))
      $fatal(1, "Unsupported load encoding must report illegal without completing");
    dispatch_enable = '0;
    #1;
    check_count++;
  endtask

  initial begin
    force dut.fu_instr = dispatch_instr;
    force dut.fu_pc = dispatch_pc;
    force dut.fu_source1 = dispatch_source1;
    force dut.fu_source2 = dispatch_source2;
    force dut.fu_dest = dispatch_dest;
    force dut.fu_enable = dispatch_enable;
    for (int slot = 0; slot < 8; slot++) begin
      dispatch_dest[slot] = 3'(7 - slot);
      dispatch_pc[slot] = 32'h1000;
    end
    #1;
    rst_n = 1'b1;

    check_alu(0, 32'h002081b3, 32'd7, 32'd5, 32'd12);
    check_alu(1, 32'h402081b3, 32'd7, 32'd9, 32'hfffffffe);
    check_alu(2, 32'h002091b3, 32'd1, 32'd35, 32'd8);
    check_alu(2, 32'h0020d1b3, 32'h80000000, 32'd4, 32'h08000000);
    check_alu(2, 32'h4020d1b3, 32'h80000000, 32'd4, 32'hf8000000);
    check_alu(3, 32'h0020c1b3, 32'h55, 32'h0f, 32'h5a);
    check_alu(3, 32'h0020e1b3, 32'h55, 32'h0f, 32'h5f);
    check_alu(3, 32'h0020f1b3, 32'h55, 32'h0f, 32'h05);
    check_alu(4, 32'h0020a1b3, 32'hffffffff, 32'd1, 32'd1);
    check_alu(4, 32'h0020b1b3, 32'hffffffff, 32'd1, 32'd0);
    check_alu(0, 32'hfff08193, 32'd7, 32'h1234, 32'd6);
    check_alu(0, 32'hfffff1b7, 32'h1234, 32'h5678, 32'hfffff000);
    check_alu(0, 32'h00002197, 32'h1234, 32'h5678, 32'h3000);
    check_alu(2, 32'h01f09193, 32'd1, 32'd2, 32'h80000000);
    check_alu(2, 32'h01f0d193, 32'h80000000, 32'd2, 32'd1);
    check_alu(2, 32'h41f0d193, 32'h80000000, 32'd2, 32'hffffffff);
    check_alu(3, 32'hfff0c193, 32'h55, 32'h1234, 32'hffffffaa);
    check_alu(3, 32'hfff0e193, 32'h55, 32'h1234, 32'hffffffff);
    check_alu(3, 32'hfff0f193, 32'h55, 32'h1234, 32'h55);
    check_alu(4, 32'hfff0a193, 32'd0, 32'h1234, 32'd0);
    check_alu(4, 32'hfff0b193, 32'd0, 32'h1234, 32'd1);

    check_jump(32'h008001ef, 32'h00001000, '0, 32'h00001004, 32'h00001008);
    check_jump(32'hffc081e7, 32'h00002000, 32'h00002003,
               32'h00002004, 32'h00001ffe);
    check_branch(32'h00408463, 32'h00003000, 32'd7, 32'd7, 1'b1,
                 32'h00003008);
    check_branch(32'h00408463, 32'h00003000, 32'd7, 32'd9, 1'b0,
                 32'h00000000);

    check_memory(32'h0020a023, 32'h00000020, 32'hdeadbeef, '0,
                 32'h00000020, 2'b10, 1'b1);
    check_memory(32'h0000a183, 32'h00000020, '0, 32'hdeadbeef,
                 32'h00000020, 2'b10, 1'b0);
    check_memory(32'h002080a3, 32'h00000020, 32'h000000aa, '0,
                 32'h00000021, 2'b00, 1'b1);
    check_memory(32'h0000a183, 32'h00000020, '0, 32'hdeadaaef,
                 32'h00000020, 2'b10, 1'b0);
    check_memory(32'h00108183, 32'h00000020, '0, 32'hffffffaa,
                 32'h00000021, 2'b00, 1'b0);
    check_memory(32'h0010c183, 32'h00000020, '0, 32'h000000aa,
                 32'h00000021, 2'b00, 1'b0);
    check_memory(32'h00209183, 32'h00000020, '0, 32'hffffdead,
                 32'h00000022, 2'b01, 1'b0);
    check_memory(32'h00209123, 32'h00000020, 32'h00001234, '0,
                 32'h00000022, 2'b01, 1'b1);
    check_memory(32'h0020d183, 32'h00000020, '0, 32'h00001234,
                 32'h00000022, 2'b01, 1'b0);
    check_memory(32'h0000a183, 32'h00000020, '0, 32'h1234aaef,
                 32'h00000020, 2'b10, 1'b0);
    check_invalid_memory_encoding();

    dispatch_instr[5] = '0;
    dispatch_instr[6] = '0;
    dispatch_instr[7] = '0;
    dispatch_enable = '1;
    #1;
    if (dut.u_tomasulo.result_en_i !== 8'h1f)
      $fatal(1, "Simultaneous ALU completion or placeholder valid mismatch");
    if (dut.u_tomasulo.result_dest_i !== dispatch_dest)
      $fatal(1, "Simultaneous result tags mismatch");
    if (dut.u_tomasulo.result_value_i[7:5] !== '0)
      $fatal(1, "Placeholder results must be zero");
    if (dut.pc_redirect_valid_o || d_cache_if.req_valid ||
        d_cache_if.req_write || dut.load_valid_o)
      $fatal(1, "Disabled jump and memory operations must remain inactive");

    rst_n = 1'b0;
    #1;
    if (dut.u_tomasulo.result_en_i !== '0)
      $fatal(1, "Results must be invalid during reset");
    rst_n = 1'b1;
    dispatch_enable = '0;
    #1;
    if (dut.u_tomasulo.result_en_i !== '0)
      $fatal(1, "Disabled FUs must not complete");
    $display("PASS: %0d ALU, jump, and memory checks plus concurrent/reset checks",
             check_count);
    $finish;
  end
endmodule