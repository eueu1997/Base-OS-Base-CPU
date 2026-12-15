`timescale 1ns/1ps

module riscv_memory_subsystem_tb;
  localparam logic [1:0] WIDTH_BYTE = 2'b00;
  localparam logic [1:0] WIDTH_HALF = 2'b01;
  localparam logic [1:0] WIDTH_WORD = 2'b10;
  localparam int TIMEOUT_CYCLES = 300;
  localparam logic [31:0] BASE = 32'h0000_0400;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  riscv_cache_if i_cache_if();
  riscv_cache_if d_cache_if();

  int case_id = 0;
  int checks = 0;
  int failures = 0;
  int d_reads = 0;
  int d_writes = 0;
  int i_reads = 0;
  bit d_bus_error_seen = 0;
  bit i_bus_error_seen = 0;
  string vcd_file;

  logic [31:0] ram_word_0000001c;
  logic [31:0] ram_word_00000400;
  logic [31:0] ram_word_00000404;
  logic [31:0] ram_word_00000420;
  logic [31:0] ram_word_00000440;
  logic [31:0] ram_word_00000460;
  logic [31:0] ram_word_00000480;
  logic [31:0] ram_word_00000800;

  riscv_memory_subsystem u_dut (
    .clk_i(clk),
    .rst_ni(rst_n),
    .i_cache_if(i_cache_if),
    .d_cache_if(d_cache_if)
  );

  always #5ns clk = ~clk;

  always @(posedge clk) begin
    if (!rst_n) begin
      d_reads = 0;
      d_writes = 0;
      i_reads = 0;
      d_bus_error_seen = 0;
      i_bus_error_seen = 0;
    end else begin
      if (u_dut.u_dcache_ctrl.ram_rd_ack) begin
        d_reads++;
        if (u_dut.d_ahb_if.ahb_hresp_i)
          d_bus_error_seen = 1;
      end
      if (u_dut.u_dcache_ctrl.ram_wr_ack)
        d_writes++;
      if (u_dut.u_ahb_arbiter.busy_q && !u_dut.u_ahb_arbiter.owner_d_q &&
          u_dut.i_ahb_if.ahb_hready_i) begin
        i_reads++;
        if (u_dut.i_ahb_if.ahb_hresp_i)
          i_bus_error_seen = 1;
      end
    end
  end

  task automatic check(input string name, input bit pass);
    checks++;
    if (!pass) failures++;
    $display("[%s] %s", pass ? "PASS" : "FAIL", name);
  endtask

  task automatic put_word(input logic [31:0] addr, input logic [31:0] value);
    logic [26:0] line_index;
    int unsigned lane;
    line_index = addr[31:5];
    lane = (addr >> 2) & 7;
    if (u_dut.u_ahb_ram_slave.u_ram.ram_sparse.exists(line_index) == 0)
      u_dut.u_ahb_ram_slave.u_ram.ram_sparse[line_index] = '0;
    u_dut.u_ahb_ram_slave.u_ram.ram_sparse[line_index][lane*32 +: 32] = value;
  endtask

  function automatic logic [31:0] observe_ram_word(input logic [31:0] addr);
    logic [26:0] line_index;
    line_index = addr[31:5];
    if (u_dut.u_ahb_ram_slave.u_ram.ram_sparse.exists(line_index) != 0)
      return u_dut.u_ahb_ram_slave.u_ram.ram_sparse[line_index][int'(addr[4:2])*32 +: 32];
    return '0;
  endfunction

  always @(negedge clk) begin
    ram_word_0000001c <= observe_ram_word(32'h1c);
    ram_word_00000400 <= observe_ram_word(32'h400);
    ram_word_00000404 <= observe_ram_word(32'h404);
    ram_word_00000420 <= observe_ram_word(32'h420);
    ram_word_00000440 <= observe_ram_word(32'h440);
    ram_word_00000460 <= observe_ram_word(32'h460);
    ram_word_00000480 <= observe_ram_word(32'h480);
    ram_word_00000800 <= observe_ram_word(32'h800);
  end

  task automatic settle_bus;
    repeat (12) @(negedge clk);
  endtask

  task automatic begin_case(input int id, input string name);
    @(negedge clk);
    rst_n = 1'b0;
    i_cache_if.req_valid = 1'b0;
    d_cache_if.req_valid = 1'b0;
    u_dut.u_ahb_ram_slave.u_ram.ram_sparse.delete();
    repeat (3) @(negedge clk);
    case_id = id;
    rst_n = 1'b1;
    $display("\n[%0t] CASE %0d: %s", $time, id, name);
  endtask

  task automatic data_access(
    input bit write_access,
    input logic [31:0] addr,
    input logic [1:0] width,
    input logic [31:0] wdata,
    output logic [31:0] rdata,
    output bit error,
    output bit completed
  );
    bit accepted;
    accepted = 0;
    completed = 0;
    error = 0;
    rdata = '0;
    @(negedge clk);
    d_cache_if.req_valid = 1'b1;
    d_cache_if.req_addr = addr;
    d_cache_if.req_write = write_access;
    d_cache_if.req_width = width;
    d_cache_if.req_sign_ext = 1'b0;
    d_cache_if.req_wdata = wdata;
    for (int n = 0; n < TIMEOUT_CYCLES; n++) begin
      @(posedge clk);
      if (d_cache_if.req_ready) begin
        accepted = 1;
        break;
      end
    end
    @(negedge clk);
    d_cache_if.req_valid = 1'b0;
    if (accepted) begin
      for (int n = 0; n < TIMEOUT_CYCLES; n++) begin
        if (d_cache_if.resp_valid) begin
          rdata = d_cache_if.resp_rdata;
          error = d_cache_if.resp_error;
          completed = 1;
          break;
        end
        @(negedge clk);
      end
      if (completed) @(posedge clk);
    end
    if (!accepted || !completed)
      $display("[TIMEOUT] D-cache addr=%08h accepted=%0b", addr, accepted);
  endtask

  task automatic fetch(
    input logic [31:0] addr,
    output logic [31:0] rdata,
    output bit error,
    output bit completed
  );
    completed = 0;
    error = 0;
    rdata = '0;
    @(negedge clk);
    i_cache_if.req_valid = 1'b1;
    i_cache_if.req_addr = addr;
    for (int n = 0; n < TIMEOUT_CYCLES; n++) begin
      @(posedge clk);
      if (i_cache_if.resp_valid) begin
        rdata = i_cache_if.resp_rdata;
        error = i_cache_if.resp_error;
        completed = 1;
        break;
      end
    end
    @(negedge clk);
    i_cache_if.req_valid = 1'b0;
    if (!completed)
      $display("[TIMEOUT] I-cache addr=%08h", addr);
  endtask

  task automatic check_load(
    input string name,
    input logic [31:0] addr,
    input logic [1:0] width,
    input logic [31:0] expected,
    input bit error_allowed
  );
    logic [31:0] rdata;
    bit error, completed;
    data_access(0, addr, width, '0, rdata, error, completed);
    $display("       addr=%08h expected=%08h actual=%08h error=%0b completed=%0b",
             addr, expected, rdata, error, completed);
    check(name, completed && ((error_allowed && error) || (!error && rdata === expected)));
  endtask

  task automatic store_word(input logic [31:0] addr, input logic [31:0] value);
    logic [31:0] rdata;
    bit error, completed;
    data_access(1, addr, WIDTH_WORD, value, rdata, error, completed);
    check($sformatf("store %08h at %08h completes", value, addr), completed && !error);
    settle_bus();
  endtask

  task automatic check_cached_word(
    input string name,
    input logic [31:0] addr,
    input logic [31:0] expected,
    output bit cached
  );
    logic [31:0] rdata;
    bit error, completed;
    int before_reads;
    before_reads = d_reads;
    data_access(0, addr, WIDTH_WORD, '0, rdata, error, completed);
    cached = completed && !error && (rdata === expected) && (d_reads == before_reads);
    check(name, cached);
    settle_bus();
  endtask

  initial begin : run_tests
    logic [31:0] rdata;
    bit error, completed;
    int before_reads;
    bit lru_setup, cached, bus_started;

    i_cache_if.req_valid = 0;
    i_cache_if.req_addr = '0;
    i_cache_if.req_write = 0;
    i_cache_if.req_width = WIDTH_WORD;
    i_cache_if.req_sign_ext = 0;
    i_cache_if.req_wdata = '0;
    i_cache_if.resp_ready = 1;
    d_cache_if.req_valid = 0;
    d_cache_if.req_addr = '0;
    d_cache_if.req_write = 0;
    d_cache_if.req_width = WIDTH_WORD;
    d_cache_if.req_sign_ext = 0;
    d_cache_if.req_wdata = '0;
    d_cache_if.resp_ready = 1;
    if ($value$plusargs("vcd=%s", vcd_file)) begin
      $dumpfile(vcd_file);
      $dumpvars(0, riscv_memory_subsystem_tb);
    end

    begin_case(1, "cold zero-tag data read");
    put_word(32'h1c, 32'h1234_5678);
    check_load("cold read returns RAM data", 32'h1c, WIDTH_WORD, 32'h1234_5678, 0);
    check("cold read accesses RAM", d_reads > 0);

    begin_case(2, "read-miss allocation policy");
    put_word(BASE, 32'h1234_5678);
    check_load("first read data", BASE, WIDTH_WORD, 32'h1234_5678, 0);
    check("first read accesses RAM", d_reads > 0);
    settle_bus();
    before_reads = d_reads;
    check_load("second read data", BASE, WIDTH_WORD, 32'h1234_5678, 0);
    check("read-allocate: second read avoids RAM", d_reads == before_reads);

    begin_case(3, "dirty eviction and LRU policy");
    store_word(BASE,       32'h1111_1111);
    store_word(BASE + 32,  32'h2222_2222);
    store_word(BASE + 64,  32'h3333_3333);
    store_word(BASE + 96,  32'h4444_4444);
    check_cached_word("LRU prerequisite: B is cached", BASE + 32, 32'h2222_2222, cached);
    lru_setup = cached;
    check_cached_word("LRU prerequisite: C is cached", BASE + 64, 32'h3333_3333, cached);
    lru_setup = lru_setup && cached;
    check_cached_word("LRU prerequisite: D is cached", BASE + 96, 32'h4444_4444, cached);
    lru_setup = lru_setup && cached;
    check_cached_word("LRU prerequisite: A is cached and most recent", BASE, 32'h1111_1111, cached);
    lru_setup = lru_setup && cached;
    store_word(BASE + 128, 32'h5555_5555);
    before_reads = d_reads;
    data_access(0, BASE, WIDTH_WORD, '0, rdata, error, completed);
    if (lru_setup)
      check("LRU: recently read A remains cached",
            completed && !error && (rdata === 32'h1111_1111) &&
            (d_reads == before_reads));
    else
      $display("[SKIP] LRU: prerequisite not met");
    settle_bus();
    check_load("dirty data A preserved", BASE, WIDTH_WORD, 32'h1111_1111, 0);
    settle_bus();
    check_load("dirty data B preserved", BASE + 32, WIDTH_WORD, 32'h2222_2222, 0);
    settle_bus();
    check_load("dirty data C preserved", BASE + 64, WIDTH_WORD, 32'h3333_3333, 0);
    settle_bus();
    check_load("dirty data D preserved", BASE + 96, WIDTH_WORD, 32'h4444_4444, 0);
    settle_bus();
    check_load("dirty data E preserved", BASE + 128, WIDTH_WORD, 32'h5555_5555, 0);

    begin_case(4, "D-cache bus error propagation");
    put_word(BASE, 32'h1234_5678);
    force u_dut.memory_ahb_if.ahb_hresp_i = 1'b1;
    data_access(0, BASE, WIDTH_WORD, '0, rdata, error, completed);
    release u_dut.memory_ahb_if.ahb_hresp_i;
    check("D-cache error injected on bus", d_bus_error_seen);
    check("D-cache reports bus error", completed && d_bus_error_seen && error);

    begin_case(5, "I-cache bus error propagation");
    put_word(32'h800, 32'h1234_5678);
    force u_dut.memory_ahb_if.ahb_hresp_i = 1'b1;
    fetch(32'h800, rdata, error, completed);
    release u_dut.memory_ahb_if.ahb_hresp_i;
    check("I-cache error injected on bus", i_bus_error_seen);
    check("I-cache reports bus error", completed && i_bus_error_seen && error);

    begin_case(6, "misaligned halfword within word");
    put_word(BASE,      32'h4433_2211);
    put_word(BASE + 4,  32'h8877_6655);
    check_load("misaligned halfword within word", BASE + 1, WIDTH_HALF, 32'h0000_3322, 1);

    begin_case(7, "misaligned halfword across words");
    put_word(BASE,      32'h4433_2211);
    put_word(BASE + 4,  32'h8877_6655);
    check_load("misaligned halfword across words", BASE + 3, WIDTH_HALF, 32'h0000_5544, 1);

    begin_case(8, "misaligned word across words");
    put_word(BASE,      32'h4433_2211);
    put_word(BASE + 4,  32'h8877_6655);
    check_load("misaligned word across words", BASE + 1, WIDTH_WORD, 32'h5544_3322, 1);

    begin_case(9, "misaligned halfword store");
    put_word(BASE, 32'h4433_2211);
    data_access(1, BASE + 1, WIDTH_HALF, 32'h0000_a1b2, rdata, error, completed);
    check("misaligned store completes", completed);
    settle_bus();
    check_load("misaligned store: correct data or no change on error",
               BASE, WIDTH_WORD, error ? 32'h4433_2211 : 32'h44a1_b211, 0);

    begin_case(10, "I-cache cold read and hit");
    put_word(32'h800, 32'h1234_5678);
    fetch(32'h800, rdata, error, completed);
    check("I-cache cold fetch", completed && !error && (rdata === 32'h1234_5678));
    check("I-cache cold fetch accesses RAM", i_reads > 0);
    before_reads = i_reads;
    fetch(32'h800, rdata, error, completed);
    check("I-cache hit returns data without RAM",
          completed && !error && (rdata === 32'h1234_5678) && (i_reads == before_reads));

    begin_case(11, "consecutive data reads");
    put_word(BASE, 32'h1234_5678);
    check_load("first consecutive read", BASE, WIDTH_WORD, 32'h1234_5678, 0);
    check_load("second consecutive read", BASE, WIDTH_WORD, 32'h1234_5678, 0);

    begin_case(12, "refill allocates one clean word");
    put_word(BASE, 32'h1234_5678);
    put_word(BASE + 4, 32'h8765_4321);
    check_load("first word refill", BASE, WIDTH_WORD, 32'h1234_5678, 0);
    settle_bus();
    check("first word needs one RAM read", d_reads == 1);
    before_reads = d_reads;
    check_load("refilled word hits", BASE, WIDTH_WORD, 32'h1234_5678, 0);
    check("refilled word avoids RAM", d_reads == before_reads);
    settle_bus();
    before_reads = d_reads;
    check_load("another word in bus line", BASE + 4, WIDTH_WORD, 32'h8765_4321, 0);
    settle_bus();
    check("other cache word requires its own read", d_reads == before_reads + 1);
    before_reads = d_reads;
    check_load("second refilled word hits", BASE + 4, WIDTH_WORD, 32'h8765_4321, 0);
    check("second refilled word avoids RAM", d_reads == before_reads);
    check("clean refills cause no writeback", d_writes == 0);

    begin_case(13, "clean refill replacement");
    for (int n = 0; n < 5; n++)
      put_word(BASE + 32*n, 32'h1000_0000 + n);
    for (int n = 0; n < 5; n++) begin
      check_load($sformatf("clean refill %0d", n), BASE + 32*n,
                 WIDTH_WORD, 32'h1000_0000 + n, 0);
      settle_bus();
    end
    check("five clean misses need five reads", d_reads == 5);
    check("evicting clean refill causes no writeback", d_writes == 0);
    check_cached_word("previous clean refill remains cached",
                      BASE + 32, 32'h1000_0001, cached);

    begin_case(14, "dirty victim before read refill");
    for (int n = 1; n <= 4; n++)
      put_word(BASE + 32*n, 32'h2000_0000 + n);
    store_word(BASE, 32'hdead_beef);
    for (int n = 1; n <= 4; n++) begin
      check_load($sformatf("refill with dirty victim %0d", n), BASE + 32*n,
                 WIDTH_WORD, 32'h2000_0000 + n, 0);
      settle_bus();
    end
    check("dirty victim is written back", d_writes > 0);
    check("RAM contains dirty victim data", observe_ram_word(BASE) == 32'hdead_beef);
    check_load("dirty victim remains readable", BASE, WIDTH_WORD, 32'hdead_beef, 0);

    begin_case(15, "failed bus read is not allocated");
    put_word(BASE, 32'h1234_5678);
    force u_dut.memory_ahb_if.ahb_hresp_i = 1'b1;
    data_access(0, BASE, WIDTH_WORD, '0, rdata, error, completed);
    settle_bus();
    check("failed read completed and bus error observed", completed && d_bus_error_seen);
    release u_dut.memory_ahb_if.ahb_hresp_i;
    settle_bus();
    before_reads = d_reads;
    check_load("retry after failed read returns data", BASE, WIDTH_WORD, 32'h1234_5678, 0);
    check("retry after failed read accesses RAM", d_reads > before_reads);

    begin_case(16, "partial store on cold word");
    put_word(BASE, 32'h4433_2211);
    data_access(1, BASE + 1, WIDTH_BYTE, 32'h0000_00aa, rdata, error, completed);
    check("cold partial store completes", completed && !error);
    settle_bus();
    check_load("partial store merges refilled word", BASE, WIDTH_WORD, 32'h4433_aa11, 0);

    begin_case(17, "refill response backpressure");
    put_word(BASE, 32'h1234_5678);
    d_cache_if.resp_ready = 0;
    data_access(0, BASE, WIDTH_WORD, '0, rdata, error, completed);
    check("refill response received under backpressure",
          completed && !error && (rdata === 32'h1234_5678));
    repeat (3) begin
      @(negedge clk);
      check("stalled response remains stable",
            d_cache_if.resp_valid && !d_cache_if.req_ready &&
            (d_cache_if.resp_rdata === 32'h1234_5678));
    end
    d_cache_if.resp_ready = 1;
    @(posedge clk);
    settle_bus();
    before_reads = d_reads;
    check_load("refilled word after backpressure", BASE, WIDTH_WORD, 32'h1234_5678, 0);
    check("backpressured refill is cached", d_reads == before_reads);

    begin_case(18, "refill with bus wait states");
    put_word(BASE, 32'h1234_5678);
    bus_started = 0;
    force u_dut.memory_ahb_if.ahb_hready_i = 1'b0;
    force u_dut.memory_ahb_if.ahb_hrdata_i = 256'h1234_5678;
    fork
      data_access(0, BASE, WIDTH_WORD, '0, rdata, error, completed);
      begin
        for (int n = 0; n < TIMEOUT_CYCLES; n++) begin
          @(negedge clk);
          if (u_dut.u_dcache_ctrl.ahb_busy_q) begin
            bus_started = 1;
            break;
          end
        end
        check("read reaches stalled bus", bus_started);
        repeat (5) @(negedge clk);
        check("bus request held while stalled",
              bus_started && u_dut.u_dcache_ctrl.ahb_busy_q &&
              (u_dut.d_ahb_if.ahb_haddr_o === BASE) && !d_cache_if.resp_valid);
        release u_dut.memory_ahb_if.ahb_hready_i;
        repeat (6) @(negedge clk);
        release u_dut.memory_ahb_if.ahb_hrdata_i;
      end
    join
    check("delayed refill returns data", completed && !error && (rdata === 32'h1234_5678));
    settle_bus();
    before_reads = d_reads;
    check_load("delayed refill is readable", BASE, WIDTH_WORD, 32'h1234_5678, 0);
    check("delayed refill avoids another RAM read", d_reads == before_reads);

    begin_case(19, "read hit changes LRU without writing back");
    for (int n = 0; n < 4; n++)
      store_word(BASE + 32*n, 32'h3000_0000 + n);
    check_cached_word("non-LRU entry is readable", BASE + 64, 32'h3000_0002, cached);
    check("non-LRU read hit does not write back the dirty victim", d_writes == 0);
    check_cached_word("oldest entry is readable", BASE, 32'h3000_0000, cached);
    check("read hit does not write back a dirty victim", d_writes == 0);
    store_word(BASE + 128, 32'h3000_0004);
    check("LRU store miss writes back B", d_writes == 1 &&
          observe_ram_word(BASE + 32) == 32'h3000_0001 &&
          observe_ram_word(BASE) == 0);
    check_cached_word("recently read A survives replacement", BASE, 32'h3000_0000, cached);
    before_reads = d_reads;
    check_load("evicted B is restored from RAM", BASE + 32, WIDTH_WORD, 32'h3000_0001, 0);
    check("evicted B required a RAM read", d_reads == before_reads + 1);

    begin_case(20, "write hit updates LRU and preserves data");
    for (int n = 0; n < 4; n++)
      store_word(BASE + 32*n, 32'h4000_0000 + n);
    store_word(BASE, 32'hface_cafe);
    check("write hit does not evict a dirty entry", d_writes == 0);
    store_word(BASE + 128, 32'h4000_0004);
    check("write hit makes B the dirty victim", d_writes == 1 &&
          observe_ram_word(BASE + 32) == 32'h4000_0001 &&
          observe_ram_word(BASE) == 0);
    check_cached_word("updated A remains cached", BASE, 32'hface_cafe, cached);
    check_cached_word("C remains cached", BASE + 64, 32'h4000_0002, cached);
    check_cached_word("D remains cached", BASE + 96, 32'h4000_0003, cached);

    begin_case(21, "read miss replaces least recently used clean word");
    for (int n = 0; n < 5; n++)
      put_word(BASE + 32*n, 32'h5000_0000 + n);
    for (int n = 0; n < 4; n++) begin
      check_load($sformatf("populate clean entry %0d", n), BASE + 32*n,
                 WIDTH_WORD, 32'h5000_0000 + n, 0);
      settle_bus();
    end
    check_cached_word("clean A promoted by read", BASE, 32'h5000_0000, cached);
    check_load("clean read miss allocates E", BASE + 128, WIDTH_WORD, 32'h5000_0004, 0);
    settle_bus();
    check("clean LRU replacement does not write back", d_writes == 0);
    check_cached_word("clean A survives replacement", BASE, 32'h5000_0000, cached);
    before_reads = d_reads;
    check_load("clean B was replaced", BASE + 32, WIDTH_WORD, 32'h5000_0001, 0);
    check("clean B requires another RAM read", d_reads == before_reads + 1);

    begin_case(22, "dirty LRU writeback under bus wait states");
    for (int n = 0; n < 4; n++)
      store_word(BASE + 32*n, 32'h6000_0000 + n);
    bus_started = 0;
    force u_dut.memory_ahb_if.ahb_hready_i = 1'b0;
    fork
      store_word(BASE + 128, 32'h6000_0004);
      begin
        for (int n = 0; n < TIMEOUT_CYCLES; n++) begin
          @(negedge clk);
          if (u_dut.u_dcache_ctrl.ahb_busy_q && u_dut.u_dcache_ctrl.ahb_hwrite_q) begin
            bus_started = 1;
            break;
          end
        end
        check("dirty writeback reaches stalled bus", bus_started);
        repeat (5) @(negedge clk);
        check("dirty victim remains stable during writeback stall",
              bus_started && u_dut.u_dcache_ctrl.ahb_busy_q &&
              u_dut.u_dcache_ctrl.ahb_haddr_q === BASE &&
              u_dut.u_dcache_ctrl.ahb_hwdata_word_q === 32'h6000_0000 &&
              !d_cache_if.resp_valid);
        release u_dut.memory_ahb_if.ahb_hready_i;
      end
    join
    check("stalled writeback commits the LRU victim",
          d_writes == 1 && observe_ram_word(BASE) == 32'h6000_0000);
    check_cached_word("new entry survives stalled writeback", BASE + 128, 32'h6000_0004, cached);

    $display("\n=== MEMORY SUMMARY: checks=%0d passed=%0d failed=%0d ===",
             checks, checks - failures, failures);
    if (vcd_file != "")
      $dumpflush;
    if (failures != 0)
      $fatal(1, "%0d memory subsystem checks failed", failures);
    $finish;
  end
endmodule
