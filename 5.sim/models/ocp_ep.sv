// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// openPCIE * NLnet-sponsored open-source implementation
//--------------------------------------------------------------------------
// Description:
//   ocp_ep: openCologne-PCIE's endpoint RTL (its pcie_top: MAC, DLL, TL and
//   the SOC with its firmware) as the link partner of the hard macro (make
//   EP=ocp). Compiled with the oCP sources into the library ocp: both
//   projects have a pcie_top, clk_rst_gen, pipe_if, soc_top, csr_pkg and
//   more, so ocp keeps them apart (xelab -L work -L ocp: an instance takes
//   the module of its own library). Plain ports, no oCP types.
//
//   Inside, as oCP's own bench with EP=rtl IFACE=pipe (its 5.sim tb.sv and
//   models/tb_glue_ep_rtl.sv): oCP's PHY socket models/phy_vproc_rc.sv
//   (pipe_phy_core, 8 symbols a PCLK), written out here, under pcie_top. host_tx and host_rx are that PHY's
//   partner side, one symbol an element: {k, data}, and {err, k, data}.
//
//   Firmware: soc_top loads "firmware.hex", which here is the RC's, so the
//   EP's own image (ocp_firmware.hex, from the Makefile) replaces it before
//   the first clock.
//==========================================================================

module ocp_ep
  import pipe_pkg::*;
  import mac_pkg::*;
  import tl_pkg::*;
