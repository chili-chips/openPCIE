// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// openPCIE * NLnet-sponsored open-source implementation
//--------------------------------------------------------------------------
//                   Copyright (C) 2026 Chili.CHIPS
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions
// are met:
//
// 1. Redistributions of source code must retain the above copyright
// notice, this list of conditions and the following disclaimer.
//
// 2. Redistributions in binary form must reproduce the above copyright
// notice, this list of conditions and the following disclaimer in the
// documentation and/or other materials provided with the distribution.
//
// 3. Neither the name of the copyright holder nor the names of its
// contributors may be used to endorse or promote products derived
// from this software without specific prior written permission.
//
// THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS
// IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED
// TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A
// PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
// HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
// SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
// LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
// DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
// THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
// (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
// OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
//              https://opensource.org/license/bsd-3-clause
//--------------------------------------------------------------------------
// Description:
//   host_mem alone (2.rtl/0.common.opensource/src/host_mem.sv): the
//   endpoint's TLPs in, the SOC's TLPs and the CPU's bus beside them. A
//   byte model of the memory predicts every answer.
//     MWr:   full and partial BEs, zero length, poisoned, 4-DW, outside
//            the memory, past its top: written or dropped and counted
//     MRd:   CplDs cut at 128 and 256 bytes, Byte Count, Lower Address and
//            data by the BEs; zero length; unaligned starts; 1024 DWs;
//            UR for 4-DW, outside and past the top; 8 in the queue, more
//            held off, but not an MWr behind them
//     Other: every other TLP on to the SOC as it came; the SOC's TLPs and
//            the CplDs take turns, TLP by TLP, never mixed
//     CPU:   loads and stores beside the TLPs; the registers and counters;
//            the JTAG window
//   Streams stall at random on every side. run-host-mem.sh builds and runs it.
//==========================================================================

module tb_host_mem
  import pcie_pkg::*;
