// -----------------------------------------------------------------------------
// Module      : riscv_dcache_ctrl
// File        : riscv_dcache_ctrl.sv
// Author      : Eugenio Ressa
// Date        : 2026-07-29
// Version     : v1.0
//
// Functionality
// - Wraps set_associative_cache to provide the same core-side memory
//   interface previously offered by riscv_dmem (req/addr/we/width/sign_ext/
//   wdata -> rdata/rvalid), plus a stall output for the WB stage/pipeline.
// - set_associative_cache only stores whole 32-bit words and has no
//   byte/halfword support: this controller performs the width/sign
//   extension for loads, and a read-modify-write sequence for partial
//   stores (sb/sh), so lb/lh/lw/lbu/lhu/sb/sh/sw all keep working.
// - Drives an AHB-Lite master interface to service cache refills and
//   dirty-line write-backs, holding the address phase through wait states.
//
// Integration Notes
// - set_associative_cache exposes no explicit "operation done" signal: an
//   access may need an eviction write-back before it can proceed, and that
//   need only becomes visible on RAM_wr_req_o one cycle after the fact.
//   This controller therefore considers an access complete only after 2
//   consecutive cycles with RAM_read_req_o and RAM_wr_req_o both low
//   (bounded, generic "quiescence" detection that covers this 1-cycle
//   detection lag regardless of which internal path was taken).
// - stall_o freezes the calling stage's own output registers (ID/EX) for
//   the whole access, so load_valid/load_rd stay correctly paired with the
//   in-flight instruction until WB consumes the result. Because that
//   freeze/unfreeze is registered, so the controller waits for the producer
//   to withdraw a completed request before accepting another transaction.
// - Known simplification: a line fetched to service a read miss is NOT
//   written back into the cache array (no write-allocate-on-load-miss).
//   The returned load value is always correct (taken directly from the
//   AHB read), but repeated loads to that line will keep missing until a
//   store touches it. Stores always populate/refresh the cache. This
//   keeps the controller simpler; revisit if read-miss locality matters.
// - stall_o must be held by the caller (WB stage) to freeze the whole
//   pipeline (ID/EX output registers and, transitively, IF) for as long as
//   an access is in flight, exactly like the existing load-use stall.
// -----------------------------------------------------------------------------
module riscv_dcache_ctrl #(
  parameter int NUM_SETS = 8,
  parameter int NUM_WAYS = 4,
  parameter int TAG_SIZE = 27,
  parameter int LINE_WORDS  = 8,
  parameter int LINE_LENGTH = 2**LINE_WORDS
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  riscv_cache_if.cache cache_if,
  output logic        stall_o,
  riscv_ahb_if.master ahb_if
);

  // AHB-Lite HTRANS/HSIZE encodings (see riscv_icache for the same subset).
  localparam logic [1:0] HTRANS_IDLE   = 2'b00;
  localparam logic [1:0] HTRANS_NONSEQ = 2'b10;
  localparam logic [2:0] HSIZE_LINE    = 3'($clog2(LINE_WORDS) + 2);

  // Access widths on the core-side interface (mirrors riscv_dmem's encoding).
  localparam logic [1:0] WIDTH_BYTE = 2'b00;
  localparam logic [1:0] WIDTH_HALF = 2'b01;
  localparam logic [1:0] WIDTH_WORD = 2'b10;

  // -----------------------------------------------------------------------
  // set_associative_cache instance and its RAM-side handshake.
  // -----------------------------------------------------------------------
  logic        dc_en;
  logic        dc_we;
  logic [31:0] dc_addr;
  logic [31:0] dc_wdata;
  logic [31:0] dc_rdata;
  logic        dc_hit;
  logic        dc_miss;

  logic [31:0] ram_rd_addr;
  logic        ram_rd_req;
  logic [31:0] ram_wr_addr;
  logic        ram_wr_req;
  logic [31:0] ram_wr_data;
  logic        ram_rd_ack;
  logic        ram_wr_ack;
  logic [31:0] ahb_rdata_word;

  set_associative_cache #(
    .NUM_SETS   (NUM_SETS),
    .NUM_WAYS   (NUM_WAYS),
    .BLOCK_SIZE (32),
    .TAG_SIZE   (TAG_SIZE)
  ) u_cache (
    .clk_i          (clk_i),
    .rst_ni         (rst_ni),
    .en_i           (dc_en),
    .addr_i         (dc_addr),
    .wdata_i        (dc_wdata),
    .we_i           (dc_we),
    .rdata_o        (dc_rdata),
    .hit_o          (dc_hit),
    .miss_o         (dc_miss),
    .RAM_addr_o     (ram_rd_addr),
    .RAM_read_req_o (ram_rd_req),
    .RAM_data_i     (ahb_rdata_word),
    .RAM_read_ack_i (ram_rd_ack),
    .RAM_wr_addr_o  (ram_wr_addr),
    .RAM_wr_req_o   (ram_wr_req),
    .RAM_wr_data_o  (ram_wr_data),
    .RAM_wr_ack_i   (ram_wr_ack)
  );

  // Cache is busy servicing a miss refill or a dirty-line write-back
  // whenever either RAM request line is active.
  logic ram_busy;
  assign ram_busy = ram_rd_req | ram_wr_req;

  // -----------------------------------------------------------------------
  // AHB-Lite read/write master: services whichever of RAM_read_req_o /
  // RAM_wr_req_o is currently active. The cache never asserts both at the
  // same time, so a single-outstanding-transfer master is sufficient.
  // -----------------------------------------------------------------------
  logic [31:0] ahb_haddr_q;
  logic [1:0]  ahb_htrans_q;
  logic        ahb_hwrite_q;
  logic [31:0] ahb_hwdata_word_q;
  logic        ahb_busy_q;

  assign ahb_if.ahb_haddr_o  = ahb_haddr_q;
  assign ahb_if.ahb_htrans_o = ahb_htrans_q;
  assign ahb_if.ahb_hwrite_o = ahb_hwrite_q;
  assign ahb_if.ahb_hsize_o  = HSIZE_LINE;

  function automatic logic [31:0] select_line_word(
    input logic [LINE_LENGTH-1:0] line_data,
    input logic [31:0]            addr
  );
    logic [31:0] result;
    int          idx;
    begin
      idx = int'(addr[$clog2(LINE_WORDS)+1:2]);
      result = line_data[(idx+1)*32-1 -: 32];
      select_line_word = result;
    end
  endfunction

  function automatic logic [LINE_LENGTH-1:0] place_line_word(
    input logic [31:0] word_data,
    input logic [31:0] addr
  );
    logic [LINE_LENGTH-1:0] result;
    int                     idx;
    begin
      result = '0;
      idx = int'(addr[$clog2(LINE_WORDS)+1:2]);
      result[(idx+1)*32-1 -: 32] = word_data;
      place_line_word = result;
    end
  endfunction

  assign ahb_if.ahb_hwdata_o = place_line_word(ahb_hwdata_word_q, ahb_haddr_q);
  assign ahb_rdata_word = select_line_word(ahb_if.ahb_hrdata_i, ahb_haddr_q);

  // Acks are combinational so they land in the same cycle as ahb_hready_i,
  // matching the cycle in which the cache samples RAM_data_i/RAM_read_ack_i.
  assign ram_rd_ack = ahb_busy_q & ahb_if.ahb_hready_i & ~ahb_hwrite_q;
  assign ram_wr_ack = ahb_busy_q & ahb_if.ahb_hready_i &  ahb_hwrite_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      ahb_haddr_q  <= 32'h0000_0000;
      ahb_htrans_q <= HTRANS_IDLE;
      ahb_hwrite_q <= 1'b0;
      ahb_hwdata_word_q <= 32'h0000_0000;
      ahb_busy_q   <= 1'b0;
    end else if (!ahb_busy_q) begin
      if (ram_rd_req) begin
        ahb_busy_q   <= 1'b1;
        ahb_haddr_q  <= ram_rd_addr;
        ahb_htrans_q <= HTRANS_NONSEQ;
        ahb_hwrite_q <= 1'b0;
      end else if (ram_wr_req) begin
        ahb_busy_q   <= 1'b1;
        ahb_haddr_q  <= ram_wr_addr;
        ahb_htrans_q <= HTRANS_NONSEQ;
        ahb_hwrite_q <= 1'b1;
        ahb_hwdata_word_q <= ram_wr_data;
      end else begin
        ahb_htrans_q <= HTRANS_IDLE;
      end
    end else if (ahb_if.ahb_hready_i) begin
      // Data phase completes this cycle (ack pulses combinationally above);
      // go back to idle and wait for the next RAM request, if any.
      ahb_busy_q   <= 1'b0;
      ahb_htrans_q <= HTRANS_IDLE;
    end
    // else: wait state (HREADY == 0): HADDR/HTRANS/HWRITE/HWDATA held
    // stable by simply not being reassigned.
  end

  // -----------------------------------------------------------------------
  // Width extraction (loads) and merge (partial stores) helper functions.
  // Mirrors the byte/halfword handling already used by riscv_dmem.
  // -----------------------------------------------------------------------
  function automatic logic [31:0] extract_width(
    input logic [31:0] word,
    input logic [1:0]  width,
    input logic        sign_ext,
    input logic [1:0]  byte_off
  );
    logic [31:0] result;
    begin
      unique case (width)
        WIDTH_BYTE: begin
          case (byte_off)
            2'b00: result = sign_ext ? {{24{word[7]}},  word[7:0]}   : {24'h0, word[7:0]};
            2'b01: result = sign_ext ? {{24{word[15]}}, word[15:8]}  : {24'h0, word[15:8]};
            2'b10: result = sign_ext ? {{24{word[23]}}, word[23:16]} : {24'h0, word[23:16]};
            2'b11: result = sign_ext ? {{24{word[31]}}, word[31:24]} : {24'h0, word[31:24]};
          endcase
        end
        WIDTH_HALF: begin
          case (byte_off[1])
            1'b0: result = sign_ext ? {{16{word[15]}}, word[15:0]}  : {16'h0, word[15:0]};
            1'b1: result = sign_ext ? {{16{word[31]}}, word[31:16]} : {16'h0, word[31:16]};
          endcase
        end
        default: result = word; // WIDTH_WORD
      endcase
      extract_width = result;
    end
  endfunction

  function automatic logic [31:0] merge_width(
    input logic [31:0] old_word,
    input logic [31:0] new_payload,
    input logic [1:0]  width,
    input logic [1:0]  byte_off
  );
    logic [31:0] result;
    begin
      result = old_word;
      unique case (width)
        WIDTH_BYTE: begin
          case (byte_off)
            2'b00: result[7:0]   = new_payload[7:0];
            2'b01: result[15:8]  = new_payload[7:0];
            2'b10: result[23:16] = new_payload[7:0];
            2'b11: result[31:24] = new_payload[7:0];
          endcase
        end
        WIDTH_HALF: begin
          case (byte_off[1])
            1'b0: result[15:0]  = new_payload[15:0];
            1'b1: result[31:16] = new_payload[15:0];
          endcase
        end
        default: result = new_payload; // WIDTH_WORD (not used on this path)
      endcase
      merge_width = result;
    end
  endfunction

  // -----------------------------------------------------------------------
  // Top-level access controller: dispatches loads, full-word stores, and
  // read-modify-write partial stores, waiting for RAM quiescence between
  // phases (see header note on why a fixed "done" signal is not available).
  //
  // The controller supports both a pipeline-held request and a ready/valid
  // producer that withdraws its request immediately after acceptance.
  // -----------------------------------------------------------------------
  typedef enum logic [2:0] {
    ST_IDLE,
    ST_LOAD,
    ST_RMW_READ,
    ST_STORE,
    ST_RESP,
    ST_WAIT_DROP
  } dc_state_e;

  dc_state_e   dc_state_q;
  logic [31:0] req_addr_q;
  logic [1:0]  req_width_q;
  logic        req_sign_ext_q;
  logic [31:0] store_wdata_q;   // raw payload (RMW) or final word to commit (store)
  logic [1:0]  quiet_cnt_q;
  logic        miss_occurred_q;
  logic [31:0] refill_word_q;   // word captured directly from the AHB read data phase
  logic [31:0] response_data_q;
  logic        req_dropped_q;

  assign cache_if.req_ready = (dc_state_q == ST_IDLE);
  assign cache_if.resp_valid = (dc_state_q == ST_RESP);
  assign cache_if.resp_rdata = response_data_q;
  assign cache_if.resp_error = 1'b0;
  assign cache_if.stall = stall_o;

  // Drive the cache from the currently active phase.
  always_comb begin
    dc_en    = 1'b0;
    dc_we    = 1'b0;
    dc_addr  = req_addr_q;
    dc_wdata = store_wdata_q;

    unique case (dc_state_q)
      ST_LOAD, ST_RMW_READ: begin
        dc_en = 1'b1;
        dc_we = 1'b0;
      end
      ST_STORE: begin
        dc_en = 1'b1;
        dc_we = 1'b1;
      end
      default: begin // No cache access is active in these controller states.
      end
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      dc_state_q      <= ST_IDLE;
      req_addr_q      <= 32'h0000_0000;
      req_width_q     <= WIDTH_WORD;
      req_sign_ext_q  <= 1'b0;
      store_wdata_q   <= 32'h0000_0000;
      quiet_cnt_q     <= 2'd0;
      miss_occurred_q <= 1'b0;
      refill_word_q   <= 32'h0000_0000;
      response_data_q <= 32'h0000_0000;
      req_dropped_q   <= 1'b0;
    end else begin
      if ((dc_state_q != ST_IDLE) && !cache_if.req_valid)
        req_dropped_q <= 1'b1;

      // Capture the AHB read data the instant it is acked, regardless of
      // which phase is active (harmless when not on a read phase).
      if (ram_rd_ack) begin
        refill_word_q <= ahb_rdata_word;
      end

      unique case (dc_state_q)
        ST_IDLE: begin
          quiet_cnt_q     <= 2'd0;
          miss_occurred_q <= 1'b0;
          if (cache_if.req_valid & cache_if.req_ready) begin
            req_addr_q     <= cache_if.req_addr;
            req_width_q    <= cache_if.req_width;
            req_sign_ext_q <= cache_if.req_sign_ext;
            req_dropped_q  <= 1'b0;
            if (cache_if.req_write) begin
              store_wdata_q <= cache_if.req_wdata;
              dc_state_q    <= (cache_if.req_width == WIDTH_WORD) ? ST_STORE : ST_RMW_READ;
            end else begin
              dc_state_q <= ST_LOAD;
            end
          end
        end

        ST_LOAD: begin
          if (ram_busy) begin
            quiet_cnt_q     <= 2'd0;
            miss_occurred_q <= 1'b1;
          end else if (quiet_cnt_q != 2'd2) begin
            quiet_cnt_q <= quiet_cnt_q + 2'd1;
          end else begin
            response_data_q <= extract_width(miss_occurred_q ? refill_word_q : dc_rdata,
                                             req_width_q, req_sign_ext_q, req_addr_q[1:0]);
            dc_state_q <= ST_RESP;
          end
        end

        ST_RMW_READ: begin
          if (ram_busy) begin
            quiet_cnt_q     <= 2'd0;
            miss_occurred_q <= 1'b1;
          end else if (quiet_cnt_q != 2'd2) begin
            quiet_cnt_q <= quiet_cnt_q + 2'd1;
          end else begin
            store_wdata_q   <= merge_width(miss_occurred_q ? refill_word_q : dc_rdata,
                                            store_wdata_q, req_width_q, req_addr_q[1:0]);
            quiet_cnt_q     <= 2'd0;
            miss_occurred_q <= 1'b0;
            dc_state_q      <= ST_STORE;
          end
        end

        ST_STORE: begin
          if (ram_busy) begin
            quiet_cnt_q <= 2'd0;
          end else if (quiet_cnt_q != 2'd2) begin
            quiet_cnt_q <= quiet_cnt_q + 2'd1;
          end else begin
            response_data_q <= '0;
            dc_state_q <= ST_RESP;
          end
        end

        ST_RESP: begin
          if (cache_if.resp_ready)
            dc_state_q <= req_dropped_q ? ST_IDLE : ST_WAIT_DROP;
        end

        ST_WAIT_DROP: begin
          if (!cache_if.req_valid)
            dc_state_q <= ST_IDLE;
        end

        default: dc_state_q <= ST_IDLE;
      endcase
    end
  end

  // Keep the pipeline stopped through response acceptance, then wait for the
  // held ID/EX request to be withdrawn before accepting the next operation.
  assign stall_o = ((dc_state_q == ST_IDLE) && cache_if.req_valid) |
                   (dc_state_q == ST_LOAD)     |
                   (dc_state_q == ST_RMW_READ) |
                   (dc_state_q == ST_STORE)    |
                   (dc_state_q == ST_RESP);

endmodule
