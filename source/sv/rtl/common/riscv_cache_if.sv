interface riscv_cache_if;
  logic        req_valid;
  logic        req_ready;
  logic [31:0] req_addr;
  logic        req_write;
  logic [1:0]  req_width;
  logic        req_sign_ext;
  logic [31:0] req_wdata;

  logic        resp_valid;
  logic        resp_ready;
  logic [31:0] resp_rdata;
  logic        resp_error;
  logic        stall;

  modport core (
    output req_valid,
    output req_addr,
    output req_write,
    output req_width,
    output req_sign_ext,
    output req_wdata,
    output resp_ready,
    input  req_ready,
    input  resp_valid,
    input  resp_rdata,
    input  resp_error,
    input  stall
  );

  modport cache (
    input  req_valid,
    input  req_addr,
    input  req_write,
    input  req_width,
    input  req_sign_ext,
    input  req_wdata,
    input  resp_ready,
    output req_ready,
    output resp_valid,
    output resp_rdata,
    output resp_error,
    output stall
  );
endinterface
