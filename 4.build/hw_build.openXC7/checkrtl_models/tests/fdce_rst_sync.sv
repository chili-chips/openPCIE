// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// a reset synchronizer of two FDCE, as in clk_rst_gen.sv: its output resets
// the flops of its clock
// without: none
// with:    none

module t (
    input  logic clk,
    input  logic arst,
    input  logic d,
    output logic y
);
  logic [1:0] s;
  FDCE #(.INIT (1'b0)) u_s0 (.C (clk), .CE (1'b1), .CLR (arst), .D (1'b1), .Q (s[0]));
  FDCE #(.INIT (1'b0)) u_s1 (.C (clk), .CE (1'b1), .CLR (arst), .D (s[0]), .Q (s[1]));
  always_ff @(posedge clk or negedge s[1]) begin
    if (!s[1]) y <= 1'b0;
    else y <= d;
  end
endmodule

// -----------------------------------------------------------------------------
// Project:     openPCIE
// Description: NLnet-sponsored open-source implementation
// -----------------------------------------------------------------------------
