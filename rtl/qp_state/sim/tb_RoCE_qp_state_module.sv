`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// Self-checking testbench for RoCE_qp_state_module
//
// The environment `qp_state_env` is parameterised on N_QUEUE_PAIRS and contains
//   - the DUT
//   - a behavioural reference model of the QP table (mdl[])
//   - passive monitors/scoreboards (context port, spy port, CM status, QPN offers)
//   - the directed test sequence
// The top level instantiates it for N = 1, 2, 4, 6 and 32 and aggregates results.
//
// Conventions
//   - TB drives on `step()` boundaries (posedge + 1ns), monitors sample at posedge.
//   - Requests are only issued while the DUT is idle (cm_qp_ready == 1).
// -----------------------------------------------------------------------------

module qp_state_env #(
  parameter int N = 2
) (
  output logic done,
  output int   n_errors,
  output int   n_checks
);

  import RoCE_params::*;

  localparam int W  = (N > 1) ? $clog2(N) : 1;
  localparam int NP = 2**W;            // table depth (N valid + NP-N INVALID padding)
  localparam int TO = 50*NP + 400;     // generic timeout in cycles

  localparam logic [2:0] S_RESET = 3'd0, S_INIT = 3'd1, S_RTS = 3'd3,
                         S_ERROR = 3'd6, S_INVALID = 3'd7;

  // ---------------------------------------------------------------------------
  // Clock / DUT signals
  // ---------------------------------------------------------------------------
  logic clk = 0;
  logic rst = 1;
  always #5 clk = ~clk;

  logic        cm_qp_valid = 0;
  logic        cm_qp_ready;
  logic [2 :0] cm_qp_req_type = 0;
  logic [31:0] cm_qp_r_key = 0;
  logic [23:0] cm_qp_rem_qpn = 0;
  logic [23:0] cm_qp_loc_qpn = 0;
  logic [23:0] cm_qp_rem_psn = 0;
  logic [23:0] cm_qp_loc_psn = 0;
  logic [31:0] cm_qp_rem_ip_addr = 0;
  logic [63:0] cm_qp_rem_addr = 0;

  logic        cm_qp_status_valid;
  logic [1 :0] cm_qp_status;
  logic [2 :0] cm_qp_status_state;
  logic [31:0] cm_qp_status_r_key;
  logic [23:0] cm_qp_status_rem_qpn;
  logic [23:0] cm_qp_status_loc_qpn;
  logic [23:0] cm_qp_status_rem_psn;
  logic [23:0] cm_qp_status_loc_psn;
  logic [31:0] cm_qp_status_rem_ip_addr;
  logic [63:0] cm_qp_status_rem_addr;

  logic        m_cm_next_qp_available_valid;
  logic        m_cm_next_qp_available_ready = 0;
  logic [23:0] m_cm_next_qp_available_qpn;

  logic        s_qp_close_valid = 0;
  logic        s_qp_close_ready;
  logic [23:0] s_qp_close_loc_qpn = 0;
  logic [23:0] s_qp_close_rem_psn = 0;

  logic        s_qp_context_req_valid = 0;
  logic        s_qp_context_req_ready;
  logic [23:0] s_qp_context_loc_qpn_req = 0;

  logic        m_qp_context_req_valid;
  logic [2 :0] m_qp_context_req_state;
  logic [31:0] m_qp_context_req_r_key;
  logic [23:0] m_qp_context_req_rem_qpn;
  logic [23:0] m_qp_context_req_loc_qpn;
  logic [23:0] m_qp_context_req_rem_psn;
  logic [23:0] m_qp_context_req_loc_psn;
  logic [31:0] m_qp_context_req_rem_ip_addr;
  logic [63:0] m_qp_context_req_rem_addr;

  logic        m_qp_spy_context = 0;
  logic [23:0] m_qp_spy_loc_qpn = 0;

  logic        s_qp_spy_context_valid;
  logic [2 :0] s_qp_spy_state;
  logic [31:0] s_qp_spy_r_key;
  logic [23:0] s_qp_spy_rem_qpn;
  logic [23:0] s_qp_spy_loc_qpn;
  logic [23:0] s_qp_spy_rem_psn;
  logic [23:0] s_qp_spy_rem_acked_psn;
  logic [23:0] s_qp_spy_loc_psn;
  logic [31:0] s_qp_spy_rem_ip_addr;
  logic [63:0] s_qp_spy_rem_addr;
  logic [7 :0] s_qp_spy_syndrome;

  logic        s_qp_update_context_valid = 0;
  logic        s_qp_update_context_ready;
  logic [23:0] s_qp_update_loc_qpn = 0;
  logic [23:0] s_qp_update_rem_psn = 0;

  logic        s_roce_rx_aeth_valid = 0;
  logic [23:0] s_roce_rx_aeth_psn = 0;
  logic [23:0] s_roce_rx_aeth_dest_qp = 0;
  logic [7 :0] s_roce_rx_aeth_syndrome = 0;

  RoCE_qp_state_module #(
    .N_QUEUE_PAIRS(N)
  ) dut (.*);

  // ---------------------------------------------------------------------------
  // Reference model
  // ---------------------------------------------------------------------------
  typedef struct {
    logic [2:0]  state;
    logic [31:0] rkey;
    logic [31:0] ip;
    logic [23:0] rem_qpn;
    logic [23:0] loc_qpn;
    logic [23:0] rem_psn;
    logic [23:0] loc_psn;
    logic [63:0] vaddr;
    logic [7:0]  synd;
    logic [23:0] acked;
    bit          psn_dc;   // rem_psn is "don't care" (value not specified by the spec)
  } qp_t;

  qp_t mdl [NP];

  function automatic qp_t reset_entry(input int i);
    qp_t e;
    e.state   = (i < N) ? S_RESET : S_INVALID;
    e.rkey    = 0; e.ip = 0; e.rem_qpn = 0; e.rem_psn = 0; e.loc_psn = 0;
    e.vaddr   = 0; e.synd = 0; e.acked = 0; e.psn_dc = 0;
    e.loc_qpn = 24'd256 + i;
    return e;
  endfunction

  function automatic bit inr(input logic [23:0] q);   // in-range local QPN
    return (q[23:8] == 16'd1) && (q[7:0] < NP);
  endfunction

  // ---------------------------------------------------------------------------
  // Error handling
  // ---------------------------------------------------------------------------
  string cur_tag = "";
  bit    verbose = $test$plusargs("verbose");
  bit    chk_en  = 0;

  task automatic err(input string m);
    n_errors++;
    $display("[%0t] N=%0d ERROR: %s (%s)", $time, N, m, cur_tag);
  endtask

  task automatic chk(input bit cond, input string m);
    n_checks++;
    if (!cond) err(m);
  endtask

  task automatic step(input int n = 1);
    repeat (n) begin
      @(posedge clk);
      #1;
    end
  endtask

  task automatic wait_idle();
    int t = 0;
    while (!cm_qp_ready) begin
      step();
      t++;
      if (t > TO) begin
        err("timeout waiting for cm_qp_ready");
        return;
      end
    end
  endtask

  // ---------------------------------------------------------------------------
  // Monitors
  // ---------------------------------------------------------------------------
  int cyc = 0;

  // expected responses (context + spy), 2 cycle latency
  int  ctx_cyc[$];
  qp_t ctx_exp[$];
  int  ctx_idx[$];
  int  spy_cyc[$];
  qp_t spy_exp[$];
  int  spy_idx[$];

  bit  ctx_hit;
  int  rq_cyc, rq_idx;
  qp_t rq_exp;

  always @(posedge clk) begin
    cyc++;
    // ---- responses first (they were requested earlier) ----
    if (m_qp_context_req_valid) begin
      if (ctx_cyc.size() == 0) begin
        if (chk_en) err("spurious m_qp_context_req_valid");
      end else begin
        rq_cyc = ctx_cyc.pop_front(); rq_exp = ctx_exp.pop_front(); rq_idx = ctx_idx.pop_front();
        chk(cyc - rq_cyc == 2, $sformatf("context port latency %0d != 2", cyc - rq_cyc));
        chk(m_qp_context_req_state   === rq_exp.state,   $sformatf("ctx[%0d] state %0d exp %0d", rq_idx, m_qp_context_req_state, rq_exp.state));
        chk(m_qp_context_req_rem_ip_addr === rq_exp.ip,  $sformatf("ctx[%0d] ip %h exp %h", rq_idx, m_qp_context_req_rem_ip_addr, rq_exp.ip));
        chk(m_qp_context_req_rem_qpn === rq_exp.rem_qpn, $sformatf("ctx[%0d] rem_qpn %h exp %h", rq_idx, m_qp_context_req_rem_qpn, rq_exp.rem_qpn));
        chk(m_qp_context_req_loc_qpn === rq_exp.loc_qpn, $sformatf("ctx[%0d] loc_qpn %h exp %h", rq_idx, m_qp_context_req_loc_qpn, rq_exp.loc_qpn));
        if (!rq_exp.psn_dc)
          chk(m_qp_context_req_rem_psn === rq_exp.rem_psn, $sformatf("ctx[%0d] rem_psn %h exp %h", rq_idx, m_qp_context_req_rem_psn, rq_exp.rem_psn));
        chk(m_qp_context_req_loc_psn === rq_exp.loc_psn, $sformatf("ctx[%0d] loc_psn %h exp %h", rq_idx, m_qp_context_req_loc_psn, rq_exp.loc_psn));
        chk(m_qp_context_req_rem_addr === rq_exp.vaddr,  $sformatf("ctx[%0d] vaddr %h exp %h", rq_idx, m_qp_context_req_rem_addr, rq_exp.vaddr));
        chk(m_qp_context_req_r_key   === rq_exp.rkey,    $sformatf("ctx[%0d] rkey %h exp %h", rq_idx, m_qp_context_req_r_key, rq_exp.rkey));
      end
    end
    if (s_qp_spy_context_valid) begin
      if (spy_cyc.size() == 0) begin
        if (chk_en) err("spurious s_qp_spy_context_valid");
      end else begin
        rq_cyc = spy_cyc.pop_front(); rq_exp = spy_exp.pop_front(); rq_idx = spy_idx.pop_front();
        chk(cyc - rq_cyc == 2, $sformatf("spy port latency %0d != 2", cyc - rq_cyc));
        chk(s_qp_spy_state   === rq_exp.state,   $sformatf("spy[%0d] state %0d exp %0d", rq_idx, s_qp_spy_state, rq_exp.state));
        chk(s_qp_spy_rem_ip_addr === rq_exp.ip,  $sformatf("spy[%0d] ip %h exp %h", rq_idx, s_qp_spy_rem_ip_addr, rq_exp.ip));
        chk(s_qp_spy_rem_qpn === rq_exp.rem_qpn, $sformatf("spy[%0d] rem_qpn %h exp %h", rq_idx, s_qp_spy_rem_qpn, rq_exp.rem_qpn));
        chk(s_qp_spy_loc_qpn === rq_exp.loc_qpn, $sformatf("spy[%0d] loc_qpn %h exp %h", rq_idx, s_qp_spy_loc_qpn, rq_exp.loc_qpn));
        if (!rq_exp.psn_dc)
          chk(s_qp_spy_rem_psn === rq_exp.rem_psn, $sformatf("spy[%0d] rem_psn %h exp %h", rq_idx, s_qp_spy_rem_psn, rq_exp.rem_psn));
        chk(s_qp_spy_loc_psn === rq_exp.loc_psn, $sformatf("spy[%0d] loc_psn %h exp %h", rq_idx, s_qp_spy_loc_psn, rq_exp.loc_psn));
        chk(s_qp_spy_rem_addr === rq_exp.vaddr,  $sformatf("spy[%0d] vaddr %h exp %h", rq_idx, s_qp_spy_rem_addr, rq_exp.vaddr));
        chk(s_qp_spy_r_key   === rq_exp.rkey,    $sformatf("spy[%0d] rkey %h exp %h", rq_idx, s_qp_spy_r_key, rq_exp.rkey));
        chk(s_qp_spy_syndrome === rq_exp.synd,   $sformatf("spy[%0d] syndrome %h exp %h", rq_idx, s_qp_spy_syndrome, rq_exp.synd));
        if (rq_idx < N)
          chk(s_qp_spy_rem_acked_psn === rq_exp.acked, $sformatf("spy[%0d] acked_psn %h exp %h", rq_idx, s_qp_spy_rem_acked_psn, rq_exp.acked));
      end
    end

    // ---- requests ----
    ctx_hit = s_qp_context_req_valid && s_qp_context_req_ready;
    if (ctx_hit && inr(s_qp_context_loc_qpn_req)) begin
      ctx_cyc.push_back(cyc);
      ctx_idx.push_back(s_qp_context_loc_qpn_req[7:0]);
      ctx_exp.push_back(mdl[s_qp_context_loc_qpn_req[7:0]]);
    end
    // spy has LOW priority: ignored when a context request is present
    if (m_qp_spy_context && !ctx_hit && inr(m_qp_spy_loc_qpn)) begin
      spy_cyc.push_back(cyc);
      spy_idx.push_back(m_qp_spy_loc_qpn[7:0]);
      spy_exp.push_back(mdl[m_qp_spy_loc_qpn[7:0]]);
    end
  end

  // always-1 ready on context request port
  always @(posedge clk) if (!rst && chk_en) chk(s_qp_context_req_ready === 1'b1, "s_qp_context_req_ready must be always 1");

  // CM status pulses
  int          st_cnt = 0;
  bit          st_err_last;
  logic [1:0]  st_raw_last;
  logic [2:0]  st_state_last;
  logic [31:0] st_rkey_last, st_ip_last;
  logic [23:0] st_rem_qpn_last, st_loc_qpn_last, st_rem_psn_last, st_loc_psn_last;
  logic [63:0] st_vaddr_last;
  always @(posedge clk) begin
    if (cm_qp_status_valid) begin
      st_cnt++;
      st_raw_last     = cm_qp_status;
      st_err_last     = (cm_qp_status != 2'b00);
      st_state_last   = cm_qp_status_state;
      st_rkey_last    = cm_qp_status_r_key;
      st_ip_last      = cm_qp_status_rem_ip_addr;
      st_rem_qpn_last = cm_qp_status_rem_qpn;
      st_loc_qpn_last = cm_qp_status_loc_qpn;
      st_rem_psn_last = cm_qp_status_rem_psn;
      st_loc_psn_last = cm_qp_status_loc_psn;
      st_vaddr_last   = cm_qp_status_rem_addr;
    end
  end

  // ready pulses on update / close ports
  int close_rdy_cnt = 0, update_rdy_cnt = 0;
  always @(posedge clk) begin
    if (s_qp_close_ready)          close_rdy_cnt++;
    if (s_qp_update_context_ready) update_rdy_cnt++;
  end

  // next-QP-available offers
  int          offers_cnt = 0;
  logic [23:0] last_offer;
  logic        pv = 0, pr = 0;
  logic [23:0] pq = 0;
  always @(posedge clk) begin
    if (chk_en && !rst) begin
      if (m_cm_next_qp_available_valid && m_cm_next_qp_available_ready) begin
        offers_cnt++;
        last_offer = m_cm_next_qp_available_qpn;
        if (verbose) $display("[%0t] N=%0d offer taken: %0d", $time, N, m_cm_next_qp_available_qpn);
        chk(inr(m_cm_next_qp_available_qpn) && m_cm_next_qp_available_qpn[7:0] < N,
            $sformatf("offered QPN %0d out of range", m_cm_next_qp_available_qpn));
        if (inr(m_cm_next_qp_available_qpn) && m_cm_next_qp_available_qpn[7:0] < N)
          chk(mdl[m_cm_next_qp_available_qpn[7:0]].state == S_RESET,
              $sformatf("offered QPN %0d is not free (state %0d)", m_cm_next_qp_available_qpn, mdl[m_cm_next_qp_available_qpn[7:0]].state));
      end
      // valid/data must be stable until accepted
      if (pv && !pr) begin
        chk(m_cm_next_qp_available_valid === 1'b1, "next_qp_available valid dropped before ready");
        chk(m_cm_next_qp_available_qpn === pq,    "next_qp_available qpn changed before ready");
      end
    end
    pv <= m_cm_next_qp_available_valid;
    pr <= m_cm_next_qp_available_ready;
    pq <= m_cm_next_qp_available_qpn;
  end

  // ---------------------------------------------------------------------------
  // Driver tasks
  // ---------------------------------------------------------------------------
  task automatic ctx_req(input logic [23:0] q);
    s_qp_context_req_valid = 1; s_qp_context_loc_qpn_req = q;
    step();
    s_qp_context_req_valid = 0;
  endtask

  task automatic spy_req(input logic [23:0] q);
    m_qp_spy_context = 1; m_qp_spy_loc_qpn = q;
    step();
    m_qp_spy_context = 0;
  endtask

  // Read back every entry through both ports; monitors compare against the model
  task automatic check_all(input string tag);
    cur_tag = tag;
    for (int i = 0; i < NP; i++) begin
      ctx_req(24'd256 + i);
      spy_req(24'd256 + i);
    end
    step(5);
    chk(ctx_cyc.size() == 0, "missing context response");
    chk(spy_cyc.size() == 0, "missing spy response");
  endtask

  task automatic cm_req(input logic [2:0] t, input logic [23:0] loc,
                        input logic [23:0] rq, input logic [23:0] rp, input logic [23:0] lp,
                        input logic [31:0] ip, input logic [63:0] va, input logic [31:0] rk);
    wait_idle();
    if (verbose) $display("[%0t] N=%0d cm_req type=%0d qpn=%0d (%s)", $time, N, t, loc, cur_tag);
    cm_qp_req_type = t; cm_qp_loc_qpn = loc; cm_qp_rem_qpn = rq; cm_qp_rem_psn = rp;
    cm_qp_loc_psn = lp; cm_qp_rem_ip_addr = ip; cm_qp_rem_addr = va; cm_qp_r_key = rk;
    cm_qp_valid = 1;
    step();
    cm_qp_valid = 0;
    wait_idle();
    step(4);
  endtask

  // ---- CM: open (+ implicit RTS) -----------------------------------------
  task automatic cm_open(input logic [23:0] loc);
    qp_t e; int idx; bit ok; int s0;
    logic [23:0] rq = $urandom, rp = $urandom, lp = $urandom;
    logic [31:0] ip = $urandom, rk = $urandom;
    logic [63:0] va = {$urandom, $urandom};
    idx = loc[7:0];
    ok  = inr(loc) && (mdl[idx].state == S_RESET);
    s0  = st_cnt;
    cm_req(REQ_OPEN_QP, loc, rq, rp, lp, ip, va, rk);
    if (!inr(loc)) begin
      chk(st_cnt == s0, "open out-of-range: no status expected");
    end else begin
      chk(st_cnt == s0 + 1, $sformatf("open qp %0d: expected exactly 1 status pulse, got %0d", loc, st_cnt - s0));
      chk(st_err_last == !ok, $sformatf("open qp %0d: status error=%0d expected %0d", loc, st_err_last, !ok));
      if (ok) begin
        e = mdl[idx];
        e.state = S_RTS; e.rkey = rk; e.ip = ip; e.rem_qpn = rq; e.loc_qpn = loc;
        e.rem_psn = rp; e.loc_psn = lp; e.vaddr = va; e.synd = 0; e.acked = 0; e.psn_dc = 0;
        mdl[idx] = e;
      end
    end
  endtask

  // ---- CM: modify to RTS (stand-alone; only legal from INIT, so errors here)
  task automatic cm_rts(input logic [23:0] loc);
    int s0 = st_cnt;
    cm_req(REQ_MODIFY_QP_RTS, loc, $urandom, $urandom, $urandom, $urandom, {$urandom, $urandom}, $urandom);
    if (!inr(loc)) chk(st_cnt == s0, "rts out-of-range: no status expected");
    else begin
      chk(st_cnt == s0 + 1, $sformatf("rts qp %0d: expected exactly 1 status pulse, got %0d", loc, st_cnt - s0));
      chk(st_err_last == (mdl[loc[7:0]].state != S_INIT), $sformatf("rts qp %0d: wrong status", loc));
    end
  endtask

  // ---- CM: close ---------------------------------------------------------
  task automatic cm_close(input logic [23:0] loc);
    int idx; bit ok; int s0; qp_t e;
    idx = loc[7:0];
    ok  = inr(loc) && (mdl[idx].state != S_RESET) && (mdl[idx].state != S_INVALID);
    s0  = st_cnt;
    cm_req(REQ_CLOSE_QP, loc, 0, 0, 0, 0, 0, 0);
    if (!inr(loc)) chk(st_cnt == s0, "close out-of-range: no status expected");
    else begin
      chk(st_cnt == s0 + 1, $sformatf("close qp %0d: expected exactly 1 status pulse, got %0d", loc, st_cnt - s0));
      chk(st_err_last == !ok, $sformatf("close qp %0d: status error=%0d expected %0d", loc, st_err_last, !ok));
      if (ok) begin
        e = mdl[idx];
        e.state = S_RESET; e.synd = 0; e.psn_dc = 1;
        mdl[idx] = e;
      end
    end
  endtask

  // ---- CM: fetch ---------------------------------------------------------
  task automatic cm_fetch(input logic [23:0] loc);
    int idx; int s0; qp_t e;
    idx = loc[7:0]; s0 = st_cnt;
    cm_req(REQ_FETCH_QP_INFO, loc, 0, 0, 0, 0, 0, 0);
    if (!inr(loc)) chk(st_cnt == s0, "fetch out-of-range: no status expected");
    else begin
      e = mdl[idx];
      chk(st_cnt == s0 + 1, $sformatf("fetch qp %0d: expected exactly 1 status pulse, got %0d", loc, st_cnt - s0));
      if (idx < N)
        chk(st_err_last == (e.state == S_RESET || e.state == S_ERROR), $sformatf("fetch qp %0d: status error=%0d for state %0d", loc, st_err_last, e.state));
      chk(st_state_last   === e.state,   $sformatf("fetch qp %0d: state", loc));
      chk(st_rkey_last    === e.rkey,    $sformatf("fetch qp %0d: rkey", loc));
      chk(st_ip_last      === e.ip,      $sformatf("fetch qp %0d: ip", loc));
      chk(st_rem_qpn_last === e.rem_qpn, $sformatf("fetch qp %0d: rem_qpn", loc));
      chk(st_loc_qpn_last === e.loc_qpn, $sformatf("fetch qp %0d: loc_qpn", loc));
      if (!e.psn_dc) chk(st_rem_psn_last === e.rem_psn, $sformatf("fetch qp %0d: rem_psn", loc));
      chk(st_loc_psn_last === e.loc_psn, $sformatf("fetch qp %0d: loc_psn", loc));
      chk(st_vaddr_last   === e.vaddr,   $sformatf("fetch qp %0d: vaddr", loc));
    end
  endtask

  // ---- TX side: update rem psn ------------------------------------------
  task automatic tx_update(input logic [23:0] loc, input logic [23:0] psn);
    int c0 = update_rdy_cnt; int t = 0; qp_t e;
    wait_idle();
    s_qp_update_context_valid = 1; s_qp_update_loc_qpn = loc; s_qp_update_rem_psn = psn;
    if (inr(loc)) begin
      step();
      while (!s_qp_update_context_ready && t < TO) begin step(); t++; end
      chk(s_qp_update_context_ready === 1'b1, "update: ready never asserted");
      step();                        // handshake edge
      s_qp_update_context_valid = 0;
      wait_idle(); step(4);
      chk(update_rdy_cnt == c0 + 1, "update: ready must pulse exactly once");
      e = mdl[loc[7:0]]; e.rem_psn = psn; e.synd = 0; e.psn_dc = 0; mdl[loc[7:0]] = e;
    end else begin
      step(8);
      s_qp_update_context_valid = 0;
      wait_idle(); step(4);
      chk(update_rdy_cnt == c0, "update out-of-range: ready must not assert");
    end
  endtask

  // ---- TX side: close qp (error) -----------------------------------------
  task automatic tx_close(input logic [23:0] loc, input logic [23:0] psn);
    int c0 = close_rdy_cnt; int t = 0; qp_t e;
    wait_idle();
    s_qp_close_valid = 1; s_qp_close_loc_qpn = loc; s_qp_close_rem_psn = psn;
    if (inr(loc)) begin
      step();
      while (!s_qp_close_ready && t < TO) begin step(); t++; end
      chk(s_qp_close_ready === 1'b1, "tx close: ready never asserted");
      step();
      s_qp_close_valid = 0;
      wait_idle(); step(4);
      chk(close_rdy_cnt == c0 + 1, "tx close: ready must pulse exactly once");
      e = mdl[loc[7:0]]; e.state = S_ERROR; e.synd = 8'h9F; e.rem_psn = psn; e.psn_dc = 0; mdl[loc[7:0]] = e;
    end else begin
      step(8);
      s_qp_close_valid = 0;
      wait_idle(); step(4);
      chk(close_rdy_cnt == c0, "tx close out-of-range: ready must not assert");
    end
  endtask

  // ---- RX AETH ------------------------------------------------------------
  task automatic aeth(input logic [23:0] dest, input logic [23:0] psn, input logic [7:0] synd);
    qp_t e;
    wait_idle();
    s_roce_rx_aeth_valid = 1; s_roce_rx_aeth_dest_qp = dest; s_roce_rx_aeth_psn = psn; s_roce_rx_aeth_syndrome = synd;
    step();
    s_roce_rx_aeth_valid = 0;
    wait_idle(); step(4);
    if (inr(dest)) begin
      e = mdl[dest[7:0]];
      if (synd[6:5] == 2'b00) begin
        e.acked = psn;
      end else if (synd[6:5] == 2'b11 && synd[4:0] != 5'b0) begin
        e.state = S_ERROR; e.synd = synd; e.psn_dc = 1;
      end
      mdl[dest[7:0]] = e;
    end
  endtask

  // ---- QPN offers -----------------------------------------------------------
  task automatic get_offer(output logic [23:0] q);
    int t = 0;
    q = 0;
    m_cm_next_qp_available_ready = 1;
    while (!m_cm_next_qp_available_valid && t < TO) begin step(); t++; end
    if (!m_cm_next_qp_available_valid) err("no QPN offered (timeout)");
    q = m_cm_next_qp_available_qpn;
    step();
    m_cm_next_qp_available_ready = 0;
  endtask

  task automatic do_reset();
    chk_en = 0;
    rst = 1; step(3); rst = 0;
    for (int i = 0; i < NP; i++) begin
      qp_t e = reset_entry(i);
      e.acked = mdl[i].acked;            // ack memory is not cleared by reset
      mdl[i] = e;
    end
    ctx_cyc.delete(); ctx_exp.delete(); ctx_idx.delete();
    spy_cyc.delete(); spy_exp.delete(); spy_idx.delete();
    step(1);
    chk(cm_qp_ready === 1'b0, "cm_qp_ready must stay low while QPs are being reset");
    wait_idle(); step(3);
    chk_en = 1;
  endtask

  // ---------------------------------------------------------------------------
  // Test sequence
  // ---------------------------------------------------------------------------
  logic [23:0] q0, q1, q;
  int          oc, sw;
  bit [NP-1:0] seen;

  initial begin
    done = 0; n_errors = 0; n_checks = 0;
    for (int i = 0; i < NP; i++) mdl[i] = reset_entry(i);
    step(5);
    do_reset();

    // ------------------------------------------------------------------ T1
    cur_tag = "T1 reset state";
    check_all("T1 reset state");

    // ------------------------------------------------------------------ T2
    cur_tag = "T2 first offer";
    begin
      int t = 0;
      while (!m_cm_next_qp_available_valid && t < 100) begin step(); t++; end
      chk(m_cm_next_qp_available_valid === 1'b1, "first QPN not offered after reset");
      chk(m_cm_next_qp_available_qpn === 24'd256, "first offered QPN must be 256");
      step(20);   // ready low: valid + data must hold (checked by monitor)
      chk(m_cm_next_qp_available_valid === 1'b1 && m_cm_next_qp_available_qpn === 24'd256, "offer not held while ready=0");
    end

    // ------------------------------------------------------------------ T3
    cur_tag = "T3 out-of-range accesses";
    begin
      logic [23:0] bad [5] = '{24'd255, 24'd256 + NP, 24'd0, 24'h000200, 24'h010100 + NP};
      for (int i = 0; i < 5; i++) begin
        ctx_req(bad[i]);
        spy_req(bad[i]);
        cm_req(REQ_OPEN_QP,        bad[i], 1, 2, 3, 4, 5, 6);
        cm_req(REQ_MODIFY_QP_RTS,  bad[i], 1, 2, 3, 4, 5, 6);
        cm_req(REQ_CLOSE_QP,       bad[i], 0, 0, 0, 0, 0, 0);
        cm_req(REQ_FETCH_QP_INFO,  bad[i], 0, 0, 0, 0, 0, 0);
        tx_update(bad[i], 24'h123456);
        tx_close(bad[i], 24'h654321);
        aeth(bad[i], 24'h111111, 8'h00);
        aeth(bad[i], 24'h222222, 8'h61);
      end
      step(5);
      chk(st_cnt == 0, "out-of-range requests must produce no CM status");
      chk(ctx_cyc.size() == 0 && spy_cyc.size() == 0, "out-of-range ctx/spy requests must not respond");
      // unsupported request types on a valid QPN do nothing
      cm_req(REQ_NULL,          24'd256, 1, 2, 3, 4, 5, 6);
      cm_req(REQ_SEND_QP_INFO,  24'd256, 1, 2, 3, 4, 5, 6);
      cm_req(REQ_ERROR,         24'd256, 1, 2, 3, 4, 5, 6);
      chk(st_cnt == 0, "unsupported request types must produce no CM status");
      check_all("T3 table unchanged");
    end

    // ------------------------------------------------------------------ T4
    cur_tag = "T4 context/spy priority";
    ctx_hit = 0;
    s_qp_context_req_valid = 1; s_qp_context_loc_qpn_req = 24'd256;
    m_qp_spy_context = 1;       m_qp_spy_loc_qpn = 24'd256;
    step();
    s_qp_context_req_valid = 0; m_qp_spy_context = 0;
    step(5);
    chk(ctx_cyc.size() == 0, "context response missing (simultaneous req)");
    chk(spy_cyc.size() == 0, "spy must be dropped when a context request is present");
    // back-to-back requests, every cycle, both ports (different cycles)
    for (int k = 0; k < 6; k++) begin
      s_qp_context_req_valid = 1; s_qp_context_loc_qpn_req = 24'd256 + (k % NP);
      step();
    end
    s_qp_context_req_valid = 0; step(4);
    chk(ctx_cyc.size() == 0, "back-to-back context requests lost");

    // ------------------------------------------------------------------ T5
    cur_tag = "T5 open";
    get_offer(q0);
    chk(q0 == 24'd256, "first offered QPN must be 256");
    cm_open(q0);
    check_all("T5 after open");
    // (refused open / stand-alone RTS are exercised in T13)

    // ------------------------------------------------------------------ T7
    cur_tag = "T7 fetch";
    cm_fetch(q0);
    if (N > 1) cm_fetch(24'd256 + ((q0[7:0] + 1) % N));
    if (NP > N) cm_fetch(24'd256 + N);
    check_all("T7 after fetch");

    // ------------------------------------------------------------------ T8
    cur_tag = "T8 update";
    tx_update(q0, 24'hABCDEF);
    check_all("T8 after update");
    tx_update(q0, 24'h000001);
    check_all("T8 after 2nd update");

    // ------------------------------------------------------------------ T9
    cur_tag = "T9 aeth";
    aeth(q0, 24'h000010, 8'h00);     // ACK
    check_all("T9 after ack 1");
    aeth(q0, 24'hFFFFF0, 8'h1F);     // ACK with credits
    check_all("T9 after ack 2");
    aeth(q0, 24'h000077, 8'h25);     // RNR NAK     -> no change
    aeth(q0, 24'h000088, 8'h60);     // PSN seq err -> no change (retransmission, not an error)
    check_all("T9 after RNR/PSN-seq NAK");
    if (N > 1) begin
      aeth(24'd256 + ((q0[7:0] + 1) % N), 24'h000099, 8'h00);   // ack to a QP that is not RTS: only acked mem moves
      check_all("T9 ack to non-open qp");
    end
    aeth(q0, 24'h000020, 8'h61);     // NAK (invalid request) -> ERROR
    check_all("T9 after NAK");
    cm_fetch(q0);                    // error state -> status error
    cm_close(q0);                    // ERROR -> RESET
    check_all("T9 after close of errored qp");
    cm_close(q0);                    // already RESET -> error
    check_all("T9 after 2nd close");

    // ------------------------------------------------------------------ T10
    cur_tag = "T10 tx close";
    get_offer(q1);
    cm_open(q1);
    check_all("T10 after open");
    tx_close(q1, 24'h00BEEF);
    check_all("T10 after tx close");
    cm_fetch(q1);
    cm_close(q1);
    check_all("T10 after cm close");

    // ------------------------------------------------------------------ T11
    cur_tag = "T11 exhaust";
    // bring everything back to RESET (model aware)
    for (int i = 0; i < N; i++) if (mdl[i].state != S_RESET) cm_close(24'd256 + i);
    // any pending offer must still be a free QP; drain it
    seen = '0;
    for (int k = 0; k < N; k++) begin
      get_offer(q);
      chk(q[7:0] < N && !seen[q[7:0]], $sformatf("QP %0d offered twice / out of range (k=%0d)", q, k));
      if (q[7:0] < NP) seen[q[7:0]] = 1;
      cm_open(q);
    end
    check_all("T11 all open");
    oc = offers_cnt;
    m_cm_next_qp_available_ready = 1;
    step(100);
    m_cm_next_qp_available_ready = 0;
    chk(offers_cnt == oc, "QPN offered although all QPs are in use");
    chk(m_cm_next_qp_available_valid === 1'b0, "next_qp_available_valid must be low when no QP is free");
    // a further open must be refused (all in use)
    cm_open(24'd256);
    // freeing a QP must re-publish it
    cm_close(24'd256 + (N-1));
    get_offer(q);
    chk(q == 24'd256 + (N-1), $sformatf("after close offered QPN %0d exp %0d", q, 24'd256 + (N-1)));
    cm_open(q);
    // free two, they should come back one by one
    cm_close(24'd256);
    get_offer(q);
    chk(q == 24'd256, "re-offer after close (256)");
    cm_open(q);
    check_all("T11 end");
    // free everything for next test
    for (int i = 0; i < N; i++) if (mdl[i].state != S_RESET) cm_close(24'd256 + i);
    check_all("T11 all closed");

    // ------------------------------------------------------------------ T12
    cur_tag = "T12 reset with active qps";
    get_offer(q);
    cm_open(q);
    aeth(q, 24'h000042, 8'h00);
    do_reset();
    check_all("T12 after reset");
    begin
      int t = 0;
      while (!m_cm_next_qp_available_valid && t < 100) begin step(); t++; end
      chk(m_cm_next_qp_available_valid === 1'b1 && m_cm_next_qp_available_qpn === 24'd256, "after reset offered QPN must be 256");
    end
    get_offer(q);
    cm_open(q);
    check_all("T12 reopen after reset");

    // ------------------------------------------------------------------ T13
    // Refused requests: table untouched, exactly one (error) status, acked psn
    // preserved and NO spurious extra QPN offered.
    cur_tag = "T13 refused requests";
    for (int i = 0; i < N; i++) if (mdl[i].state != S_RESET) cm_close(24'd256 + i);
    do_reset();
    get_offer(q0);
    cm_open(q0);
    aeth(q0, 24'h000055, 8'h00);
    if (N > 1) begin get_offer(q1); chk(q1 == 24'd257, "T13: second offer must be 257"); end
    oc = offers_cnt;
    cur_tag = "T13a re-open busy qp";
    cm_open(q0);
    check_all("T13a table unchanged");
    m_cm_next_qp_available_ready = 1; step(100); m_cm_next_qp_available_ready = 0;
    chk(offers_cnt == oc, "T13a: spurious QPN offered after refused open");
    aeth(q0, 24'h000056, 8'h00);     // resync acked psn so a refused-open clobber does not cascade
    oc = offers_cnt;
    cur_tag = "T13b stand-alone RTS on RTS qp";
    cm_rts(q0);
    check_all("T13b table unchanged");
    m_cm_next_qp_available_ready = 1; step(100); m_cm_next_qp_available_ready = 0;
    chk(offers_cnt == oc, "T13b: spurious QPN offered after refused RTS");
    if (N > 1) begin
      oc = offers_cnt;
      cur_tag = "T13c stand-alone RTS on RESET qp";
      cm_rts(q1);
      check_all("T13c table unchanged");
      m_cm_next_qp_available_ready = 1; step(100); m_cm_next_qp_available_ready = 0;
      chk(offers_cnt == oc, "T13c: spurious QPN offered after refused RTS");
    end
    if (NP > N) begin
      oc = offers_cnt;
      cur_tag = "T13d invalid padding qp";
      cm_rts(24'd256 + N);
      cm_open(24'd256 + N);
      cm_close(24'd256 + N);
      check_all("T13d table unchanged");
      m_cm_next_qp_available_ready = 1; step(100); m_cm_next_qp_available_ready = 0;
      chk(offers_cnt == oc, "T13d: spurious QPN offered after refused request");
    end

    step(10);
    $display("N=%0d done: %0d checks, %0d errors", N, n_checks, n_errors);
    done = 1;
  end

endmodule


module tb_RoCE_qp_state_module;

  localparam int NCFG = 5;
  logic [NCFG-1:0] done;
  int errs [NCFG];
  int chks [NCFG];

  qp_state_env #(.N(1))  env_n1  (.done(done[0]), .n_errors(errs[0]), .n_checks(chks[0]));
  qp_state_env #(.N(2))  env_n2  (.done(done[1]), .n_errors(errs[1]), .n_checks(chks[1]));
  qp_state_env #(.N(4))  env_n4  (.done(done[2]), .n_errors(errs[2]), .n_checks(chks[2]));
  qp_state_env #(.N(6))  env_n6  (.done(done[3]), .n_errors(errs[3]), .n_checks(chks[3]));
  qp_state_env #(.N(32)) env_n32 (.done(done[4]), .n_errors(errs[4]), .n_checks(chks[4]));

  initial begin
    int tot_e = 0, tot_c = 0;
    #20ms;
    $display("TB TIMEOUT: done=%b", done);
    $finish;
  end

  initial begin
    int tot_e, tot_c;
    wait (&done);
    #100;
    tot_e = 0; tot_c = 0;
    for (int i = 0; i < NCFG; i++) begin tot_e += errs[i]; tot_c += chks[i]; end
    $display("==================================================");
    $display(" qp_state TB: %0d checks, %0d errors", tot_c, tot_e);
    if (tot_e == 0) $display(" TEST PASSED");
    else            $display(" TEST FAILED");
    $display("==================================================");
    $finish;
  end

endmodule