(
    input  logic          clk_brd,    // 25 MHz board clock
    input  logic          perst_n,
    input  logic          pclk,       // 31.25 MHz: 8 symbols a clock, Gen1
    input  logic [8*9-1:0]  host_tx,  // RC -> EP, 8 x {k, data}
    output logic [8*10-1:0] host_rx,  // EP -> RC, 8 x {err, k, data}
    output logic          phy_rdy,
    output logic          dll_up,
    output logic          fw_pass
);

  pipe_if pipe_mac ();

  // oCP's models/phy_vproc_rc.sv, with RxStatus cast: xelab takes no plain
  // vector into the enum pipe.rx_status there (VRFC 10-2649)
  logic [2:0] rx_status;

  assign pipe_mac.pclk       = pclk;
  assign pipe_mac.rx_status  = rx_status_e'(rx_status);

  pipe_phy_core #(
      .LANES        (1),
      .BYTES        (8),
      .RDY_LAT      (15),
      .RCVRDET_LAT  (4)
  ) u_phy (
      .pclk         (pclk),
      .rst_n        (perst_n),
      .phy_rdy      (phy_rdy),

      .mac_reset    (!pipe_mac.reset_n),
      .powerdown    (pipe_mac.power_down),
      .rate         (1'b0),
      .tx_detect_rx (pipe_mac.tx_detect_rx),
      .tx_elec_idle (pipe_mac.tx_elec_idle),
      .tx_data      (pipe_mac.tx.data),
      .tx_datak     (pipe_mac.tx.kcode),

      .phy_status   (pipe_mac.phy_status),
      .rx_status    (rx_status),
      .rx_valid     (pipe_mac.rx_valid),
      .rx_elec_idle (pipe_mac.rx_elec_idle),
      .rx_data      (pipe_mac.rx.data),
      .rx_datak     (pipe_mac.rx.kcode),

      .rcvr_present (1'b1),
      .host_rx      (host_rx),
      .host_tx      (host_tx)
  );

  // pcie_top's DMA user streams: tied off (oCP 5.sim/models/ep_dma_tieoff.sv)
  axis_if #(.DATA_W (64)) dma_src ();
  axis_if #(.DATA_W (64)) dma_snk ();

  // BAR0's user logic, outside pcie_top: a tie-off, as oCP's tb.sv has it
  // without SOC_USER_MODEL. Every request ends at once, reads give 0
  logic ep_pclk;        // PCLK from pcie_top
  logic ep_core_rst_n;  // the core's reset, PCLK

  soc_if bar0_soc (
      .arst_n (ep_core_rst_n),
      .clk    (ep_pclk)
  );

  assign bar0_soc.rdy  = 1'b1;
  assign bar0_soc.rdat = '0;

  logic  unused_bar0;  // the requests, not used by the tie-off
  assign unused_bar0 = ^{bar0_soc.vld, bar0_soc.addr, bar0_soc.we, bar0_soc.wdat};

  pcie_top u_dut (
      .clk_brd    (clk_brd),
      .perst_n    (perst_n),
      .pipe_mac   (pipe_mac),
      .phy_rdy    (phy_rdy),
      .rst_pipe_n (),
      .clk_aon    (),
      .dll_up     (dll_up),
      .fw_pass    (fw_pass),
      .pclk       (ep_pclk),
      .core_rst_n (ep_core_rst_n),
      .bar0_soc   (bar0_soc),
      .dma_src    (dma_src),
      .dma_snk    (dma_snk)
  );

  ep_dma_tieoff u_dma_tieoff (
      .dma_src (dma_src),
      .dma_snk (dma_snk)
  );

  // The EP's firmware over the RC's, which soc_top read at time 0
  initial begin
    #(0.5 * 1ns);
    for (int i = 0; i < 2048; i++) u_dut.u_soc.ram[i] = '0;
    $readmemh("ocp_firmware.hex", u_dut.u_soc.ram);
  end

  // Each reset source falls once before any clock, as oCP's bench does it
  // (models/tb_glue_ep_rtl.sv): an asynchronous reset acts on an edge here
  initial begin
    force u_dut.u_clk_rst_gen.rst_pipe_q = 1'b1;
    force u_dut.u_clk_rst_gen.mac_rst_q  = 1'b1;
    force u_dut.u_core.core_rst_n        = 1'b1;
    #(1 * 1ns);
    force u_dut.u_clk_rst_gen.rst_pipe_q = 1'b0;
    force u_dut.u_clk_rst_gen.mac_rst_q  = 1'b0;
    force u_dut.u_core.core_rst_n        = 1'b0;
    #(1 * 1ns);
    release u_dut.u_clk_rst_gen.rst_pipe_q;
    release u_dut.u_clk_rst_gen.mac_rst_q;
    release u_dut.u_core.core_rst_n;
  end

  //------------------------------------------------------------------
  // What our EP does, for the log
  //------------------------------------------------------------------
  ltssm_state_e ltssm;
  link_cnt_t    cnt;
  int           recoveries;   // entries into Recovery.RcvrLock
  int           l0_entries;

  assign ltssm = u_dut.u_core.u_mac.u_ltssm.state;
  assign cnt   = u_dut.u_core.link_cnt;

  initial begin
    recoveries = 0;
    l0_entries = 0;
  end

  always @(ltssm) begin
    $display("%t  EP     LTSSM %s", $realtime, ltssm.name());
    if (ltssm == RECOVERY_RCVRLOCK) recoveries++;
    if (ltssm == L0)                l0_entries++;
  end

  always @(dll_up)  $display("%t  EP     dll_up = %b", $realtime, dll_up);
  always @(fw_pass) $display("%t  EP     fw_pass = %b", $realtime, fw_pass);

  // link_counters (oCP 2.rtl/link_counters.sv), as the VSC at A0h has them
  final begin
    $display("  EP (openCologne-PCIE) ...");
    $display("    LTSSM state ........... %s, L0 entered %0d times, Recovery %0d times",
             ltssm.name(), l0_entries, recoveries);
    $display("    dll_up %b, fw_pass %b", dll_up, fw_pass);
    $display("    A4h PHY: L0 exits %0d, link downs %0d, code errors %0d, disparity errors %0d",
             cnt[7:0], cnt[15:8], cnt[23:16], cnt[31:24]);
    $display("    A8h DLL rx: bad TLPs %0d, bad DLLPs %0d, Naks sent %0d, duplicate TLPs %0d",
             cnt[39:32], cnt[47:40], cnt[55:48], cnt[63:56]);
    $display("    ACh DLL tx: Naks received %0d, replay timeouts %0d, REPLAY_NUM rollovers %0d, RX buffer errors %0d",
             cnt[71:64], cnt[79:72], cnt[87:80], cnt[95:88]);
  end

endmodule : ocp_ep

// -----------------------------------------------------------------------------
// Project:     openPCIE
// Description: NLnet-sponsored open-source implementation
// Version:     1.0
// Date:        Dec 6, 2026
// -----------------------------------------------------------------------------
