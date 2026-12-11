// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// the selects of a BUFGCTRL from a third clock, one through an inverter (as
// clk_rst_gen.sv): since uhdm2rtlil#1965 checkrtl takes the inverter as a wire,
// so the model's select synchronizer is accepted
// without: none
// with:    none

module t (
    input  logic clk_a,
    input  logic clk_m,
    input  logic clk_c,
    input  logic sel,
    input  logic d,
    output logic y
);
  logic clk_t, sel_q, t_q;
  always_ff @(posedge clk_c) sel_q <= sel;
  BUFGCTRL u_mux (
      .I0      (clk_a),
      .I1      (clk_m),
      .S0      (~sel_q),
      .S1      (sel_q),
      .CE0     (1'b1),
      .CE1     (1'b1),
      .IGNORE0 (1'b0),
      .IGNORE1 (1'b0),
      .O       (clk_t)
  );
  always_ff @(posedge clk_t) begin
    t_q <= d;
    y   <= t_q;
  end
endmodule

// -----------------------------------------------------------------------------
// Project:     openPCIE
// Description: NLnet-sponsored open-source implementation
// -----------------------------------------------------------------------------
