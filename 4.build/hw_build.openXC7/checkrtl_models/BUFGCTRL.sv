// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// BUFGCTRL in plain RTL, for the checkrtl phase of run-lint.sh only: the clock
// multiplexer with two selects (S0, S1) and two clock enables (CE0, CE1). With
// it instead of a black box, the checker sees that the output has the clocks
// of both inputs.
//
// UG472: a select may change at any time (with IGNORE low, the switch waits for
// the clocks; a select that misses its setup only delays it), a clock enable
// has a setup and hold to its clock (a miss can glitch). So each select goes
// through a two-flop synchronizer of its clock: the flops stand for that
// guarantee, as in wireguard-fpga's BUFGMUX_CTRL.sv. A clock enable is
// sampled by one flop of its clock: from another clock, it stays a finding.
// IGNOREn high skips the wait: the select is taken from the first flop, so
// a select from another clock is a finding then too. Each clock has its
// enable in a latch that is open while that clock is low.
//
// Left out: the wait of one clock for the other, PRESELECT_*, INIT_OUT (the
// output before the first switch). They change no crossing. So this is no
// simulation model. The parameters are those of the Yosys stub: the
// checkrtl_models pass keeps what read_slang gave each instance.

module BUFGCTRL #(
    parameter [0:0] INIT_OUT = 1'b0,
    parameter PRESELECT_I0 = "FALSE",
    parameter PRESELECT_I1 = "FALSE",
    parameter [0:0] IS_CE0_INVERTED = 1'b0,
    parameter [0:0] IS_CE1_INVERTED = 1'b0,
    parameter [0:0] IS_S0_INVERTED = 1'b0,
    parameter [0:0] IS_S1_INVERTED = 1'b0,
    parameter [0:0] IS_IGNORE0_INVERTED = 1'b0,
    parameter [0:0] IS_IGNORE1_INVERTED = 1'b0
) (
    output logic O,
    input  logic I0,
    input  logic I1,
    input  logic S0,
    input  logic S1,
    input  logic CE0,
    input  logic CE1,
    input  logic IGNORE0,
    input  logic IGNORE1
);

  logic s0_m, s0_q, ce0_q;  // the select, synchronized, and the enable of I0
  logic s1_m, s1_q, ce1_q;
  logic s0, s1;  // the select each clock takes
  logic en0, en1;  // which clock is on

  always_ff @(posedge I0) begin
    s0_m  <= S0 ^ IS_S0_INVERTED;
    s0_q  <= s0_m;
    ce0_q <= CE0 ^ IS_CE0_INVERTED;
  end

  always_ff @(posedge I1) begin
    s1_m  <= S1 ^ IS_S1_INVERTED;
    s1_q  <= s1_m;
    ce1_q <= CE1 ^ IS_CE1_INVERTED;
  end

  assign s0 = (IGNORE0 ^ IS_IGNORE0_INVERTED) ? s0_m : s0_q;
  assign s1 = (IGNORE1 ^ IS_IGNORE1_INVERTED) ? s1_m : s1_q;

  always_latch if (!I0) en0 = s0 & ce0_q;
  always_latch if (!I1) en1 = s1 & ce1_q;

  assign O = (I0 & en0) | (I1 & en1);

endmodule

// -----------------------------------------------------------------------------
// Project:     openPCIE
// Description: NLnet-sponsored open-source implementation
// -----------------------------------------------------------------------------
