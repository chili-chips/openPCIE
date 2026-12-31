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
// Description:
//   rc_cfg_mgmt: the Root Port's own Bus Master Enable and Max_Payload_Size.
//   After reset it writes two registers of its own configuration space
//   through the hard macro's management port, then stops
//==========================================================================

module rc_cfg_mgmt (
    input  logic        clk,
    input  logic        rst_n,

    output logic [ 9:0] dwaddr,
    output logic [31:0] di,
    output logic [ 3:0] byte_en_n,
    output logic        wr_en_n,
    input  logic        done_n
);

  // Config DW addresses: Command (0x04), Device Control (PCIe cap at 0x60, + 8)
  localparam logic [ 9:0] DW_COMMAND = 10'h001;
  localparam logic [ 9:0] DW_DEV_CTL = 10'h01A;

  // Command: I/O, Memory and Bus Master Enable
  localparam logic [31:0] COMMAND    = 32'h0000_0007;
  // Device Control: Max_Read_Request_Size 512 [14:12], Max_Payload_Size 256 [7:5]
  localparam logic [31:0] DEV_CTL    = 32'h0000_2020;

  typedef enum logic [2:0] {
    S_WAIT = 3'd0,
    S_CMD  = 3'd1,
    S_GAP  = 3'd2,
    S_DEV  = 3'd3,
    S_DONE = 3'd4
  } state_e;

  // Sequencer: wait 16 clocks, write Command, wait, write Device Control.
  // cnt runs free; done_n ends each write

  state_e       st;
  logic   [3:0] cnt;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st  <= S_WAIT;
      cnt <= '0;
    end
    else begin
      cnt <= cnt + 4'd1;
      unique case (st)
        S_WAIT:
        if (cnt == '1) begin
          st <= S_CMD;
        end
        S_CMD:
        if (!done_n) begin
          st <= S_GAP;
        end
        S_GAP:
        if (cnt == '1) begin
          st <= S_DEV;
        end
        S_DEV:
        if (!done_n) begin
          st <= S_DONE;
        end
        S_DONE:  st <= S_DONE;
        default: st <= S_WAIT;
      endcase
    end
  end

  // Management port: low 16 bits only (byte_en_n active low)
  assign wr_en_n   = ~((st == S_CMD) | (st == S_DEV));
  assign byte_en_n = 4'b1100;
  assign dwaddr    = (st == S_DEV) ? DW_DEV_CTL : DW_COMMAND;
  assign di        = (st == S_DEV) ? DEV_CTL    : COMMAND;

endmodule : rc_cfg_mgmt

// -----------------------------------------------------------------------------
// Project:     openPCIE
// Description: NLnet-sponsored open-source implementation
// Version:     1.0
// Date:        Dec 23, 2026
// -----------------------------------------------------------------------------
