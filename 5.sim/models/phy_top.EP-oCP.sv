// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// openPCIE * NLnet-sponsored open-source implementation
//--------------------------------------------------------------------------
// Description:
//   phy_top for make EP=ocp: the link partner of the PCIE_2_1 hard macro is
//   openCologne-PCIE's endpoint RTL (models/ocp_ep.sv), not the pcieVHost
//   endpoint of models/phy_top.EP-PIPE-BFM.sv. Same module name and ports,
//   the same behavioural PIPE PHY on the hard macro's side:
//
//     PCIE_2_1 <-16-bit PIPE-> pipe_phy_core  <- gearbox ->  oCP phy_vproc_rc
//                 125 MHz      (2 symbols)       FIFOs        (8 symbols)
//                                                            31.25 MHz
//                                              <-64-bit pipe_if-> oCP pcie_top
//
//   Both PHYs give their partner side one symbol an element, NOSIG for
//   electrical idle (openPCIE_BFM pipe_phy_core.sv). Between them, one symbol
//   FIFO a direction: the hard macro's side moves 2 symbols a 125 MHz PCLK,
//   ours 8 a 31.25 MHz PCLK, the same 250 Msymbol/s. Both clocks come from
//   ideal sources (the MMCM model, and a behavioural 31.25 MHz here), so the
//   rates match exactly and the FIFOs need no SKP handling. Each reader starts
//   once its FIFO holds 16 symbols (64 ns), and then reads every clock; an
//   empty or overfull FIFO is reported. Pairs stay pairs: a COM the hard
//   macro sends in symbol 0 of its word lands on an even symbol of ours (our
//   MAC takes it in any of the eight), and ours land in symbol 0 or 1 of the
//   hard macro's.
//
//   Gen1 only: our EP advertises 2.5 GT/s, so the hard macro must not change
//   the rate. A change to 5 GT/s doubles the hard macro's side; it is
//   reported, and the FIFO toward our EP overflows.
//
//   Resets: our EP's PERST# is rst125_n, the hard macro side's PERST# made
//   synchronous (clk_rst_gen). Its board clock is 25 MHz.
//==========================================================================

module phy_top
  import link_pkg::*;
  import openPCIE_BFM_pkg::*;
