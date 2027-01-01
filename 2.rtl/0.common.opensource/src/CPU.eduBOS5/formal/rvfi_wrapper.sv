// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// riscv-formal wrapper for eduBOS5 (run-riscv-formal.sh): the core with free
// memories, as a SoC connects it (the SOC: soc_top.sv).
//  - IMEM: synchronous read; the word changes only if the address changed
//    (with RVC=1 the address is a halfword: imem_addr and imem_half).
//    The 3-state core (EDUBOS5_IMEM_WAIT): imem_rdy free, as a cache that
//    answers late; while it is low the word is any value.
//  - halt: 0, or free with EDUBOS5_HALT; the word may change while halted.
//  - DMEM: free read data; dmem_rdy answers a read request, in its request
//    clock (a memory that is always ready) or any clock after it (load_wait:
//    eduSOC's DMEM), never with no read pending. A store is answered in its
//    request clock; with EDUBOS5_STORE_WAIT, after any number of clocks.
// Plain Verilog with the riscv-formal macros; the core is read by read_slang.
//==========================================================================
module rvfi_wrapper (
    input clock,
    input reset,
    `RVFI_OUTPUTS
);
  (* keep *) `rvformal_rand_reg [31:0] imem_word;  // the RAM contents at the address
  (* keep *) `rvformal_rand_reg [31:0] dmem_rdat;
  (* keep *) `rvformal_rand_reg dmem_ready;
`ifdef EDUBOS5_IMEM_WAIT
  (* keep *) `rvformal_rand_reg imem_ready;  // free: the word is there
`else
  wire imem_ready = 1'b1;
`endif

  (* keep *) wire [29:0] imem_addr;
  (* keep *) wire        imem_half;
  (* keep *) wire [31:0] dmem_addr;
  (* keep *) wire [ 3:0] dmem_we;
  (* keep *) wire [31:0] dmem_wdat;
  (* keep *) wire        dmem_vld;
  (* keep *) wire        dmem_rdy;

  (* keep *) wire        halted;
`ifdef EDUBOS5_HALT
  (* keep *) `rvformal_rand_reg halt;  // free: the core stops and goes on at any time
`else
  wire halt = 1'b0;
`endif

  reg [31:0] imem_rdat;
  reg [29:0] imem_addr_q;
  reg        imem_half_q;
  reg        load_wait;
  reg        imem_free;  // halted since the last read: the word may have been written

  // IMEM: imem_rdat follows the address of the clock before
  always @(posedge clock) begin
    if (!halted) begin  // no read while halted
      imem_rdat   <= imem_word;
      imem_addr_q <= imem_addr;
      imem_half_q <= imem_half;
      imem_free   <= 1'b0;
    end else if (halt) begin
      imem_free <= 1'b1;
    end
  end
  always @* begin
    if (!reset && !imem_free && imem_ready && imem_addr == imem_addr_q &&
        imem_half == imem_half_q)
      assume (imem_word == imem_rdat);
  end

  // DMEM: a read is a request without write strobes, as in the SoC. It is
  // answered in its request clock or later (load_wait: not answered yet)
  wire read_req = dmem_vld && dmem_we == 4'b0000;
  always @(posedge clock) begin
    load_wait <= !reset && read_req && !dmem_ready;
  end
  wire store_req = dmem_vld && dmem_we != 4'b0000;
`ifdef EDUBOS5_STORE_WAIT
  assign dmem_rdy = dmem_ready & (load_wait | read_req | store_req);
`else
  assign dmem_rdy = dmem_ready & (load_wait | read_req) | store_req;
`endif

// Legal, aligned code: eduBOS5 has no illegal-instruction and no misaligned
// trap. EDUBOS5_LEGAL_CODE (LEGAL=1) is both halves below; each half can also
// be set alone (ALIGNED=1, LEGAL_STORES=1), which tells the two causes of a
// failure apart.
`ifdef EDUBOS5_LEGAL_CODE
`define EDUBOS5_ALIGNED
`define EDUBOS5_LEGAL_STORES
`endif
  wire [ 6:0] rvfi_opcode = rvfi_insn[6:0];
  wire [ 1:0] rvfi_size = rvfi_insn[13:12];  // 0: byte, 1: half, 2: word
  wire [31:0] rvfi_ld_addr = rvfi_rs1_rdata + {{20{rvfi_insn[31]}}, rvfi_insn[31:20]};
  wire [31:0] rvfi_st_addr = rvfi_rs1_rdata + {{20{rvfi_insn[31]}}, rvfi_insn[31:25], rvfi_insn[11:7]};
  wire [ 1:0] rvfi_ls_low = rvfi_opcode == 7'b0100011 ? rvfi_st_addr[1:0] : rvfi_ld_addr[1:0];
`ifdef EDUBOS5_ALIGNED
  // Loads and stores hit their natural alignment; branch, JAL and JALR
  // targets are word-aligned.
  always @* begin
    if (!reset && rvfi_valid) begin
      if (rvfi_opcode == 7'b0000011 || rvfi_opcode == 7'b0100011) begin
        assume (rvfi_size == 2'd0 || rvfi_size == 2'd1 && !rvfi_ls_low[0] || rvfi_ls_low == 2'd0);
      end
`ifdef EDUBOS5_RVC
      // RVC=1: targets need only be 2-byte aligned. The compressed loads
      // and stores are word ones at rs1 (or sp) plus a word offset
      if (rvfi_insn[1:0] != 2'b11 && rvfi_insn[14] && !rvfi_insn[13] && !rvfi_insn[0]) begin
        assume (rvfi_rs1_rdata[1:0] == 2'd0);  // C.LW, C.SW, C.LWSP, C.SWSP
      end
`else
      if (rvfi_opcode == 7'b1100011) assume (!rvfi_insn[8]);  // branch offset bit 1
      if (rvfi_opcode == 7'b1101111) assume (!rvfi_insn[21]);  // JAL offset bit 1
      if (rvfi_opcode == 7'b1100111) assume (!rvfi_ld_addr[1]);  // JALR target bit 1
`endif
    end
  end
`endif
`ifdef EDUBOS5_LEGAL_STORES
  // Stores have a legal funct3 (an illegal one makes a bus read, whose
  // dmem_rdy reaches the next load).
  always @* begin
    if (!reset && rvfi_valid && rvfi_opcode == 7'b0100011)
      assume (!rvfi_insn[14] && rvfi_size != 2'd3);  // SB, SH, SW
  end
`endif

// Fairness for the liveness and hang checks (riscv-formal defines
// RISCV_FORMAL_FAIRNESS for those two only): a read is answered the clock
// after it is requested. dmem_ready must also stay low while no read is
// pending, or it keeps load_wait from ever rising and the read is never
// answered.
`ifdef RISCV_FORMAL_FAIRNESS
  always @* begin
`ifdef EDUBOS5_STORE_WAIT
    if (!reset) assume (dmem_ready == (load_wait || store_req));
`else
    if (!reset) assume (dmem_ready == load_wait);
`endif
  end
`ifdef EDUBOS5_HALT
  always @* assume (!halt);  // a halt has no end of its own
`endif
  always @* if (!reset) assume (imem_ready);  // the word comes at once
`endif

// CFU=1 (PLUS_CFU): custom-0 instructions go to a unit, which answers any
// value after any number of clocks: free here. It answers only a request.
// riscv-formal has no spec for custom-0, so its insn checks skip it; the
// rest (reg, pc_fwd, pc_bwd, causal, unique, liveness) see it retire as an
// R-type instruction. Ours: rd gets the answer, pc goes on by 4.
// Without CFU the unit never answers, and custom-0 halts the core.
  (* keep *) wire [74:0] cfu_req;  // vld [74], funct7, funct3, rs1, rs2
  (* keep *) wire [32:0] cfu_rsp;  // rdy [32], dat
`ifdef EDUBOS5_CFU
  (* keep *) `rvformal_rand_reg        cfu_ready;
  (* keep *) `rvformal_rand_reg [31:0] cfu_dat;
  reg  [31:0] cfu_got;  // the last answer
  wire        cfu_vld = cfu_req[74];
  assign cfu_rsp = {cfu_ready & cfu_vld, cfu_dat};
  always @(posedge clock) begin
    if (cfu_ready & cfu_vld) cfu_got <= cfu_dat;
  end
  always @* begin
    if (!reset && rvfi_valid && rvfi_insn[6:0] == 7'b0001011) begin
      assert (rvfi_rd_addr == 5'd0 || rvfi_rd_wdata == cfu_got);
      assert (rvfi_pc_wdata == rvfi_pc_rdata + 32'd4);
      assert (rvfi_mem_rmask == 4'd0 && rvfi_mem_wmask == 4'd0);
    end
  end
`ifdef RISCV_FORMAL_FAIRNESS
  always @* if (!reset) assume (cfu_ready);  // it answers a request at once
`endif
`else
  assign cfu_rsp = 33'd0;
`endif

// NO_SYSTEM=1: IMEM holds only RV32I opcodes eduBOS5 executes (and
// custom-0 with CFU=1). A SYSTEM or an unknown opcode halts the core in
// EXECUTE without rvfi_halt, which liveness and hang report as a hang.
`ifdef EDUBOS5_NO_SYSTEM
  always @* begin
    assume (imem_word[6:0] == 7'b0110011 || imem_word[6:0] == 7'b0010011 ||
            imem_word[6:0] == 7'b1100011 || imem_word[6:0] == 7'b1100111 ||
            imem_word[6:0] == 7'b1101111 || imem_word[6:0] == 7'b0010111 ||
            imem_word[6:0] == 7'b0110111 || imem_word[6:0] == 7'b0000011 ||
            imem_word[6:0] == 7'b0100011 || imem_word[6:0] == 7'b0001111
`ifdef EDUBOS5_CFU
            || imem_word[6:0] == 7'b0001011
`endif
            );
  end
`endif

  edubos5 uut (
      .clk        (clock),
      .arst_n     (!reset),
      .imem_addr  (imem_addr),
      .imem_half  (imem_half),
      .imem_rdat  (imem_rdat),
      .imem_rdy   (imem_ready),
      .imem_vld   (),
      .dmem_addr  (dmem_addr),
      .dmem_we    (dmem_we),
      .dmem_strobe(),
      .dmem_wdat  (dmem_wdat),
      .dmem_rdat  (dmem_rdat),
      .dmem_rdy   (dmem_rdy),
      .dmem_vld   (dmem_vld),
      .halt       (halt),
      .halted     (halted),
      .cfu_req    (cfu_req),
      .cfu_rsp    (cfu_rsp),
      `RVFI_CONN
  );
endmodule

// -----------------------------------------------------------------------------
// Project:     eduBOS5
// Description: RISC-V CPU for teaching and FPGA SoCs
// Version:     1.0
// Date:        Oct 17, 2026
// -----------------------------------------------------------------------------
