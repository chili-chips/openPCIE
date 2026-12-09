// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// FDCE in plain RTL, for the checkrtl phase of run-lint.sh only: a flop with a
// clock enable and an asynchronous clear, and its power-up value INIT. With it
// instead of a black box, the checker sees the flop: its clock, its clear and
// what it samples (the reset synchronizer of clk_rst_gen.sv is two of them).
//
// IS_C_INVERTED (the falling edge) is not modeled: it changes the edge, not the
// clock.

module FDCE #(
    parameter [0:0] INIT = 1'b0,
    parameter [0:0] IS_C_INVERTED = 1'b0,
    parameter [0:0] IS_D_INVERTED = 1'b0,
    parameter [0:0] IS_CLR_INVERTED = 1'b0
) (
    output logic Q,
    input  logic C,
    input  logic CE,
    input  logic CLR,
    input  logic D
);

  logic clr;
  assign clr = CLR ^ IS_CLR_INVERTED;

  logic q = INIT;  // power-up value: not X, for rule xctrl

  always_ff @(posedge C or posedge clr) begin
    if (clr) q <= 1'b0;
    else if (CE) q <= D ^ IS_D_INVERTED;
  end

  assign Q = q;

endmodule

// -----------------------------------------------------------------------------
// Project:     openPCIE
// Description: NLnet-sponsored open-source implementation
// -----------------------------------------------------------------------------
