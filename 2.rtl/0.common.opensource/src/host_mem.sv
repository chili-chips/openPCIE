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
//   host_mem: 256 KB of memory on the CPU's bus and on PCIe, for an
//   endpoint's DMA (2.rtl/README.md)
//==========================================================================

module host_mem
  import pcie_pkg::*;
#(
    parameter int          MEM_AW = 18,
    parameter logic [31:0] BASE   = 32'h4000_0000
) (
    input  logic              clk,
    input  logic              resetn,

    axis_if.slave             rx,
    axis_if.master            rx_soc,
    axis_if.slave             tx_soc,
    axis_if.master            tx,

    input  logic              sel,
    mem_if.target             mem,
    output logic [31:0]       rdat,
    output logic              rdy,

    input  logic [MEM_AW-1:0] dbg_addr,
    input  logic [      31:0] dbg_arg,
    output logic [      31:0] dbg_data
);

  // DW address of the memory, and of each bank: even DWs in one, odd in the other
  localparam int DW_AW = MEM_AW - 2;
  localparam int BK_AW = DW_AW - 1;

  typedef logic [DW_AW-1:0] dw_addr_t;

  typedef logic [BK_AW-1:0] bk_addr_t;

  // TLP payload byte 0 is in [31:24]; memory byte 0 in [7:0]
  function automatic logic [31:0] bswap(input logic [31:0] v);
    return {v[7:0], v[15:8], v[23:16], v[31:24]};
  endfunction

  // Memory request DW1
  typedef struct packed {
    logic [15:0] requester_id;  // [31:16]
    logic [7:0]  tag;           // [15:8]
    logic [3:0]  last_be;       // [7:4]
    logic [3:0]  first_be;      // [3:0]
  } req_dw1_t;

  localparam logic [4:0] TLP_TYPE_MEM = 5'b00000;
  localparam logic [2:0] CPL_SC       = 3'b000;
  localparam logic [2:0] CPL_UR       = 3'b001;

  // ---- Memory: two 32-bit banks ---------------------------------------------
  // One 64-bit beat a clock, at any DW address. Write port: the low and high
  // DW of a beat (w_lo, w_hi) at w_p and w_p + 1. Read port: r_lo, r_hi at r_p
  logic            w_lo;
  logic            w_hi;
  dw_addr_t        w_p;
  logic     [31:0] w_dlo;
  logic     [31:0] w_dhi;
  logic     [ 3:0] w_blo;
  logic     [ 3:0] w_bhi;

  logic            r_en;
  dw_addr_t        r_p;
  logic            r_odd;
  logic     [31:0] r_lo;
  logic     [31:0] r_hi;

  logic     [31:0] q_e;
  logic     [31:0] q_o;

  bk_addr_t        wa_e;
  bk_addr_t        wa_o;
  logic     [ 3:0] we_e;
  logic     [ 3:0] we_o;
  logic     [31:0] wd_e;
  logic     [31:0] wd_o;
  bk_addr_t        ra_e;
  bk_addr_t        ra_o;

  // An odd start puts the low DW in the odd bank, the high DW in the next even row
  always_comb begin
    wa_o = w_p[DW_AW-1:1];
    wa_e = w_p[DW_AW-1:1] + bk_addr_t'(w_p[0]);
    if (w_p[0]) begin
      we_o = w_lo ? w_blo : 4'b0000;
      wd_o = w_dlo;
      we_e = w_hi ? w_bhi : 4'b0000;
      wd_e = w_dhi;
    end
    else begin
      we_e = w_lo ? w_blo : 4'b0000;
      wd_e = w_dlo;
      we_o = w_hi ? w_bhi : 4'b0000;
      wd_o = w_dhi;
    end
    ra_o = r_p[DW_AW-1:1];
    ra_e = r_p[DW_AW-1:1] + bk_addr_t'(r_p[0]);
  end

  (* ram_style = "block" *) logic [31:0] ram_e[2**BK_AW];

  always_ff @(posedge clk) begin
    for (int b = 0; b < 4; b++) begin
      if (we_e[b]) begin
        ram_e[wa_e][8*b+:8] <= wd_e[8*b+:8];
      end
    end
  end

  (* ram_style = "block" *) logic [31:0] ram_o[2**BK_AW];

  always_ff @(posedge clk) begin
    for (int b = 0; b < 4; b++) begin
      if (we_o[b]) begin
        ram_o[wa_o][8*b+:8] <= wd_o[8*b+:8];
      end
    end
  end

  always_ff @(posedge clk) begin
    if (r_en) begin
      q_e <= ram_e[ra_e];
      q_o <= ram_o[ra_o];
    end
  end

  always_ff @(posedge clk or negedge resetn) begin
    if (!resetn) begin
      r_odd <= 1'b0;
    end
    else if (r_en) begin
      r_odd <= r_p[0];
    end
  end

  assign r_lo = r_odd ? q_o : q_e;
  assign r_hi = r_odd ? q_e : q_o;

  // ---- CPU port ------------------------------------------------------------
  // The memory below 0x80_0000 (cpu_mem), the registers above. A store takes
  // the write port; the Rx path waits. A load waits while the CplD builder reads
  logic        cpu_mem;
  logic        cpu_st;
  logic        cpu_ld;
  logic        cpu_ld_now;
  logic        cpu_ld_q;
  logic        st_rdy;
  logic        reg_rdy;
  logic [31:0] reg_q;
  logic [31:0] reg_mux;
  logic        clr;

  assign cpu_mem = ~mem.addr[23];
  assign cpu_st  = sel & mem.valid & (mem.wstrb != '0);
  assign cpu_ld  = sel & mem.valid & (mem.wstrb == '0) & ~rdy;

  assign rdy     = cpu_ld_q | reg_rdy | st_rdy;
  assign rdat    = cpu_ld_q ? r_lo : reg_q;

  // ---- Rx path --------------------------------------------------------------
  // Memory requests (rx_ours) stop here, all other TLPs go on to the SOC.
  // States: header DW0-1, then DW2 (the address, and a 3-DW MWr's first data
  // DW), then data. A request hits when it has a 3-DW header and lies wholly
  // in the memory (r_hit). MWr: written, unless it misses or is poisoned; then
  // dropped and counted. MRd: queued, a miss too, for a UR
  typedef enum logic [1:0] {
    R_H01  = 2'd0,
    R_H2   = 2'd1,
    R_DATA = 2'd2
  } r_state_e;

  // An MRd in the request queue; ok = 0: answered with UR
  typedef struct packed {
    logic       ok;
    dw_addr_t   addr;
    logic [9:0] length;
    logic [2:0] tc;
    logic [1:0] attr;
    req_dw1_t   dw1;
  } rq_t;

  localparam int RQ_AW = 3;  // up to 8 MRds; a full queue holds the Rx path off

  r_state_e                  r_st;
  logic                      rx_mid;
  logic                      rx_ours_q;
  logic                      rx_ours;
  logic                      rx_take;
  logic                      rx_hold;
  pcie_tlp_dw0_t             b_dw0;
  logic          [     31:0] b_lo;
  logic          [     31:0] b_hi;
  pcie_tlp_dw0_t             r_dw0;
  req_dw1_t                  r_dw1;
  logic                      r_hit;
  logic                      r_fit;
  logic                      r_wr;
  dw_addr_t                  r_a;
  tlp_dw_cnt_t               r_left;
  tlp_dw_cnt_t               r_len;
  logic                      wr_done;
  logic                      wr_bad;

  rq_t                       rq        [2**RQ_AW];
  logic          [RQ_AW-1:0] rq_wp;
  logic          [RQ_AW-1:0] rq_rp;
  logic          [  RQ_AW:0] rq_cnt;
  logic                      rq_full;
  logic                      rq_push;
  logic                      rq_pop;

  assign b_lo          = rx.tdata[31:0];
  assign b_hi          = rx.tdata[63:32];
  assign b_dw0         = pcie_tlp_dw0_t'(b_lo);

  assign rx_ours       = rx_mid ? rx_ours_q : (b_dw0.tlp_type == TLP_TYPE_MEM);

  assign rx_soc.tdata  = rx.tdata;
  assign rx_soc.tkeep  = rx.tkeep;
  assign rx_soc.tuser  = rx.tuser;
  assign rx_soc.tlast  = rx.tlast;
  assign rx_soc.tvalid = rx.tvalid & ~rx_ours;
  // A full MRd queue holds off only an MRd, at its second beat, where it would
  // be queued: an MWr at the head is not held off by the reads queued before it
  assign rx_hold       = cpu_st | ((r_st == R_H2) & ~tlp_has_data(r_dw0) & rq_full);
  assign rx.tready     = rx_ours ? ~rx_hold : rx_soc.tready;
  assign rx_take       = rx.tvalid & rx_ours & ~rx_hold;

  // r_fit: the last DW is inside too, so a request never wraps past the top
  assign r_len         = tlp_length_dw(r_dw0);
  assign r_fit         = (32'(b_lo[MEM_AW-1:2]) + 32'(r_len)) <= (32'd1 << DW_AW);
  assign r_hit         = ~tlp_4dw(r_dw0) & (b_lo[31:MEM_AW] == BASE[31:MEM_AW]) & r_fit;
  assign rq_push       = rx_take & (r_st == R_H2) & ~tlp_has_data(r_dw0);
  assign rq_full       = rq_cnt[RQ_AW];

  // Write port: a CPU store first. DW2's beat writes its high DW (data 0) at
  // the address, so w_p is one below it. Data beats: the last DW takes last_be
  always_comb begin
    if (cpu_st) begin
      w_p   = mem.addr[MEM_AW-1:2];
      w_lo  = cpu_mem;
      w_hi  = 1'b0;
      w_dlo = mem.wdata;
      w_dhi = '0;
      w_blo = mem.wstrb;
      w_bhi = '0;
    end
    else if (r_st == R_H2) begin
      w_p   = b_lo[MEM_AW-1:2] - dw_addr_t'(1);
      w_lo  = 1'b0;
      w_hi  = rx_take & tlp_has_data(r_dw0) & r_hit & ~r_dw0.ep;
      w_dlo = '0;
      w_dhi = bswap(b_hi);
      w_blo = '0;
      w_bhi = r_dw1.first_be;
    end
    else begin
      w_p   = r_a;
      w_lo  = rx_take & (r_st == R_DATA) & r_wr & (r_left != '0);
      w_hi  = rx_take & (r_st == R_DATA) & r_wr & (r_left > 11'd1);
      w_dlo = bswap(b_lo);
      w_dhi = bswap(b_hi);
      w_blo = (r_left == 11'd1) ? r_dw1.last_be : 4'b1111;
      w_bhi = (r_left == 11'd2) ? r_dw1.last_be : 4'b1111;
    end
  end

  always_ff @(posedge clk or negedge resetn) begin
    if (!resetn) begin
      r_st      <= R_H01;
      rx_mid    <= 1'b0;
      rx_ours_q <= 1'b0;
      r_dw0     <= '0;
      r_dw1     <= '0;
      r_wr      <= 1'b0;
      r_a       <= '0;
      r_left    <= '0;
      wr_done   <= 1'b0;
      wr_bad    <= 1'b0;
      rq_wp     <= '0;
      rq_rp     <= '0;
      rq_cnt    <= '0;
    end
    else begin
      if (rx.tvalid && rx.tready) begin
        rx_mid    <= ~rx.tlast;
        rx_ours_q <= rx_ours;
      end

      wr_done <= 1'b0;
      wr_bad  <= 1'b0;
      if (rx_take) begin
        unique case (r_st)
          R_H01: begin
            r_dw0 <= b_dw0;
            r_dw1 <= req_dw1_t'(b_hi);
            r_st  <= rx.tlast ? R_H01 : R_H2;
          end
          R_H2: begin
            r_wr    <= tlp_has_data(r_dw0) & r_hit & ~r_dw0.ep;
            r_a     <= b_lo[MEM_AW-1:2] + dw_addr_t'(1);
            r_left  <= r_len - 11'd1;
            wr_done <= tlp_has_data(r_dw0) & r_hit & ~r_dw0.ep & rx.tlast;
            wr_bad  <= tlp_has_data(r_dw0) & ~(r_hit & ~r_dw0.ep);
            r_st    <= rx.tlast ? R_H01 : R_DATA;
          end
          R_DATA: begin
            r_a    <= r_a + dw_addr_t'(2);
            r_left <= (r_left > 11'd2) ? r_left - 11'd2 : '0;
            if (rx.tlast) begin
              wr_done <= r_wr;
              r_st    <= R_H01;
            end
          end
          default: r_st <= R_H01;
        endcase
      end

      if (rq_push) begin
        rq_wp <= rq_wp + 1'b1;
      end
      if (rq_pop) begin
        rq_rp <= rq_rp + 1'b1;
      end
      rq_cnt <= rq_cnt + (RQ_AW + 1)'(rq_push) - (RQ_AW + 1)'(rq_pop);
    end
  end

  // ---- Request queue -----------------------------------------------------------
  // An MRd goes in at its DW2 beat, a hit or not; the CplD builder takes them in order
  always_ff @(posedge clk) begin
    if (rq_push) begin
      rq[rq_wp] <= '{
          ok: r_hit,
          addr: b_lo[MEM_AW-1:2],
          length: r_dw0.length,
          tc: r_dw0.tc,
          attr: r_dw0.attr,
          dw1: r_dw1
      };
    end
  end

  // ---- CplD builder ----------------------------------------------------------
  // One MRd at a time, cut into CplDs at each 128- or 256-byte boundary
  // (cpl256). Per CplD: the header (C_HDR), its first beat DW0-1 (C_B0), then
  // DW2 with data 0 and the data beats (C_BODY). Byte Count and Lower Address
  // follow the BEs (PCIe 2.3.1.1, 2.2.9). A miss gets one Cpl with UR, no data.
  // The memory read is one clock behind: the p_* flags travel with it to cq,
  // a 4-beat queue that always has room for what is in flight
  typedef enum logic [1:0] {
    C_IDLE = 2'd0,
    C_HDR  = 2'd1,
    C_B0   = 2'd2,
    C_BODY = 2'd3
  } c_state_e;

  typedef struct packed {
    logic [63:0] data;  // [67:4]
    logic        half;  // [3]
    logic        last;  // [2]
    logic [1:0]  dws;   // [1:0]
  } c_beat_t;

  c_state_e            c_st;
  rq_t                 c_hdr_q;
  dw_addr_t            c_a;
  tlp_dw_cnt_t         c_left;
  logic                c_first;
  logic          [6:0] c_room;
  logic          [6:0] c_n;
  logic          [6:0] c_todo;
  logic                c_b1;
  logic          [1:0] c_lo;
  logic          [1:0] c_hi;
  logic                cpl256;

  pcie_tlp_dw0_t       h_dw0;
  pcie_cpl_dw1_t       h_dw1;
  pcie_cpl_dw2_t       h_dw2;

  logic                c_issue;
  logic                c_rd;
  dw_addr_t            c_p;
  logic                p_vld;
  logic                p_b0;
  logic                p_b1;
  logic                p_half;
  logic                p_last;
  logic                p_nodata;

  c_beat_t             cq       [4];
  logic          [1:0] cq_wp;
  logic          [1:0] cq_rp;
  logic          [2:0] cq_cnt;
  logic                cq_room;
  logic                cq_pop;
  c_beat_t             cq_head;

  // Disabled bytes below the first enabled one, and above the last one
  function automatic logic [1:0] be_first(input logic [3:0] be);
    casez (be)
      4'b???1: return 2'd0;
      4'b??10: return 2'd1;
      4'b?100: return 2'd2;
      default: return 2'd3;
    endcase
  endfunction

  function automatic logic [1:0] be_last_off(input logic [3:0] be);
    casez (be)
      4'b1???: return 2'd0;
      4'b01??: return 2'd1;
      4'b001?: return 2'd2;
      default: return 2'd3;
    endcase
  endfunction

  assign cq_room = (cq_cnt + 3'(p_vld)) < 3'd3;
  assign c_issue = cq_room & ((c_st == C_B0) | (c_st == C_BODY));
  assign c_rd = cq_room & (c_st == C_BODY);
  assign rq_pop = (c_st == C_IDLE) & (rq_cnt != '0);

  // c_lo, c_hi: bytes left out at the start and at the end. A zero-length read
  // (1 DW, First BE 0000) counts 1 byte at offset 0
  assign c_lo = (c_hdr_q.dw1.first_be == 4'b0000) ? 2'd0 : be_first(c_hdr_q.dw1.first_be);
  assign c_hi = (c_hdr_q.length != 10'd1) ? be_last_off(
      c_hdr_q.dw1.last_be
  ) : (c_hdr_q.dw1.first_be == 4'b0000) ? 2'd3 : be_last_off(
      c_hdr_q.dw1.first_be
  );

  // DWs to the next boundary: 64 or 32 DWs a CplD at most
  assign c_room = cpl256 ? (7'd64 - {1'b0, c_a[5:0]}) : (7'd32 - {2'b00, c_a[4:0]});

  always_ff @(posedge clk or negedge resetn) begin
    if (!resetn) begin
      c_st     <= C_IDLE;
      c_hdr_q  <= '0;
      c_a      <= '0;
      c_left   <= '0;
      c_first  <= 1'b0;
      c_n      <= '0;
      c_todo   <= '0;
      c_b1     <= 1'b0;
      c_p      <= '0;
      h_dw0    <= '0;
      h_dw1    <= '0;
      h_dw2    <= '0;
      p_vld    <= 1'b0;
      p_b0     <= 1'b0;
      p_b1     <= 1'b0;
      p_half   <= 1'b0;
      p_last   <= 1'b0;
      p_nodata <= 1'b0;
    end
    else begin
      p_vld    <= c_issue;
      p_b0     <= (c_st == C_B0);
      p_b1     <= (c_st == C_BODY) & c_b1;
      p_last   <= (c_st == C_BODY) & (c_todo <= 7'd2);
      p_half   <= (c_st == C_BODY) & (c_todo == 7'd1);
      p_nodata <= ~c_hdr_q.ok;

      unique case (c_st)
        C_IDLE: begin
          if (rq_pop) begin
            c_hdr_q <= rq[rq_rp];
            c_a     <= rq[rq_rp].addr;
            c_left  <= (rq[rq_rp].length == 10'd0) ? 11'd1024 : {1'b0, rq[rq_rp].length};
            c_first <= 1'b1;
            c_st    <= C_HDR;
          end
        end
        C_HDR: begin
          c_n <= (c_left < 11'(c_room)) ? 7'(c_left) : c_room;
          h_dw0 <= '0;
          h_dw0.fmt <= c_hdr_q.ok ? 2'b10 : 2'b00;
          h_dw0.tlp_type <= TLP_TYPE_CPL;
          h_dw0.tc <= c_hdr_q.tc;
          h_dw0.attr <= c_hdr_q.attr;
          h_dw0.length <= ~c_hdr_q.ok ? 10'd0 : (c_left < 11'(c_room)) ? 10'(c_left) : 10'(c_room);
          h_dw1.completer_id <= 16'h0000;
          h_dw1.cpl_status <= c_hdr_q.ok ? CPL_SC : CPL_UR;
          h_dw1.bcm <= 1'b0;
          h_dw1.byte_count <= 12'({c_left, 2'b00} - 13'(c_first ? c_lo : 2'd0) - 13'(c_hi));
          h_dw2.requester_id <= c_hdr_q.dw1.requester_id;
          h_dw2.tag <= c_hdr_q.dw1.tag;
          h_dw2.rsvd0 <= 1'b0;
          h_dw2.lower_addr <= {c_a[4:0], c_first ? c_lo : 2'd0};
          c_todo <= ~c_hdr_q.ok ? 7'd1 : ((c_left < 11'(c_room)) ? 7'(c_left) : c_room) + 7'd1;
          c_b1 <= 1'b1;
          c_p <= c_a - dw_addr_t'(1);
          c_st <= C_B0;
        end
        C_B0: begin
          if (cq_room) begin
            c_st <= C_BODY;
          end
        end
        C_BODY: begin
          if (cq_room) begin
            c_b1   <= 1'b0;
            c_p    <= c_p + dw_addr_t'(2);
            c_todo <= c_todo - 7'd2;
            if (c_todo <= 7'd2) begin
              c_first <= 1'b0;
              c_a     <= c_a + dw_addr_t'(c_n);
              c_left  <= c_left - 11'(c_n);
              c_st    <= (~c_hdr_q.ok | (c_left == 11'(c_n))) ? C_IDLE : C_HDR;
            end
          end
        end
        default: c_st <= C_IDLE;
      endcase
    end
  end

  // Beat out of the memory read: header DW0-1, DW2 with data 0, or two data DWs
  assign cq_head = cq[cq_rp];

  always_ff @(posedge clk) begin
    if (p_vld) begin
      cq[cq_wp] <= '{
          data: p_b0 ? {h_dw1, h_dw0} : {bswap(r_hi), p_b1 ? h_dw2 : bswap(r_lo)},
          half: p_half,
          last: p_last,
          dws: (p_b0 | p_nodata) ? 2'd0 : (2'd2 - 2'(p_half) - 2'(p_b1))
      };
    end
  end

  always_ff @(posedge clk or negedge resetn) begin
    if (!resetn) begin
      cq_wp  <= '0;
      cq_rp  <= '0;
      cq_cnt <= '0;
    end
    else begin
      if (p_vld) begin
        cq_wp <= cq_wp + 2'd1;
      end
      if (cq_pop) begin
        cq_rp <= cq_rp + 2'd1;
      end
      cq_cnt <= cq_cnt + 3'(p_vld) - 3'(cq_pop);
    end
  end

  // ---- Read port and JTAG window ---------------------------------------------
  // Read port: the CplD builder first, then a CPU load, else the JTAG address.
  // dbg_addr and dbg_arg come from the JTAG clock: two flops each, bit by bit.
  // That holds for a multi-bit value only while it stands still: the JTAG host
  // sets one, then waits many clocks before it reads or sets the next, so a
  // word caught mid-change is right again a clock later. dbg_data
  // takes the DW whenever the port is free
  logic              dbg_now;
  logic              dbg_q;
  (* ASYNC_REG = "TRUE" *)logic [MEM_AW-1:0] dbg_addr_s1;
  (* ASYNC_REG = "TRUE" *)logic [MEM_AW-1:0] dbg_addr_s2;
  (* ASYNC_REG = "TRUE" *)logic [      31:0] dbg_arg_s1;
  (* ASYNC_REG = "TRUE" *)logic [      31:0] dbg_arg_s2;
  logic [ 1:0] NC_dbg_byte;
  assign       NC_dbg_byte = dbg_addr_s2[1:0];

  assign cpu_ld_now  = cpu_ld & cpu_mem & ~c_rd;
  assign dbg_now     = ~c_rd & ~cpu_ld_now;
  assign r_en        = 1'b1;
  assign r_p         = c_rd ? c_p : cpu_ld_now ? mem.addr[MEM_AW-1:2] : dbg_addr_s2[MEM_AW-1:2];

  always_ff @(posedge clk) begin
    dbg_addr_s1 <= dbg_addr;
    dbg_addr_s2 <= dbg_addr_s1;
    dbg_arg_s1  <= dbg_arg;
    dbg_arg_s2  <= dbg_arg_s1;
  end

  always_ff @(posedge clk or negedge resetn) begin
    if (!resetn) begin
      cpu_ld_q <= 1'b0;
      dbg_q    <= 1'b0;
      dbg_data <= '0;
      st_rdy   <= 1'b0;
      reg_rdy  <= 1'b0;
      reg_q    <= '0;
    end
    else begin
      cpu_ld_q <= cpu_ld_now;
      dbg_q    <= dbg_now;
      if (dbg_q) begin
        dbg_data <= r_lo;
      end
      st_rdy  <= cpu_st;
      reg_rdy <= cpu_ld & ~cpu_mem;
      reg_q   <= reg_mux;
    end
  end

  // ---- Tx arbitration --------------------------------------------------------
  // CplDs and the SOC's TLPs take turns, TLP by TLP. Once a TLP has started
  // (tx_lock), its source keeps the link to its last beat
  logic tx_own;
  logic tx_lock;
  logic tx_last_own;
  logic tx_cpl;
  logic cq_vld;

  assign cq_vld        = (cq_cnt != 3'd0);
  assign tx_cpl        = tx_lock ? tx_own : (cq_vld & (~tx_soc.tvalid | ~tx_last_own));

  assign tx.tvalid     = tx_cpl ? cq_vld                              : tx_soc.tvalid;
  assign tx.tdata      = tx_cpl ? cq_head.data                        : tx_soc.tdata;
  assign tx.tkeep      = tx_cpl ? (cq_head.half ? KEEP_LO : KEEP_ALL) : tx_soc.tkeep;
  assign tx.tlast      = tx_cpl ? cq_head.last                        : tx_soc.tlast;
  assign tx.tuser      = tx_cpl ? '0                                  : tx_soc.tuser;
  assign tx_soc.tready = ~tx_cpl & tx.tready;
  assign cq_pop        = tx_cpl & cq_vld & tx.tready;

  always_ff @(posedge clk or negedge resetn) begin
    if (!resetn) begin
      tx_own      <= 1'b0;
      tx_lock     <= 1'b0;
      tx_last_own <= 1'b0;
    end
    else begin
      if (tx.tvalid) begin
        tx_own  <= tx_cpl;
        tx_lock <= ~(tx.tready & tx.tlast);
        if (tx.tready && tx.tlast) begin
          tx_last_own <= tx_cpl;
        end
      end
    end
  end

  // ---- Registers and counters ------------------------------------------------
  // Map: 2.rtl/README.md. Writes: DWs and TLPs of the MWrs that hit. Reads:
  // DWs of the CplDs, and every MRd. dws1 and clks start at the end of the
  // first TLP, so dws1 / clks is the steady-state rate. Misses count in errs
  logic        [15:0] n_bad_rd;
  logic        [15:0] n_bad_wr;
  logic        [31:0] wr_dws;
  logic        [31:0] wr_dws1;
  logic        [31:0] wr_clks;
  logic        [31:0] wr_time;
  logic        [31:0] wr_tlps;
  logic               wr_run;
  tlp_dw_cnt_t        wr_len;
  logic        [31:0] rd_dws;
  logic        [31:0] rd_dws1;
  logic        [31:0] rd_clks;
  logic        [31:0] rd_time;
  logic        [31:0] rd_reqs;
  logic               rd_run;
  logic        [ 7:0] rd_acc;
  logic        [ 7:0] rd_len;
  logic               rd_done;

  assign clr = cpu_st & ~cpu_mem & (mem.addr[7:2] == 6'd1) & mem.wstrb[0] & mem.wdata[1];

  always_comb begin
    unique case (mem.addr[7:2])
      6'd0:    reg_mux = {16'h484D, 8'h00, 8'(MEM_AW)};
      6'd1:    reg_mux = {31'd0, cpl256};
      6'd2:    reg_mux = dbg_arg_s2;
      6'd3:    reg_mux = {n_bad_wr, n_bad_rd};
      6'd4:    reg_mux = wr_dws;
      6'd5:    reg_mux = wr_dws1;
      6'd6:    reg_mux = wr_clks;
      6'd7:    reg_mux = wr_tlps;
      6'd8:    reg_mux = rd_dws;
      6'd9:    reg_mux = rd_dws1;
      6'd10:   reg_mux = rd_clks;
      6'd11:   reg_mux = rd_reqs;
      default: reg_mux = 32'd0;
    endcase
  end

  always_ff @(posedge clk or negedge resetn) begin
    if (!resetn) begin
      cpl256   <= 1'b0;
      n_bad_rd <= '0;
      n_bad_wr <= '0;
      wr_dws   <= '0;
      wr_dws1  <= '0;
      wr_clks  <= '0;
      wr_time  <= '0;
      wr_tlps  <= '0;
      wr_run   <= 1'b0;
      wr_len   <= '0;
      rd_dws   <= '0;
      rd_dws1  <= '0;
      rd_clks  <= '0;
      rd_time  <= '0;
      rd_reqs  <= '0;
      rd_run   <= 1'b0;
      rd_acc   <= '0;
      rd_len   <= '0;
      rd_done  <= 1'b0;
    end
    else begin
      if (cpu_st && !cpu_mem && (mem.addr[7:2] == 6'd1) && mem.wstrb[0]) begin
        cpl256 <= mem.wdata[0];
      end

      if (rx_take && rx.tlast) begin
        wr_len <= r_len;
      end
      wr_time <= wr_time + 32'd1;
      if (wr_done) begin
        wr_dws  <= wr_dws + 32'(wr_len);
        wr_tlps <= wr_tlps + 32'd1;
        wr_run  <= 1'b1;
        if (!wr_run) begin
          wr_time <= 32'd1;
        end
        else begin
          wr_dws1 <= wr_dws1 + 32'(wr_len);
          wr_clks <= wr_time;
        end
      end
      if (wr_bad) begin
        n_bad_wr <= n_bad_wr + 16'd1;
      end

      if (rq_push) begin
        rd_reqs <= rd_reqs + 32'd1;
        if (!r_hit) begin
          n_bad_rd <= n_bad_rd + 16'd1;
        end
      end
      rd_done <= 1'b0;
      if (cq_pop) begin
        rd_acc <= cq_head.last ? 8'd0 : rd_acc + 8'(cq_head.dws);
        if (cq_head.last) begin
          rd_len  <= rd_acc + 8'(cq_head.dws);
          rd_done <= 1'b1;
        end
      end
      rd_time <= rd_time + 32'd1;
      if (rd_done) begin
        rd_dws <= rd_dws + 32'(rd_len);
        rd_run <= 1'b1;
        if (!rd_run) begin
          rd_time <= 32'd1;
        end
        else begin
          rd_dws1 <= rd_dws1 + 32'(rd_len);
          rd_clks <= rd_time;
        end
      end

      if (clr) begin
        n_bad_rd <= '0;
        n_bad_wr <= '0;
        wr_dws   <= '0;
        wr_dws1  <= '0;
        wr_clks  <= '0;
        wr_tlps  <= '0;
        wr_run   <= 1'b0;
        rd_dws   <= '0;
        rd_dws1  <= '0;
        rd_clks  <= '0;
        rd_reqs  <= '0;
        rd_run   <= 1'b0;
      end
    end
  end

  if ((BASE & ((32'd1 << MEM_AW) - 32'd1)) != 32'd0 || MEM_AW > 23) begin : g_base_check
    $error("host_mem: BASE must be a multiple of 2**MEM_AW, MEM_AW at most 23");
  end

endmodule : host_mem

// -----------------------------------------------------------------------------
// Project:     openPCIE
// Description: NLnet-sponsored open-source implementation
// Version:     1.0
// Date:        Dec 23, 2026
// -----------------------------------------------------------------------------
