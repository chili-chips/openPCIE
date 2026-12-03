// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Formal harness for the eduBOS5 3-stage MCP proof (run-mcp-formal.sh):
// the core with EN_WAIT4REGS=1 and `define EDUBOS5_MCP_FORMAL. Inputs are
// free, after a 2-clock reset. One assumption models a synchronous
// instruction RAM: the read data changes only if the address changed,
// or the agent that halted the core may have written it.
//==========================================================================
module edubos5_mcp_formal
  import edubos5_pkg::*;
#(
    parameter bit EN_WAIT4REGS = 1,  // 0: the 2-stage core (passes too: source side only)
    parameter bit RF_SYNC_READ = 0   // 1: the register file reads on a clock (3-stage)
) (
    input logic      clk,
    input cpu_data_t imem_word,  // the RAM contents at the address, free
    input cpu_data_t dmem_rdat,
    input logic      dmem_rdy,
    input logic      halt        // free: the core stops and goes on at any time
);
  cpu_pc_t         imem_addr;
  cpu_data_t       imem_rdat;
  logic            halted;

  logic      [1:0] rst_cnt = '0;  // reset for the first 2 clocks
  logic            arst_n;
  assign arst_n = rst_cnt[1];
  always_ff @(posedge clk) begin
    if (!arst_n) rst_cnt <= rst_cnt + 2'd1;
  end

  // synchronous read: imem_rdat follows the address of the clock before; no
  // read while halted
  always_ff @(posedge clk) begin
    if (!halted) imem_rdat <= imem_word;
  end
  always @(posedge clk) begin
    // free in reset, up to its last clock (a write there would be read too late)
    if (arst_n && !$past(halt & halted) && imem_addr == $past(imem_addr)) begin
      assume (imem_word == $past(imem_word));
    end
  end

  edubos5 #(
      .EN_WAIT4REGS(EN_WAIT4REGS),
      .EN_COUNTERS (1'b1),          // as the SOC builds it
      .RF_SYNC_READ(RF_SYNC_READ)
  ) u_cpu (
      .clk        (clk),
      .arst_n     (arst_n),
      .imem_addr  (imem_addr),
      .imem_rdat  (imem_rdat),
      .imem_rdy   (1'b1),
      .imem_vld   (),
      .dmem_addr  (),
      .dmem_we    (),
      .dmem_strobe(),
      .dmem_wdat  (),
      .dmem_rdat  (dmem_rdat),
      .dmem_rdy   (dmem_rdy),
      .dmem_vld   (),
      .halt       (halt),
      .halted     (halted)
  );

  // Helper invariants, proven with the rest: with them k-induction closes.
  // Outside the fetch states (0, 5) the fetch address holds. 3-stage: a SYSTEM
  // instruction in the decode register is still the one in EXECUTE (4), also
  // while halted, and loads no more
  always @(posedge clk) begin
    if (arst_n && $past(arst_n) && u_cpu.state != 3'd0 && u_cpu.state != 3'd5) begin
      assert (imem_addr == $past(imem_addr));
    end
    if (arst_n && EN_WAIT4REGS && u_cpu.instr_decode_reg.SYSTEM) begin
      assert (u_cpu.state == 3'd4 && !u_cpu.go2exec && u_cpu.instr_decode.SYSTEM);
    end
  end
endmodule : edubos5_mcp_formal

// -----------------------------------------------------------------------------
// Project:     openPCIE
// Description: NLnet-sponsored open-source implementation
// Version:     1.0
// Date:        Oct 16, 2026
// -----------------------------------------------------------------------------
