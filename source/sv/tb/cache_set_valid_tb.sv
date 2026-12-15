`timescale 1ns/1ps

module cache_set_valid_tb;
  localparam int TAG_SIZE = 27;
  localparam int BLOCK_SIZE = 32;
  localparam logic [31:0] TEST_DATA = 32'h1234_5678;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic en = 1'b0;
  logic update = 1'b1;
  logic we = 1'b0;
  logic refill = 1'b0;
  logic clear_dirty3 = 1'b0;
  logic [TAG_SIZE+BLOCK_SIZE-1:0] data_i = '0;
  logic [TAG_SIZE+BLOCK_SIZE-1:0] data_o;
  logic hit, miss;
  int failures = 0;
  string vcd_file;

  cache_set #(.TAG_SIZE(TAG_SIZE), .BLOCK_SIZE(BLOCK_SIZE)) u_dut (
    .clk_i(clk),
    .rst_n_i(rst_n),
    .en_i(en),
    .update_i(update),
    .we_i(we),
    .data_i(data_i),
    .data_o(data_o),
    .hit_o(hit),
    .miss_o(miss),
    .refill_i(refill),
    .clear_dirty3_i(clear_dirty3),
    .dirty3_o(),
    .way3_tag_o(),
    .way3_data_o()
  );

  always #5ns clk = ~clk;

  task automatic check_lookup(
    input string name,
    input logic expected_hit,
    input logic expected_miss
  );
    if ((hit === expected_hit) && (miss === expected_miss)) begin
      $display("[PASS] %s: hit=%b miss=%b", name, hit, miss);
    end else begin
      failures++;
      $display("[FAIL] %s: expected hit=%b miss=%b, got hit=%b miss=%b",
               name, expected_hit, expected_miss, hit, miss);
    end
  endtask

  task automatic write_entry(input logic [TAG_SIZE-1:0] tag,
                             input logic [31:0] value,
                             input logic clean_refill);
    @(negedge clk);
    en = 1'b1;
    we = 1'b1;
    refill = clean_refill;
    data_i = {tag, value};
    @(negedge clk);
    we = 1'b0;
    refill = 1'b0;
    data_i = '0;
  endtask

  task automatic check_zero_data(input string name);
    update = 1'b0;
    @(posedge clk);
    #2ns;
    check_lookup(name, 1'b1, 1'b0);
    if (data_o[BLOCK_SIZE-1:0] !== TEST_DATA) begin
      failures++;
      $display("[FAIL] %s: expected data=%08h, got=%08h",
               name, TEST_DATA, data_o[BLOCK_SIZE-1:0]);
    end
    update = 1'b1;
  endtask

  initial begin
    if ($value$plusargs("vcd=%s", vcd_file)) begin
      $dumpfile(vcd_file);
      $dumpvars(0, cache_set_valid_tb);
    end

    repeat (2) @(negedge clk);
    rst_n = 1'b1;
    en = 1'b1;
    data_i = {TAG_SIZE'(1), BLOCK_SIZE'(0)};
    #2ns;
    check_lookup("empty set, nonzero tag", 1'b0, 1'b1);

    data_i = '0;
    #2ns;
    check_lookup("empty set, zero tag", 1'b0, 1'b1);

    @(negedge clk);
    we = 1'b1;
    data_i = {TAG_SIZE'(0), TEST_DATA};
    @(negedge clk);
    we = 1'b0;
    data_i = '0;
    @(posedge clk);
    #2ns;
    check_lookup("written zero tag", 1'b1, 1'b0);
    if (data_o[BLOCK_SIZE-1:0] !== TEST_DATA) begin
      failures++;
      $display("[FAIL] written data: expected %08h, got %08h",
               TEST_DATA, data_o[BLOCK_SIZE-1:0]);
    end else begin
      $display("[PASS] written data: %08h", data_o[BLOCK_SIZE-1:0]);
    end

    @(negedge clk);
    rst_n = 1'b0;
    en = 1'b0;
    repeat (2) @(negedge clk);
    rst_n = 1'b1;
    en = 1'b1;
    #2ns;
    check_lookup("zero tag after second reset", 1'b0, 1'b1);

    write_entry(TAG_SIZE'(1), 32'h1111_1111, 1'b0);
    #2ns;
    check_lookup("invalid zero-tag ways after a write", 1'b0, 1'b1);
    write_entry(TAG_SIZE'(0), TEST_DATA, 1'b0);
    check_zero_data("zero tag in way 0");
    write_entry(TAG_SIZE'(2), 32'h2222_2222, 1'b0);
    check_zero_data("zero tag shifted to way 1");
    write_entry(TAG_SIZE'(3), 32'h3333_3333, 1'b0);
    check_zero_data("zero tag shifted to way 2");
    write_entry(TAG_SIZE'(4), 32'h4444_4444, 1'b0);
    check_zero_data("zero tag shifted to way 3");
    @(negedge clk);
    update = 1'b0;
    clear_dirty3 = 1'b1;
    @(negedge clk);
    clear_dirty3 = 1'b0;
    check_zero_data("clearing dirty preserves validity");
    write_entry(TAG_SIZE'(5), 32'h5555_5555, 1'b0);
    #2ns;
    check_lookup("zero tag evicted", 1'b0, 1'b1);
    write_entry(TAG_SIZE'(0), TEST_DATA, 1'b1);
    check_zero_data("clean refill marks zero tag valid");

    if (vcd_file != "")
      $dumpflush;
    if (failures != 0)
      $fatal(1, "%0d cache-set checks failed", failures);
    $display("[PASS] cache_set_valid_tb");
    $finish;
  end
endmodule