(
  input  logic [5:0]                pl_ltssm_state,

  pipe_if.phy                       pipe_mac,

  output logic [PCIE_LANES-1:0]     pci_exp_txn,
  output logic [PCIE_LANES-1:0]     pci_exp_txp,
  input  logic [PCIE_LANES-1:0]     pci_exp_rxn,
  input  logic [PCIE_LANES-1:0]     pci_exp_rxp,

  input  logic                      refclk_p,
  input  logic                      refclk_n,
  input  logic                      rst125_n,    // released on clk125
  input  logic                      pipe_rst_n,  // released on pipe_clk

  input  logic                      pipe_clk_in,
  input  logic                      pipe_drp_clk_in,
  input  logic                      pipe_mmcm_lock_in,
  output logic                      pipe_txoutclk_out,
  output logic                      pipe_clk_sel_out,

  output logic                      phy_rdy_n
);

  if (PCIE_LANES != 1) begin : g_x1_only
    $fatal(1, "EP=ocp is x1: openCologne-PCIE is a one-lane endpoint");
  end

  assign pci_exp_txp = '0;
  assign pci_exp_txn = '0;

  //------------------------------------------------------------------
  // Clocks, as in phy_top.EP-PIPE-BFM.sv: TXOUTCLK 100 MHz into
  // clk_rst_gen's MMCM, which makes PCLK
  //------------------------------------------------------------------
  localparam int TXOUTCLK_HALF_PS = 5000;   // 100 MHz
  localparam int OCP_PCLK_HALF_PS = 16000;  // 31.25 MHz, our EP's PCLK
  localparam int BRD_HALF_PS      = 20000;  // 25 MHz, our EP's board clock

  bit txoutclk, ocp_pclk, clk_brd;

  initial begin
    txoutclk = 1'b0;
    ocp_pclk = 1'b0;
    clk_brd  = 1'b0;
  end

  always #(TXOUTCLK_HALF_PS * 1ns / 1000.0) txoutclk = ~txoutclk;
  always #(OCP_PCLK_HALF_PS * 1ns / 1000.0) ocp_pclk = ~ocp_pclk;
  always #(BRD_HALF_PS      * 1ns / 1000.0) clk_brd  = ~clk_brd;

  assign pipe_txoutclk_out = txoutclk;
  assign pipe_clk_sel_out  = pipe_mac.tx_ctrl.rate;

  logic  pipe_clk;
  assign pipe_clk = pipe_clk_in;

  // the rate the hard macro asks for: any 5 GT/s is reported
  bit rate_sel;

  initial rate_sel = 1'b0;

  always @(pipe_mac.tx_ctrl.rate) begin
    rate_sel = (pipe_mac.tx_ctrl.rate === 1'b1);
    if (rate_sel) begin
      tb.model_errs++;
      $error("%t  OCP    the hard macro changes the rate to 5 GT/s: our EP is Gen1 only", $realtime);
    end
  end

  //------------------------------------------------------------------
  // The hard macro's PHY (openPCIE_BFM pipe_phy_core.sv), as in
  // phy_top.EP-PIPE-BFM.sv
  //------------------------------------------------------------------
  vh_rx_sym_t [1:0] hm_tx;   // hard macro -> our EP, 2 symbols a pipe_clk
  vh_sym_t    [1:0] hm_rx;   // our EP -> hard macro
  logic [15:0]      mac_rx_data;
  logic [ 1:0]      mac_rx_datak;
  logic             mac_rx_valid, mac_rx_elec_idle;
  logic             phy_status;
  logic [ 2:0]      rx_status;
  logic             phy_rdy;

  pipe_phy_core #(
    .LANES         (1),
    .BYTES         (2),
    .TX_FLOP       (1),
    .RDY_LAT       (256),
    .RST_LAT       (0),
    .PHYSTATUS_LAT (8),
    .RCVRDET_LAT   (16)
  ) u_phy (
    .pclk          (pipe_clk),
    .rst_n         (pipe_rst_n),
    .phy_rdy       (phy_rdy),

    .mac_reset     (pipe_mac.tx_ctrl.reset),
    .powerdown     (pipe_mac.tx[0].powerdown),
    .rate          (pipe_mac.tx_ctrl.rate),
    .tx_detect_rx  (pipe_mac.tx_ctrl.rcvr_det),
    .tx_elec_idle  (pipe_mac.tx[0].elec_idle),
    .tx_data       (pipe_mac.tx[0].data),
    .tx_datak      (pipe_mac.tx[0].char_is_k),

    .phy_status    (phy_status),
    .rx_status     (rx_status),
    .rx_valid      (mac_rx_valid),
    .rx_elec_idle  (mac_rx_elec_idle),
    .rx_data       (mac_rx_data),
    .rx_datak      (mac_rx_datak),

    .rcvr_present  (1'b1),
    .host_rx       (hm_tx),
    .host_tx       (hm_rx)
  );

  assign phy_rdy_n = ~phy_rdy;

  // under its old name, for the dumps (tb.sv)
  logic rx_active;
  assign rx_active = mac_rx_valid;

  assign pipe_mac.rx[0].data          = mac_rx_data;
  assign pipe_mac.rx[0].char_is_k     = mac_rx_datak;
  assign pipe_mac.rx[0].valid         = mac_rx_valid;
  assign pipe_mac.rx[0].chanisaligned = mac_rx_valid;
  assign pipe_mac.rx[0].status        = rx_status;
  assign pipe_mac.rx[0].phy_status    = phy_status;
  assign pipe_mac.rx[0].elec_idle     = mac_rx_elec_idle;

  //------------------------------------------------------------------
  // Gearbox: one symbol FIFO a direction
  //------------------------------------------------------------------
  localparam int START = 16;   // symbols in a FIFO before its reader starts
  localparam int LIMIT = 64;   // more: the writer runs faster than the reader
  // every slip, and a rate change, counts in tb.model_errs: the run fails (tb.sv)

  vh_sym_t dn_q[$], up_q[$];   // hard macro -> our EP, our EP -> hard macro
  bit      dn_run, up_run;
  int      dn_under, dn_over, up_under, up_over;

  logic [8*9-1:0]  ocp_tx;     // to our PHY: what the hard macro sent
  logic [8*10-1:0] ocp_rx;     // from our PHY: what our MAC sent

  initial begin
    dn_run   = 1'b0;
    up_run   = 1'b0;
    dn_under = 0;
    dn_over  = 0;
    up_under = 0;
    up_over  = 0;
    ocp_tx   = {8{NOSIG_SYM}};
    hm_rx    = {2{vh_sym_t'(NOSIG_SYM)}};
  end

  // the hard macro's side: write 2, read 2
  always @(posedge pipe_clk) begin
    if (pipe_rst_n === 1'b1) begin
      for (int s = 0; s < 2; s++) dn_q.push_back(hm_tx[s].sym);
      if (dn_q.size() > LIMIT) begin
        tb.model_errs++;
        if (dn_over++ < 4) $error("%t  OCP    FIFO to our EP overflows", $realtime);
        void'(dn_q.pop_front());
        void'(dn_q.pop_front());
      end
    end

    if (!up_run && up_q.size() >= START) up_run = 1'b1;
    for (int s = 0; s < 2; s++) begin
      if (up_run && up_q.size() == 0) begin
        tb.model_errs++;
        if (up_under++ < 4) $error("%t  OCP    FIFO to the hard macro runs empty", $realtime);
      end
      hm_rx[s] <= (up_run && up_q.size() != 0) ? up_q.pop_front() : vh_sym_t'(NOSIG_SYM);
    end
  end

  // our EP's side: write 8, read 8
  always @(posedge ocp_pclk) begin
    if (rst125_n === 1'b1) begin
      for (int s = 0; s < 8; s++) up_q.push_back(vh_sym_t'(ocp_rx[10*s +: 9]));
      if (up_q.size() > LIMIT) begin
        tb.model_errs++;
        if (up_over++ < 4) $error("%t  OCP    FIFO to the hard macro overflows", $realtime);
        repeat (8) void'(up_q.pop_front());
      end
    end

    if (!dn_run && dn_q.size() >= START) dn_run = 1'b1;
    for (int s = 0; s < 8; s++) begin
      if (dn_run && dn_q.size() == 0) begin
        tb.model_errs++;
        if (dn_under++ < 4) $error("%t  OCP    FIFO to our EP runs empty", $realtime);
      end
      ocp_tx[9*s +: 9] <= (dn_run && dn_q.size() != 0) ? dn_q.pop_front() : NOSIG_SYM;
    end
  end

  //------------------------------------------------------------------
  // openCologne-PCIE's endpoint, from the library ocp
  //------------------------------------------------------------------
  logic ocp_phy_rdy, ocp_dll_up, ocp_fw_pass;

  ocp_ep u_ocp (
    .clk_brd (clk_brd),
    .perst_n (rst125_n),
    .pclk    (ocp_pclk),
    .host_tx (ocp_tx),
    .host_rx (ocp_rx),
    .phy_rdy (ocp_phy_rdy),
    .dll_up  (ocp_dll_up),
    .fw_pass (ocp_fw_pass)
  );

  final begin
    $display("  Gearbox (phy_top.EP-oCP.sv): FIFO to our EP: %0d empty, %0d overfull; to the hard macro: %0d empty, %0d overfull",
             dn_under, dn_over, up_under, up_over);
  end

  //------------------------------------------------------------------
  // The hard macro's LTSSM, every change (as phy_top.EP-PIPE-BFM.sv)
  //------------------------------------------------------------------
  logic [5:0] ltssm_q;

  always_ff @(posedge pipe_clk or negedge pipe_rst_n) begin
    ltssm_q <= pl_ltssm_state;

    if (pipe_rst_n && ltssm_q !== pl_ltssm_state) begin
      $display("%t  LTSSM  0x%02h -> 0x%02h %s", $realtime, ltssm_q, pl_ltssm_state,
               ltssm_name(pl_ltssm_state));
    end
  end

  function automatic string ltssm_name(input logic [5:0] s);
    case (s)
      6'h00: return "DETECT_QUIET";
      6'h01: return "DETECT_ACTIVE";
      6'h02: return "POLLING_ACTIVE";
      6'h03: return "POLLING_COMPLIANCE";
      6'h04: return "POLLING_CONFIGURATION";
      6'h05: return "CONFIG_LINKWIDTH_START";
      6'h06: return "CONFIG_LINKWIDTH_ACCEPT";
      6'h07: return "CONFIG_LANENUM_WAIT";
      6'h08: return "CONFIG_LANENUM_ACCEPT";
      6'h09: return "CONFIG_COMPLETE";
      6'h0A: return "CONFIG_IDLE";
      6'h0B: return "RECOVERY_RCVRLOCK";
      6'h0C: return "RECOVERY_SPEED";
      6'h0D: return "RECOVERY_RCVRCFG";
      6'h0E: return "RECOVERY_IDLE";
      6'h10: return "L0";
      6'h16: return "L0  (linkup)";
      default: return "";
    endcase
  endfunction

endmodule

// -----------------------------------------------------------------------------
// Project:     openPCIE
// Description: NLnet-sponsored open-source implementation
// Version:     1.0
// Date:        Dec 6, 2026
// -----------------------------------------------------------------------------