;
  localparam int          MEM_AW = 18;
  localparam int          MEM_BYTES = 1 << MEM_AW;
  localparam logic [31:0] BASE = 32'h4000_0000;
  localparam logic [31:0] REGS = BASE + 32'h0080_0000;

  logic clk = 1'b0;
  // the reset falls at 1 ns: with random start values (SEED) an asynchronous
  // reset needs an edge
  logic resetn = 1'b1;
  initial #1ns resetn = 1'b0;

  always #8ns clk = ~clk;  // 62.5 MHz, the x1 user clock

  initial begin
    repeat (10) @(posedge clk);
    resetn = 1'b1;
  end

  // the assertions go on once the reset has acted (vmain.cpp)
  initial begin
    @(posedge resetn);
    repeat (4) @(posedge clk);
    $asserton;
  end

  axis_if #(
      .DATA_W (TRN_DATA_W),
      .USER_W ($bits(pcie_rx_tuser_t))
  ) rx ();
  axis_if #(
      .DATA_W (TRN_DATA_W),
      .USER_W ($bits(pcie_rx_tuser_t))
  ) rx_soc ();
  axis_if #(
      .DATA_W (TRN_DATA_W),
      .USER_W ($bits(pcie_tx_tuser_t))
  ) tx_soc ();
  axis_if #(
      .DATA_W (TRN_DATA_W),
      .USER_W ($bits(pcie_tx_tuser_t))
  ) tx ();
  mem_if mem ();

  logic              sel;
  logic [      31:0] rdat;
  logic              rdy;
  logic [MEM_AW-1:0] dbg_addr = '0;
  logic [      31:0] dbg_arg = '0;
  logic [      31:0] dbg_data;

  assign sel = mem.addr[30];  // soc_top's decode

  host_mem #(
      .MEM_AW (MEM_AW),
      .BASE   (BASE)
  ) dut (
      .clk      (clk),
      .resetn   (resetn),
      .rx       (rx),
      .rx_soc   (rx_soc),
      .tx_soc   (tx_soc),
      .tx       (tx),
      .sel      (sel),
      .mem      (mem),
      .rdat     (rdat),
      .rdy      (rdy),
      .dbg_addr (dbg_addr),
      .dbg_arg  (dbg_arg),
      .dbg_data (dbg_data)
  );

  int errors = 0;

  task automatic fail(input string s);
    if (errors < 20) begin
      $display("tb_host_mem: ERROR %0t: %s", $time, s);
    end
    errors++;
  endtask

  // ---- The memory model: one byte an entry, little-endian as the CPU sees it
  logic [7:0] sh[MEM_BYTES];

  // a DW on the wire: payload byte 0 in [31:24]
  function automatic logic [31:0] wire_dw(input int a);
    return {sh[a], sh[a+1], sh[a+2], sh[a+3]};
  endfunction

  // ---- Streams: beats, and the stall settings of each side ------------------
  typedef struct packed {
    logic [63:0] data;
    logic [7:0]  keep;
    logic [9:0]  user;
    logic        last;
  } beat_t;

  beat_t rx_q[$];       // to the DUT's rx, in order
  int    rx_n = 0;
  int    rx_gap = 0;
  beat_t rxsoc_exp[$];  // the TLPs that must reach the SOC
  beat_t txs_q[$];      // the SOC's TLPs, into tx_soc
  int    txs_n = 0;
  int    txs_gap = 0;
  beat_t txs_exp[$];    // and as they must leave on tx

  int    rx_gaps = 0;   // the most idle clocks between rx beats
  int    txs_gaps = 0;
  int    tx_ready = 100;  // tready of tx, rx_soc: percent of the clocks
  int    rxsoc_ready = 100;
  bit    tx_hold = 1'b0;  // tx.tready low, to fill the request queue

  // one TLP, DW by DW, as beats
  function automatic void push_tlp(input logic [31:0] dw[$], input logic [9:0] user,
                                   input bit to_rx, input bit to_soc);
    for (int k = 0; k < dw.size(); k += 2) begin
      beat_t b;
      b.data = {(k + 1 < dw.size()) ? dw[k+1] : 32'h0, dw[k]};
      b.keep = (k + 1 < dw.size()) ? 8'hFF : 8'h0F;
      b.user = user;
      b.last = (k + 2 >= dw.size());
      if (to_rx) begin
        rx_q.push_back(b);
        if (to_soc) begin
          rxsoc_exp.push_back(b);
        end
      end
      else begin
        txs_q.push_back(b);
        txs_exp.push_back(b);
      end
    end
  endfunction

  assign rx.tvalid = resetn & (rx_n < rx_q.size()) & (rx_gap == 0);
  assign rx.tdata  = (rx_n < rx_q.size()) ? rx_q[rx_n].data : '0;
  assign rx.tkeep  = (rx_n < rx_q.size()) ? rx_q[rx_n].keep : '0;
  assign rx.tuser  = (rx_n < rx_q.size()) ? rx_q[rx_n].user : '0;
  assign rx.tlast  = (rx_n < rx_q.size()) ? rx_q[rx_n].last : 1'b0;

  assign tx_soc.tvalid = resetn & (txs_n < txs_q.size()) & (txs_gap == 0);
  assign tx_soc.tdata  = (txs_n < txs_q.size()) ? txs_q[txs_n].data : '0;
  assign tx_soc.tkeep  = (txs_n < txs_q.size()) ? txs_q[txs_n].keep : '0;
  assign tx_soc.tuser  = (txs_n < txs_q.size()) ? txs_q[txs_n].user[3:0] : '0;
  assign tx_soc.tlast  = (txs_n < txs_q.size()) ? txs_q[txs_n].last : 1'b0;

  logic tx_rdy_r = 1'b1;
  logic rxsoc_rdy_r = 1'b1;
  assign tx.tready     = tx_rdy_r & ~tx_hold;
  assign rx_soc.tready = rxsoc_rdy_r;

  always @(posedge clk) begin
    tx_rdy_r    <= ($urandom_range(99, 0) < tx_ready);
    rxsoc_rdy_r <= ($urandom_range(99, 0) < rxsoc_ready);
    if (rx_gap != 0) begin
      rx_gap <= rx_gap - 1;
    end
    else if (rx.tvalid && rx.tready) begin
      rx_n   <= rx_n + 1;
      rx_gap <= $urandom_range(rx_gaps, 0);
    end
    if (txs_gap != 0) begin
      txs_gap <= txs_gap - 1;
    end
    else if (tx_soc.tvalid && tx_soc.tready) begin
      txs_n   <= txs_n + 1;
      txs_gap <= $urandom_range(txs_gaps, 0);
    end
  end

  // ---- The SOC side of rx: the TLPs that are not memory requests -------------
  always @(posedge clk) begin
    if (resetn && rx_soc.tvalid && rx_soc.tready) begin
      if (rxsoc_exp.size() == 0) begin
        fail($sformatf("rx_soc: beat %h, none expected", rx_soc.tdata));
      end
      else begin
        beat_t e;
        e = rxsoc_exp.pop_front();
        if (rx_soc.tdata != e.data || rx_soc.tkeep != e.keep || rx_soc.tlast != e.last ||
            rx_soc.tuser != e.user) begin
          fail($sformatf("rx_soc: got %h %h %b user %h, expected %h %h %b user %h",
                         rx_soc.tdata, rx_soc.tkeep, rx_soc.tlast, rx_soc.tuser, e.data,
                         e.keep, e.last, e.user));
        end
      end
    end
  end

  // ---- Completions expected, in order: 3 header DWs, payload and BEs ---------
  logic [31:0] exp_hdr[$];
  int          exp_len[$];
  bit          exp_skip_la[$];  // 4-DW request: Lower Address not checked
  logic [31:0] exp_data[$];
  logic [ 3:0] exp_mask[$];  // the bytes to compare, bit b: byte address +b

  // counters: what the registers must show
  int exp_wr_dws = 0, exp_wr_tlps = 0, exp_bad_wr = 0, wr_first = -1;
  int exp_rd_dws = 0, exp_rd_reqs = 0, exp_bad_rd = 0, rd_first = -1;
  bit cpl256 = 1'b0;

  function automatic logic [1:0] be_lo(input logic [3:0] be);
    return be[0] ? 2'd0 : be[1] ? 2'd1 : be[2] ? 2'd2 : 2'd3;
  endfunction

  function automatic logic [1:0] be_hi(input logic [3:0] be);
    return be[3] ? 2'd0 : be[2] ? 2'd1 : be[1] ? 2'd2 : 2'd3;
  endfunction

  // a memory request; addr is the full 32-bit byte address (DW aligned)
  // or, with four_dw, the low DW of a 64-bit one
  function automatic void mem_req(input bit wr, input logic [31:0] addr, input int len,
                                  input logic [3:0] fbe, input logic [3:0] lbe,
                                  input bit four_dw, input bit poison);
    logic [31:0] dw[$];
    logic [ 2:0] tc = 3'($urandom);
    logic [ 1:0] attr = 2'($urandom);
    logic [15:0] rid = 16'($urandom);
    logic [ 7:0] tag = 8'($urandom);
    logic [ 7:0] pb[];
    int          off = int'(addr - BASE);
    bit          hit;

    hit = !four_dw && addr >= BASE && addr - BASE < MEM_BYTES &&
          int'(addr - BASE) + 4 * len <= MEM_BYTES;
    if (wr) begin
      hit = hit && !poison;
    end
    dw.push_back({1'b0, wr, four_dw, 5'b00000, 1'b0, tc, 4'b0, 1'b0, poison, attr, 2'b0,
                  10'(len)});
    dw.push_back({rid, tag, lbe, fbe});
    if (four_dw) begin
      dw.push_back(32'h0000_0001);  // 4 GB and up
    end
    dw.push_back(addr);
    if (wr) begin
      pb = new[4 * len];
      for (int i = 0; i < 4 * len; i++) begin
        pb[i] = 8'($urandom);
      end
      for (int i = 0; i < len; i++) begin
        dw.push_back({pb[4*i], pb[4*i+1], pb[4*i+2], pb[4*i+3]});
        if (hit) begin
          logic [3:0] be = (i == 0) ? fbe : (i == len - 1) ? lbe : 4'hF;
          for (int b = 0; b < 4; b++) begin
            if (be[b]) begin
              sh[off+4*i+b] = pb[4*i+b];
            end
          end
        end
      end
      if (hit) begin
        exp_wr_dws += len;
        exp_wr_tlps++;
        if (wr_first < 0) begin
          wr_first = len;
        end
      end
      else begin
        exp_bad_wr++;
      end
    end
    push_tlp(dw, 10'($urandom), 1'b1, 1'b0);
    if (wr) begin
      return;
    end

    // the answer, from the model as it is now: later writes go elsewhere
    begin
      int         left = len;
      int         a = off >>> 2;
      bit         first = 1'b1;
      logic [1:0] lo = (fbe == 4'b0000) ? 2'd0 : be_lo(fbe);
      logic [1:0] hi = (len != 1) ? be_hi(lbe) : (fbe == 4'b0000) ? 2'd3 : be_hi(fbe);
      int         k = 0;

      exp_rd_reqs++;
      if (!hit) begin
        exp_bad_rd++;
        exp_hdr.push_back({1'b0, 2'b00, 5'b01010, 1'b0, tc, 4'b0, 1'b0, 1'b0, attr, 12'd0});
        exp_hdr.push_back({16'h0000, 3'b001, 1'b0, 12'(4 * len - lo - hi)});
        exp_hdr.push_back({rid, tag, 1'b0, a[4:0], lo});
        exp_len.push_back(0);
        exp_skip_la.push_back(four_dw);
        return;
      end
      exp_rd_dws += len;
      while (left > 0) begin
        int room = (cpl256 ? 64 : 32) - (a % (cpl256 ? 64 : 32));
        int n = (left < room) ? left : room;
        exp_hdr.push_back({1'b0, 2'b10, 5'b01010, 1'b0, tc, 4'b0, 1'b0, 1'b0, attr, 2'b0,
                           10'(n)});
        exp_hdr.push_back({16'h0000, 3'b000, 1'b0, 12'(4 * left - (first ? lo : 0) - hi)});
        exp_hdr.push_back({rid, tag, 1'b0, a[4:0], first ? lo : 2'd0});
        exp_len.push_back(n);
        exp_skip_la.push_back(1'b0);
        for (int i = 0; i < n; i++) begin
          exp_data.push_back(wire_dw(4 * (a + i)));
          exp_mask.push_back((k == 0) ? fbe : (k == len - 1) ? lbe : 4'hF);
          k++;
        end
        a += n;
        left -= n;
        first = 1'b0;
      end
    end
  endfunction

  // a TLP for the SOC: a Completion, a Message or a locked read
  function automatic void soc_rx_tlp();
    logic [31:0] dw[$];
    int          kind = $urandom_range(2, 0);
    int          len = $urandom_range(8, 1);
    case (kind)
      0: dw.push_back({1'b0, 2'b10, 5'b01010, 14'd0, 10'(len)});  // CplD
      1: dw.push_back({1'b0, 2'b01, 5'b10100, 14'd0, 10'd0});  // Msg, 4-DW header
      default: dw.push_back({1'b0, 2'b00, 5'b00001, 14'd0, 10'd1});  // MRdLk
    endcase
    for (int i = 1; i < ((kind == 0) ? 3 + len : (kind == 1) ? 4 : 3); i++) begin
      dw.push_back($urandom);
    end
    push_tlp(dw, 10'($urandom), 1'b1, 1'b1);
  endfunction

  // a TLP from the SOC: a request with up to 32 DWs, never a Completion
  function automatic void soc_tx_tlp();
    logic [31:0] dw[$];
    int          len = $urandom_range(32, 1);
    bit          wr = 1'($urandom);
    dw.push_back({1'b0, wr, 1'b0, 5'b00000, 14'd0, 10'(len)});
    for (int i = 1; i < 3 + (wr ? len : 0); i++) begin
      dw.push_back($urandom);
    end
    push_tlp(dw, 10'($urandom), 1'b0, 1'b0);
  endfunction

  // ---- tx: every beat checked; CplDs against the model, the SOC's as sent ----
  logic [31:0] t_dw[$];
  bit          t_sop = 1'b1;
  bit          t_cpl = 1'b0;
  bit          t_shown = 1'b0;  // the TLP's first beat is out, not yet taken
  bit          last_cpl = 1'b0;  // the source of the TLP before
  int          n_cpl = 0, n_soc = 0, n_both = 0;
  logic [72:0] tx_prev = '0;
  bit          tx_wait = 1'b0;

  task automatic check_cpl();
    int len;
    if (exp_len.size() == 0) begin
      fail($sformatf("tx: Completion %h %h %h, none expected", t_dw[0], t_dw[1], t_dw[2]));
      return;
    end
    len = exp_len.pop_front();
    for (int i = 0; i < 3; i++) begin
      logic [31:0] e = exp_hdr.pop_front();
      logic [31:0] m = (i == 2 && exp_skip_la[0]) ? 32'hFFFF_FF80 : 32'hFFFF_FFFF;
      if (t_dw.size() > i && (t_dw[i] & m) != (e & m)) begin
        fail($sformatf("tx: Completion DW%0d %h, expected %h", i, t_dw[i], e));
      end
    end
    void'(exp_skip_la.pop_front());
    if (t_dw.size() != 3 + len) begin
      fail($sformatf("tx: Completion of %0d DWs, expected 3 + %0d", t_dw.size(), len));
    end
    if (len == 0 && rd_first < 0) begin
      rd_first = 0;
    end
    if (len != 0 && rd_first < 0) begin
      rd_first = len;
    end
    for (int i = 0; i < len; i++) begin
      logic [31:0] e = exp_data.pop_front();
      logic [ 3:0] m = exp_mask.pop_front();
      for (int b = 0; b < 4; b++) begin
        if (m[b] && 3 + i < t_dw.size() && t_dw[3+i][31-8*b-:8] !== e[31-8*b-:8]) begin
          fail($sformatf("tx: CplD %h data DW%0d byte %0d: %h, expected %h", t_dw[0], i, b,
                         t_dw[3+i][31-8*b-:8], e[31-8*b-:8]));
        end
      end
    end
  endtask

  always @(posedge clk) begin
    if (resetn) begin
      // AXI-Stream: a beat shown stays, unchanged, until it is taken
      if (tx_wait && (!tx.tvalid || {tx.tdata, tx.tkeep, tx.tlast} != tx_prev)) begin
        fail("tx: a beat changed or went before it was taken");
      end
      tx_wait <= tx.tvalid & ~tx.tready;
      tx_prev <= {tx.tdata, tx.tkeep, tx.tlast};

      // turns: with both sides waiting, a new TLP is from the other one
      if (tx.tvalid && t_sop && !t_shown) begin
        bit is_cpl;
        is_cpl = (tx.tdata[28:24] == 5'b01010);
        t_shown <= 1'b1;
        if (tx_soc.tvalid && dut.cq_vld) begin
          n_both++;
          if (is_cpl == last_cpl) begin
            fail("tx: both sides waited, and the same one went twice");
          end
        end
      end

      if (tx.tvalid && tx.tready) begin
        if (t_sop) begin
          t_cpl = (tx.tdata[28:24] == 5'b01010);
        end
        if (t_cpl) begin
          if (tx.tuser != '0 || !(tx.tkeep == 8'hFF || (tx.tkeep == 8'h0F && tx.tlast))) begin
            fail($sformatf("tx: Completion beat keep %h user %h", tx.tkeep, tx.tuser));
          end
          t_dw.push_back(tx.tdata[31:0]);
          if (tx.tkeep == 8'hFF) begin
            t_dw.push_back(tx.tdata[63:32]);
          end
          if (tx.tlast) begin
            check_cpl();
            t_dw.delete();
            n_cpl++;
          end
        end
        else if (txs_exp.size() == 0) begin
          fail($sformatf("tx: beat %h from the SOC side, none expected", tx.tdata));
        end
        else begin
          beat_t e;
          e = txs_exp.pop_front();
          if (tx.tdata != e.data || tx.tkeep != e.keep || tx.tlast != e.last ||
              tx.tuser != e.user[3:0]) begin
            fail($sformatf("tx: got %h %h %b user %h, expected the SOC's %h %h %b user %h",
                           tx.tdata, tx.tkeep, tx.tlast, tx.tuser, e.data, e.keep, e.last,
                           e.user[3:0]));
          end
          if (tx.tlast) begin
            n_soc++;
          end
        end
        if (tx.tlast) begin
          last_cpl = t_cpl;
          t_shown <= 1'b0;
        end
        t_sop = tx.tlast;
      end
    end
  end

  // coverage: what the run must have gone through
  int full_clks = 0, cpu_hold_clks = 0, cpu_wait_clks = 0;
  always @(posedge clk) begin
    if (resetn) begin
      if (dut.rq_full && rx.tvalid && !rx.tready) full_clks++;
      if (dut.cpu_st && rx.tvalid && !rx.tready && dut.rx_ours) cpu_hold_clks++;
      if (dut.cpu_ld && dut.cpu_mem && dut.c_rd) cpu_wait_clks++;
    end
  end

  // ---- The CPU's bus: driven and sampled on the falling edge -------------------
  initial begin
    mem.valid = 1'b0;
    mem.addr  = '0;
    mem.wdata = '0;
    mem.wstrb = '0;
  end

  task automatic cpu_wr(input logic [31:0] a, input logic [31:0] d, input logic [3:0] s);
    @(negedge clk);
    mem.valid = 1'b1;
    mem.addr  = a;
    mem.wdata = d;
    mem.wstrb = s;
    do @(negedge clk); while (!rdy);
    mem.valid = 1'b0;
    mem.wstrb = '0;
    if (a < REGS) begin
      for (int b = 0; b < 4; b++) begin
        if (s[b]) begin
          sh[int'(a-BASE)+b] = d[8*b+:8];
        end
      end
    end
  endtask

  task automatic cpu_rd(input logic [31:0] a, output logic [31:0] d);
    int t = 0;
    @(negedge clk);
    mem.valid = 1'b1;
    mem.addr  = a;
    mem.wstrb = '0;
    do begin
      @(negedge clk);
      t++;
    end while (!rdy && t < 10000);
    d         = rdat;
    mem.valid = 1'b0;
    if (t >= 10000) begin
      fail($sformatf("CPU load at %h: no rdy", a));
    end
  endtask

  task automatic reg_is(input int r, input logic [31:0] e, input string what);
    logic [31:0] v;
    cpu_rd(REGS + r, v);
    if (v !== e) begin
      fail($sformatf("register %02h (%s): %h, expected %h", r, what, v, e));
    end
  endtask

  // counters after a part: then cleared, with the model's
  task automatic check_counters(input string part);
    logic [31:0] v;
    reg_is('h0C, {16'(exp_bad_wr), 16'(exp_bad_rd)}, {part, ", errs"});
    reg_is('h10, exp_wr_dws, {part, ", write DWs"});
    reg_is('h14, (wr_first < 0) ? 0 : exp_wr_dws - wr_first, {part, ", write dws1"});
    reg_is('h1C, exp_wr_tlps, {part, ", write TLPs"});
    reg_is('h20, exp_rd_dws, {part, ", read DWs"});
    reg_is('h24, (rd_first < 0) ? 0 : exp_rd_dws - rd_first, {part, ", read dws1"});
    reg_is('h2C, exp_rd_reqs, {part, ", MRds"});
    if (exp_wr_tlps > 1) begin
      cpu_rd(REGS + 'h18, v);
      if (v == 0) fail({part, ": write clks 0"});
    end
    $display("tb_host_mem: %s: %0d MWr, %0d DWs; %0d MRd, %0d DWs; errs %0d/%0d", part,
             exp_wr_tlps, exp_wr_dws, exp_rd_reqs, exp_rd_dws, exp_bad_wr, exp_bad_rd);
    cpu_wr(REGS + 'h04, {30'd0, 1'b1, cpl256}, 4'b0001);
    exp_wr_dws  = 0;
    exp_wr_tlps = 0;
    exp_bad_wr  = 0;
    wr_first    = -1;
    exp_rd_dws  = 0;
    exp_rd_reqs = 0;
    exp_bad_rd  = 0;
    rd_first    = -1;
    for (int r = 'h0C; r <= 'h2C; r += 4) begin
      reg_is(r, 0, {part, ", cleared"});
    end
  endtask

  // until every stream is done; a hang is an error
  task automatic idle(input string part);
    int t = 0;
    while ((rx_n < rx_q.size() || txs_n < txs_q.size() || exp_len.size() != 0 ||
            rxsoc_exp.size() != 0 || txs_exp.size() != 0) && t < 400000) begin
      @(negedge clk);
      t++;
    end
    if (t >= 400000) begin
      fail($sformatf("%s: hangs; rx %0d of %0d beats, %0d Completions to come", part, rx_n,
                     rx_q.size(), exp_len.size()));
    end
    repeat (8) @(negedge clk);
  endtask

  // ---- Random requests in a region [lo, hi) of byte offsets ------------------
  function automatic void rand_be(input int len, output logic [3:0] fbe, output logic [3:0] lbe);
    logic [3:0] f4[4] = '{4'hF, 4'hE, 4'hC, 4'h8};
    logic [3:0] l4[4] = '{4'hF, 4'h7, 4'h3, 4'h1};
    if (len == 1) begin
      fbe = 4'($urandom);  // any, 0000 and gaps too
      lbe = 4'h0;
    end
    else begin
      fbe = ($urandom_range(1, 0) == 0) ? 4'hF : f4[$urandom_range(3, 0)];
      lbe = ($urandom_range(1, 0) == 0) ? 4'hF : l4[$urandom_range(3, 0)];
    end
  endfunction

  function automatic int rand_len(input int room);
    int p = $urandom_range(99, 0);
    int len = (p < 30) ? 1 : (p < 75) ? $urandom_range(64, 2) : (p < 95) ?
        $urandom_range(300, 65) : 1024;
    return (len > room) ? room : len;
  endfunction

  function automatic void rand_req(input bit wr, input int lo, input int hi);
    int         len = rand_len((hi - lo) / 4);
    int         a = 4 * $urandom_range((hi - 4 * len) / 4, lo / 4);
    logic [3:0] fbe, lbe;
    rand_be(len, fbe, lbe);
    mem_req(wr, BASE + a, len, fbe, lbe, 1'b0, 1'b0);
  endfunction

  // the ones that miss: 4-DW, outside, past the top; a poisoned MWr (a
  // plain MRd at lo, its region, when it reads)
  function automatic void bad_req(input bit wr, input int lo);
    logic [31:0] a = BASE + lo + 4 * $urandom_range(1000, 0);
    case ($urandom_range(4, 0))
      0: mem_req(wr, a, $urandom_range(8, 1), 4'hF, 4'hF, 1'b1, 1'b0);
      1: mem_req(wr, 32'h0000_1000, 1, 4'hF, 4'h0, 1'b0, 1'b0);
      2: mem_req(wr, BASE + MEM_BYTES, 4, 4'hF, 4'hF, 1'b0, 1'b0);
      3: mem_req(wr, BASE + MEM_BYTES - 16, 8, 4'hF, 4'hF, 1'b0, 1'b0);  // wraps
      default: mem_req(wr, a, 2, 4'hF, 4'hF, 1'b0, wr);
    endcase
  endfunction

  // one mixed batch: reads in one half of [0, top), writes in the other
  task automatic batch(input int top, input int n, input string part);
    bit up = 1'($urandom);
    int rlo = up ? top / 2 : 0;
    int wlo = up ? 0 : top / 2;
    for (int i = 0; i < n; i++) begin
      int p = $urandom_range(99, 0);
      if (p < 45) rand_req(1'b0, rlo, rlo + top / 2);
      else if (p < 75) rand_req(1'b1, wlo, wlo + top / 2);
      else if (p < 85) soc_rx_tlp();
      else if (p < 90) bad_req(p[0], p[0] ? wlo : rlo);
      else soc_tx_tlp();
    end
    idle(part);
  endtask

  task automatic stalls(input int g, input int r);
    rx_gaps     = g;
    txs_gaps    = g;
    tx_ready    = r;
    rxsoc_ready = r;
  endtask

  // ---- The test ---------------------------------------------------------------
  initial begin
    logic [31:0] v;
    int          a;

    $dumpfile("tb_host_mem.fst");
    $dumpvars(1, tb_host_mem);
    @(posedge resetn);
    repeat (8) @(negedge clk);
    reg_is('h00, {16'h484D, 8'h00, 8'(MEM_AW)}, "id");
    reg_is('h04, 0, "ctrl");

    // 1. Fill: MWrs of up to 128 DWs over the whole memory, every byte
    stalls(2, 70);
    a = 0;
    while (a < MEM_BYTES) begin
      int len;
      len = $urandom_range(128, 1);
      if (a + 4 * len > MEM_BYTES) len = (MEM_BYTES - a) / 4;
      mem_req(1'b1, BASE + a, len, 4'hF, (len == 1) ? 4'h0 : 4'hF, 1'b0, 1'b0);
      a += 4 * len;
      if ($urandom_range(15, 0) == 0) soc_rx_tlp();
    end
    idle("fill");
    check_counters("fill");

    // 2. Mixed traffic, CplDs of 128 bytes, then 256, with stalls of every kind
    for (int m = 0; m < 2; m++) begin
      cpl256 = m[0];
      cpu_wr(REGS + 'h04, {31'd0, cpl256}, 4'b0001);
      reg_is('h04, {31'd0, cpl256}, "ctrl");
      for (int b = 0; b < 12; b++) begin
        stalls((b % 3 == 0) ? 0 : 3, (b % 4 == 0) ? 100 : (b % 4 == 1) ? 60 : 25);
        batch(MEM_BYTES, 40, m ? "mixed, 256 B" : "mixed, 128 B");
      end
      check_counters(m ? "mixed, 256 B" : "mixed, 128 B");
    end

    // 3. Directed: the BE corners at a 256-byte boundary, zero length, 1024
    //    DWs, the last DWs of the memory, and what lies just past them
    stalls(0, 100);
    for (int f = 0; f < 16; f++) begin
      mem_req(1'b0, BASE + 32'h100, 1, 4'(f), 4'h0, 1'b0, 1'b0);
      mem_req(1'b1, BASE + 32'h200 + 4 * f, 1, 4'(f), 4'h0, 1'b0, 1'b0);
    end
    mem_req(1'b0, BASE + 32'h200, 16, 4'hF, 4'hF, 1'b0, 1'b0);
    mem_req(1'b0, BASE + 32'h0FC, 2, 4'h8, 4'h1, 1'b0, 1'b0);
    mem_req(1'b0, BASE + 32'h0F4, 70, 4'hC, 4'h3, 1'b0, 1'b0);
    mem_req(1'b0, BASE + 32'h4, 1024, 4'hE, 4'h7, 1'b0, 1'b0);  // Length 0
    mem_req(1'b1, BASE + MEM_BYTES - 16, 4, 4'hF, 4'hF, 1'b0, 1'b0);
    mem_req(1'b0, BASE + MEM_BYTES - 16, 4, 4'hF, 4'hF, 1'b0, 1'b0);
    mem_req(1'b0, BASE + MEM_BYTES - 16, 5, 4'hF, 4'hF, 1'b0, 1'b0);  // UR
    mem_req(1'b1, BASE + MEM_BYTES - 4, 2, 4'hF, 4'hF, 1'b0, 1'b0);  // dropped
    mem_req(1'b0, BASE, 4, 4'hF, 4'hF, 1'b0, 1'b0);  // not written by it
    idle("directed");
    check_counters("directed");

    // 4. The request queue: tx held, 12 MRds; the Rx path waits at the tenth
    //    (one in the CplD builder, 8 queued)
    tx_hold = 1'b1;
    for (int i = 0; i < 12; i++) begin
      mem_req(1'b0, BASE + 32'h1000 * i, 48, 4'hF, 4'hF, 1'b0, 1'b0);
    end
    soc_rx_tlp();
    repeat (400) @(negedge clk);
    if (rx_n == rx_q.size()) fail("queue: the Rx path took every request with tx held");
    tx_hold = 1'b0;
    idle("queue");
    check_counters("queue");

    //    An MWr passes a full queue: posted before non-posted (PCIe ordering)
    tx_hold = 1'b1;
    for (int i = 0; i < 12 && !dut.rq_full; i++) begin
      mem_req(1'b0, BASE + 32'h1000 * i, 48, 4'hF, 4'hF, 1'b0, 1'b0);
      repeat (100) @(negedge clk);
    end
    if (!dut.rq_full) fail("queue: not full after 12 MRds with tx held");
    mem_req(1'b1, BASE + 32'h10000, 4, 4'hF, 4'hF, 1'b0, 1'b0);
    repeat (100) @(negedge clk);
    if (rx_n != rx_q.size()) fail("queue: an MWr held off by a full queue of MRds");
    tx_hold = 1'b0;
    idle("queue, MWr");
    check_counters("queue, MWr");

    // 5. The CPU beside the TLPs: its loads and stores in the top 4 KB, MRds
    //    in the low half, MWrs above; then MRds read the upper half back
    stalls(1, 70);
    for (int b = 0; b < 4; b++) begin
      for (int i = 0; i < 60; i++) begin
        if (i % 3 == 0) rand_req(1'b0, 0, MEM_BYTES / 2);
        else if (i % 3 == 1) rand_req(1'b1, MEM_BYTES / 2, MEM_BYTES - 4096);
        else soc_tx_tlp();
      end
      for (int i = 0; i < 150; i++) begin
        int off;
        logic [31:0] d;
        logic [ 3:0] s;
        off = MEM_BYTES - 4096 + 4 * $urandom_range(1023, 0);
        d = $urandom;
        s = 4'($urandom);
        if (s != 0 && $urandom_range(1, 0) == 0) begin
          cpu_wr(BASE + off, d, s);
        end
        else begin
          cpu_rd(BASE + off, v);
          if (v !== {sh[off+3], sh[off+2], sh[off+1], sh[off]}) begin
            fail($sformatf("CPU load at %h: %h, expected %h", off, v,
                           {sh[off+3], sh[off+2], sh[off+1], sh[off]}));
          end
        end
      end
      idle("CPU");
    end
    for (int off = MEM_BYTES / 2; off < MEM_BYTES; off += 1024) begin
      mem_req(1'b0, BASE + off, 256, 4'hF, 4'hF, 1'b0, 1'b0);
    end
    idle("CPU read back");
    check_counters("CPU");

    // 6. The JTAG window: a DW at dbg_addr, and the word in arg
    for (int i = 0; i < 16; i++) begin
      int off;
      off = 4 * $urandom_range(MEM_BYTES / 4 - 1, 0);
      @(negedge clk);
      dbg_addr = MEM_AW'(off);
      dbg_arg  = $urandom;
      repeat (6) @(negedge clk);
      if (dbg_data !== {sh[off+3], sh[off+2], sh[off+1], sh[off]}) begin
        fail($sformatf("JTAG window at %h: %h, expected %h", off, dbg_data,
                       {sh[off+3], sh[off+2], sh[off+1], sh[off]}));
      end
      reg_is('h08, dbg_arg, "arg");
    end

    // what the run went through
    $display("tb_host_mem: %0d CplD/Cpl, %0d SOC TLPs on tx, %0d turns with both waiting",
             n_cpl, n_soc, n_both);
    $display("tb_host_mem: Rx held %0d clocks by a full queue, %0d by CPU stores; loads waited %0d",
             full_clks, cpu_hold_clks, cpu_wait_clks);
    if (n_both == 0) fail("no turn with both sides waiting");
    if (full_clks == 0) fail("the request queue was never full");
    if (cpu_hold_clks == 0) fail("no CPU store held the Rx path");
    if (exp_len.size() != 0 || rxsoc_exp.size() != 0 || txs_exp.size() != 0) begin
      fail("TLPs expected and not seen");
    end
    $display("tb_host_mem: %0d error(s): TEST %s", errors, errors == 0 ? "PASSED" : "FAILED");
    $finish;
  end

  initial begin
    #100ms;
    $display("tb_host_mem: ERROR time out: TEST FAILED");
    $finish;
  end

endmodule

// -----------------------------------------------------------------------------
// Project:     openPCIE
// Description: NLnet-sponsored open-source implementation
// Version:     1.0
// Date:        Dec 31, 2026
// -----------------------------------------------------------------------------
