// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// an FDCE that captures a register of another clock, its output used by logic
// without: none
// with:    cdc/single_flop

module t (
    input  logic clk_a,
    input  logic clk_b,
    input  logic d,
    output logic y
);
  logic a_q, b_q;
  always_ff @(posedge clk_a) a_q <= d;
  FDCE u_b (.C (clk_b), .CE (1'b1), .CLR (1'b0), .D (a_q), .Q (b_q));
  always_ff @(posedge clk_b) y <= ~b_q;
endmodule

// -----------------------------------------------------------------------------
// Project:     openPCIE
// Description: NLnet-sponsored open-source implementation
// -----------------------------------------------------------------------------
