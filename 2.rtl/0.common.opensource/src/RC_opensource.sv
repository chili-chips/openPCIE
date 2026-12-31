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

module RC_opensource
  import link_pkg::*;
  import pcie_pkg::*;
#(
    // 1: the fpgacapZero logic analyzer on JTAG (BSCANE2 USER1), make FCAPZ=1
    // in 4.build/hw_build.openXC7 (2.rtl/README.md, "On-chip debug")
    parameter bit FCAPZ = 1'b0
) (
    input  logic                  refclk_p,
    input  logic                  refclk_n,

    input  logic [PCIE_LANES-1:0] rxn,
    input  logic [PCIE_LANES-1:0] rxp,
    output logic [PCIE_LANES-1:0] txn,
    output logic [PCIE_LANES-1:0] txp,

    input  logic                  perst_n,      // PERST# from the connector (pin J1), active low

    output logic [3:0]            led_link_up,

    output logic                  clk_req
);


  logic        user_clk;
  logic        core_rst_n;
  logic        trn_link_up;
  logic        fw_pass;

  // For the logic analyzer (FCAPZ) only
  logic [31:0] fw_result;
  logic [ 5:0] pl_ltssm_state;




  // TLP streams between the SOC and the PCIE stack
  axis_if #(
      .DATA_W (TRN_DATA_W),
      .USER_W ($bits(pcie_tx_tuser_t))
  ) s_axis_tx ();
  axis_if #(
      .DATA_W (TRN_DATA_W),
      .USER_W ($bits(pcie_rx_tuser_t))
  ) m_axis_rx ();

  cfg_if cfg ();

`ifdef RC_HOST_MEM
  logic [31:0] dbg_addr;
  logic [31:0] dbg_data;
  logic [31:0] dbg_arg;
  logic        dbg_rst;
  logic        link_rst_n;

  assign link_rst_n = perst_n & ~dbg_rst;
`else
  logic link_rst_n;

  assign link_rst_n = perst_n;
`endif

  pcie_top u_pcie (
      .pci_exp_txp (txp),
      .pci_exp_txn (txn),
      .pci_exp_rxp (rxp),
      .pci_exp_rxn (rxn),

      .refclk_p (refclk_p),
      .refclk_n (refclk_n),
      .perst_n  (link_rst_n),

      .user_clk       (user_clk),
      .core_rst_n     (core_rst_n),
      .trn_link_up    (trn_link_up),
      .pl_ltssm_state (pl_ltssm_state),

      .s_axis_tx (s_axis_tx),
      .m_axis_rx (m_axis_rx),

      .cfg (cfg)
  );

  soc_top u_soc (
      .clk    (user_clk),
      .resetn (core_rst_n),

`ifdef RC_HOST_MEM
      .link_tx (s_axis_tx),
      .link_rx (m_axis_rx),

      .dbg_addr (dbg_addr),
      .dbg_arg  (dbg_arg),
      .dbg_data (dbg_data),
`else
      .s_axis_tx (s_axis_tx),
      .m_axis_rx (m_axis_rx),
`endif

      .cfg (cfg),

      .fw_pass   (fw_pass),
      .fw_result (fw_result)
  );

  // LEDs are active low: [3] the firmware passed its self-test, [2] link up
  assign led_link_up = {~fw_pass, ~trn_link_up, 2'b11};

  // ---- fpgacapZero logic analyzer (FCAPZ = 1) -----------------------------
  // 48 bits x 1024 samples on user_clk, read over JTAG (BSCANE2 USER1).
  // Probe map: 4.build/hw_build.openXC7/fcapz.prob. trigger_in is
  // fw_result != 0: with the host's ext-trigger-mode AND and an edge trigger
  // on fw_result, the capture fires when the firmware writes its result, not
  // when a reset clears it. No reset of ours: the setup the host writes over
  // JTAG survives PERST#, so arm first, then restart the link
  //
  generate
    if (FCAPZ) begin : g_fcapz
      logic [47:0] ela_probe;
      logic        NC_trigger_out;  // the ELA's unused outputs
      logic        NC_armed_out;
`ifdef RC_HOST_MEM
      // The JTAG window (2.rtl/README.md). PASS from a flop: fcapz's
      // synchronizer must not see the comparator's glitches
      logic [71:0] eio_in;
      logic [63:0] eio_out;
      logic [ 6:0] NC_eio_out;
      logic        eio_pass;

      always_ff @(posedge user_clk or negedge core_rst_n) begin
        if (!core_rst_n) begin
          eio_pass <= 1'b0;
        end
        else begin
          eio_pass <= fw_pass;
        end
      end

      assign eio_in     = {eio_pass, trn_link_up, pl_ltssm_state, fw_result, dbg_data};
      assign dbg_addr   = {8'h00, eio_out[23:0]};
      assign NC_eio_out = eio_out[30:24];
      assign dbg_rst    = eio_out[31];
      assign dbg_arg    = eio_out[63:32];
`else
      logic NC_eio_probe_out;
`endif
      logic ela_trigger;  // the firmware has written its result

      assign ela_trigger = (fw_result != 32'd0);

      assign ela_probe = {
        1'b0,  // 47
        fw_pass,  // 46
        core_rst_n,  // 45
        m_axis_rx.tlast,  // 44
        m_axis_rx.tready,  // 43
        m_axis_rx.tvalid,  // 42
        s_axis_tx.tlast,  // 41
        s_axis_tx.tready,  // 40
        s_axis_tx.tvalid,  // 39
        trn_link_up,  // 38
        pl_ltssm_state,  // 37:32
        fw_result  // 31:0
      };

      fcapz_ela_xilinx7 #(
          .SAMPLE_W   (48),
          .DEPTH      (1024),
          .INPUT_PIPE (1),     // probes registered first: off the user_clk critical paths
`ifdef RC_HOST_MEM
          .EIO_EN     (1),
          .EIO_IN_W   (72),
          .EIO_OUT_W  (64),
`endif
          .EXT_TRIG_EN (1)
      ) u_ela (
          .sample_clk   (user_clk),
          .sample_rst   (1'b0),
          .probe_in     (ela_probe),
          .trigger_in   (ela_trigger),
          .trigger_out  (NC_trigger_out),
          .armed_out    (NC_armed_out),
`ifdef RC_HOST_MEM
          .eio_probe_in  (eio_in),
          .eio_probe_out (eio_out)
`else
          .eio_probe_in  (1'b0),
          .eio_probe_out (NC_eio_probe_out)
`endif
      );
    end
`ifdef RC_HOST_MEM
    if (!FCAPZ) begin : g_no_fcapz
      logic [31:0] NC_dbg_data;

      assign NC_dbg_data = dbg_data;
      assign dbg_addr    = '0;
      assign dbg_arg     = '0;
      assign dbg_rst     = 1'b0;
    end
`endif
  endgenerate

  assign clk_req = 1'b0;

endmodule
// -----------------------------------------------------------------------------
// Project:     openPCIE
// Description: NLnet-sponsored open-source implementation
// Version:     1.0
// Date:        May 24, 2024
// -----------------------------------------------------------------------------
