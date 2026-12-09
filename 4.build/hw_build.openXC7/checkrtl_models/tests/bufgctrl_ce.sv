// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// a clock enable of a BUFGCTRL from another clock: it has a setup and hold
// to its clock (UG472)
// without: none
// with:    cdc/single_flop

module t (
    input  logic clk_a,
    input  logic clk_m,
    input  logic clk_c,
    input  logic ce,
    input  logic d,
    output logic y
);
  logic clk_t, ce_q, t_q;
  always_ff @(posedge clk_c) ce_q <= ce;
  BUFGCTRL u_mux (
      .I0      (clk_a),
      .I1      (clk_m),
      .S0      (1'b1),
      .S1      (1'b0),
      .CE0     (ce_q),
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
