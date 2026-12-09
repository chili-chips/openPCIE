// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// the selects of a BUFGCTRL from a third clock with IGNORE high: the switch
// does not wait for the clocks, so a select from another clock can glitch
// without: none
// with:    cdc/single_flop

module t (
    input  logic clk_a,
    input  logic clk_m,
    input  logic clk_c,
    input  logic sel,
    input  logic d,
    output logic y
);
  logic clk_t, sel0_q, sel1_q, t_q;
  always_ff @(posedge clk_c) begin
    sel0_q <= ~sel;
    sel1_q <= sel;
  end
  BUFGCTRL u_mux (
      .I0      (clk_a),
      .I1      (clk_m),
      .S0      (sel0_q),
      .S1      (sel1_q),
      .CE0     (1'b1),
      .CE1     (1'b1),
      .IGNORE0 (1'b1),
      .IGNORE1 (1'b1),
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
