// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// halt / halted test of eduBOS5 (run-halt.sh). Two cores run the same random
// programs (RV32IM, rdinstret, loads, stores, jumps, branches), each with its
// own memories. One is halted at random, for random times. The other is the
// reference: its halt stays 0, and the bench stops its clock where it would
// get ahead. Both must retire the same instructions with the same results,
// and leave the same data: nothing lost, nothing run twice.
// While the core is halted, the bench checks that it makes no data access,
// retires nothing and stays halted for as long as halt is high; and it uses
// the memories, as the agent that asked for the halt would:
//  - it fills the code and the data with other words, then puts them back;
//  - it changes the next instruction: both cores must run the new one.
// A halt must be granted within HALT_MAX clocks. Each program ends at an
// ecall, which stops the core (halted) until reset.
//==========================================================================
module tb_halt;
  import edubos5_pkg::*;
  parameter int PLUS_3STG = 0;
  parameter bit STORE_WAIT = 1'b0;    // 1: a bus that holds stores at random
  parameter bit USE_BRAMRF = 1'b0;  // 1: needs PLUS_3STG = 1
  parameter bit USE_MUL17 = 1'b0;
  parameter int N_PROG = 400;         // programs
  parameter int N_RET = 1500;         // instructions per program, at most
  parameter bit WAVES = 1'b0;          // 1: the reference core's RVFI to tb_halt.fst (WaveCrux)
  // 1: the fetched word comes late at random, as a cache miss: the 3-state
  // core waits for it. The 2-state core takes it in one clock
  parameter bit IMEM_WAIT = (PLUS_3STG == 1);

  localparam int CODE = 400;  // program words, below the 2 KB a jalr from x0 reaches
  localparam int DATA = 64;  // data words
  localparam int HALT_MAX = 120;  // a divide, and a store the bus holds

  logic clk = 1'b0;
  logic arst_n = 1'b1;  // falls at 1 ns (the run, below)
  always begin
    #5ns clk = ~clk;
  end

  // Registers may start at random values (SEED in run-halt.sh): vmain.cpp
  // starts with the assertions off, and they go on here, once the reset has
  // acted and the cores have decoded their first instruction (the decode
  // flops have no reset)
  initial begin
    @(posedge arst_n);
    repeat (16) @(posedge clk);
    $asserton;
  end

  // what an instruction did, as RVFI shows it
  typedef struct packed {
    logic [63:0] order;
    logic [31:0] insn, pc, pc_next, rd_wdat, m_addr, m_rdat, m_wdat;
    logic [4:0] rd;
    logic [3:0] m_re, m_we;
  } ret_t;

  // index 0: the reference, 1: the core that is halted
  logic [31:0] code[2][CODE];
  logic [31:0] data[2][DATA];
  ret_t ret[2];
  logic [1:0] ret_vld, halted, dmem_vld;
  logic halt;
  int cnt[2];  // instructions retired
  logic free_run = 1'b0;  // 1: the reference's clock runs always
  logic ref_en = 1'b1;
  logic [1:0] cclk;  // the cores' clocks: the reference's stops where it has caught up

  always @(negedge clk) begin
    ref_en = !arst_n || free_run || cnt[0] < cnt[1];
  end
  assign cclk = {clk, clk & ref_en};

  for (genvar g = 0; g < 2; g++) begin : g_cpu
    cpu_pc_t imem_addr, rd_addr;  // rd_addr: the word in imem_word
    cpu_data_t imem_rdat, imem_word, imem_junk, dmem_wdat, dmem_rdat;
    logic imem_rdy;
    cpu_addr_t dmem_addr;
    we_bs_t dmem_we;
    logic dmem_rdy, ram_ready, load_wait, store_ok;
    logic rvfi_valid;
    ret_t r;

    // IMEM: synchronous read, none while halted; IMEM_WAIT: one read in 4
    // is late, garbage meanwhile. DMEM: as tb_muldiv.sv
    always @(posedge cclk[g]) begin
      if (!halted[g]) begin
        imem_word <= (imem_addr < CODE) ? code[g][imem_addr] : 32'h0000_0073;
        imem_rdy  <= !IMEM_WAIT || ($urandom % 4 != 0);
        imem_junk <= $urandom;
        rd_addr   <= imem_addr;
      end
      dmem_rdat <= data[g][dmem_addr[7:2]];
      ram_ready <= dmem_vld[g];
      load_wait <= dmem_vld[g] & (dmem_we == NOWR) & ~ram_ready;
      store_ok  <= 1'($urandom % 2);
      if (arst_n & dmem_vld[g] & (dmem_we != NOWR) & (store_ok | ~STORE_WAIT)) begin
        for (int i = 0; i < 4; i++) begin
          if (dmem_we[i]) begin
            data[g][dmem_addr[7:2]][8*i+:8] <= dmem_wdat[8*i+:8];
          end
        end
      end
    end
    assign dmem_rdy = (ram_ready & load_wait)
                    | (dmem_vld[g] & (dmem_we != NOWR) & (store_ok | ~STORE_WAIT));
    assign imem_rdat = imem_rdy ? imem_word : imem_junk;

    edubos5 #(
        .PLUS_3STG     (PLUS_3STG),
        .PLUS_COUNTERS (1'b1),
        .PLUS_HW_MUL   (1'b1),
        .USE_MUL17     (USE_MUL17),
        .USE_BRAMRF  (USE_BRAMRF)
    ) uut (
        .clk            (cclk[g]),
        .arst_n,
        .rvfi_valid,
        .rvfi_order     (r.order),
        .rvfi_insn      (r.insn),
        .rvfi_trap      (),
        .rvfi_halt      (),
        .rvfi_intr      (),
        .rvfi_mode      (),
        .rvfi_ixl       (),
        .rvfi_rs1_addr  (),
        .rvfi_rs2_addr  (),
        .rvfi_rs1_rdata (),
        .rvfi_rs2_rdata (),
        .rvfi_rd_addr   (r.rd),
        .rvfi_rd_wdata  (r.rd_wdat),
        .rvfi_pc_rdata  (r.pc),
        .rvfi_pc_wdata  (r.pc_next),
        .rvfi_mem_addr  (r.m_addr),
        .rvfi_mem_rmask (r.m_re),
        .rvfi_mem_wmask (r.m_we),
        .rvfi_mem_rdata (r.m_rdat),
        .rvfi_mem_wdata (r.m_wdat),
        .imem_addr,
        .imem_half (),
        .imem_rdat,
        .imem_rdy,
        .imem_vld       (),
        .dmem_addr,
        .dmem_we,
        .dmem_strobe    (),
        .dmem_wdat,
        .dmem_rdat,
        .dmem_rdy,
        .dmem_vld       (dmem_vld[g]),
        .halt           ((g == 1) & halt),
        .halted         (halted[g])
    );
    assign ret[g]     = r;
    assign ret_vld[g] = rvfi_valid & arst_n;
  end

  //--- random programs ---
  // x31: the data's base (0, stores and loads are at 0..255), never written
  function automatic logic [4:0] reg_d();
    return 5'($urandom % 31);
  endfunction
  function automatic logic [4:0] reg_s();  // few registers: they depend on each other
    return 5'($urandom % 8);
  endfunction

  function automatic logic [31:0] rand_insn(int at);
    logic [4:0] rd, rs1, rs2;
    logic [2:0] f3;
    logic [11:0] i;
    logic [12:0] b;
    logic [20:0] j;
    rd  = ($urandom % 2) ? reg_s() : reg_d();
    rs1 = reg_s();
    rs2 = reg_s();
    f3  = 3'($urandom);
    i   = 12'($urandom);
    unique case ($urandom % 16)
      0, 1, 2: begin  // M, half of them a multiply of few registers: product reuse
        if ($urandom % 2) return {7'd1, 4'd0, rs2[0], 4'd0, rs1[0], 1'b0, f3[1:0], rd, 7'b011_0011};
        return {7'd1, rs2, rs1, f3, rd, 7'b011_0011};
      end
      3, 4: return {((f3 == 0 || f3 == 5) && i[0]) ? 7'h20 : 7'h00, rs2, rs1, f3, rd, 7'b011_0011};
      5, 6, 7: begin  // ALU with an immediate
        if (f3 == 1) i[11:5] = '0;
        if (f3 == 5) i[11:5] = i[5] ? 7'h20 : 7'h00;
        return {i, rs1, f3, rd, 7'b001_0011};
      end
      8: return {20'($urandom), rd, i[0] ? 7'b011_0111 : 7'b001_0111};  // lui, auipc
      9, 10: begin  // loads
        f3 = (f3 == 3 || f3 > 5) ? 3'd2 : f3;
        i  = {4'd0, i[7:0]} & ((f3[1:0] == 2) ? 12'hFFC : (f3[1:0] == 1) ? 12'hFFE : 12'hFFF);
        return {i, 5'd31, f3, rd, 7'b000_0011};
      end
      11, 12: begin  // stores
        f3 = 3'($urandom % 3);
        i  = {4'd0, i[7:0]} & ((f3 == 2) ? 12'hFFC : (f3 == 1) ? 12'hFFE : 12'hFFF);
        return {i[11:5], rs2, 5'd31, f3, i[4:0], 7'b010_0011};
      end
      13: begin  // branches, up to 8 words back or ahead
        f3 = (f3 == 2 || f3 == 3) ? 3'd0 : f3;
        b  = 13'(4 * (int'($urandom % 17) - 8));
        if (at + 8 >= CODE || at < 8 || b == 0) b = 13'd4;
        return {b[12], b[10:5], rs2, rs1, f3, b[4:1], b[11], 7'b110_0011};
      end
      14: begin
        if (i[0]) begin  // jalr, anywhere
          return {12'(4 * ($urandom % CODE)), 5'd0, 3'd0, rd, 7'b110_0111};
        end
        j = 21'(4 * (int'($urandom % CODE) - at));  // jal
        if (j == 0) j = 21'd4;
        return {j[20], j[10:1], j[11], j[19:12], rd, 7'b110_1111};
      end
      default: begin
        if ($urandom % 40 == 0) return 32'h0000_0073;  // ecall: the core stops
        if (i[0]) return 32'h0000_000F;  // fence
        return {12'hC02, 5'd0, 3'd2, rd, 7'b111_0011};  // rdinstret
      end
    endcase
  endfunction

  //--- checks ---
  int errors = 0, n_halts = 0, n_patch = 0, n_ret = 0, wait_max = 0;
  ret_t exp[$], act[$];  // retired, not yet compared

  function automatic void fail(string s);
    if (errors < 5) $display("FAIL: %s (t=%0t)", s, $time);
    errors++;
  endfunction

  always @(posedge clk) begin
    if (!arst_n) begin
      exp.delete();
      act.delete();
      cnt = '{0, 0};
    end
    else begin
      if (ret_vld[0] & ref_en) begin
        exp.push_back(ret[0]);
        cnt[0]++;
      end
      if (ret_vld[1]) begin
        act.push_back(ret[1]);
        cnt[1]++;
      end
      if (halted[1] & (ret_vld[1] | dmem_vld[1])) fail("the core runs while halted");
      while (exp.size() > 0 && act.size() > 0) begin
        if (exp[0] !== act[0]) begin
          fail($sformatf("order %0d pc %h insn %h rd %h, expected order %0d pc %h insn %h rd %h",
                         act[0].order, act[0].pc, act[0].insn, act[0].rd_wdat, exp[0].order,
                         exp[0].pc, exp[0].insn, exp[0].rd_wdat));
        end
        void'(exp.pop_front());
        void'(act.pop_front());
        n_ret++;
      end
    end
  end

  // stopped by a SYSTEM instruction, not by halt
  function automatic bit at_ecall();
    return halted[1] && g_cpu[1].uut.state == 3'd4;
  endfunction

  // Another next instruction, for both: w. The reference has read it already,
  // in the clock its last instruction retired, if that was no 3-state jump
  task automatic patch(logic [31:0] w);
    int at, n;
    n = 0;
    while (cnt[0] != cnt[1] && n < 1000) begin
      @(negedge clk);
      n++;
    end
    at = int'(g_cpu[1].uut.pc);
    if (cnt[0] != cnt[1] || g_cpu[0].uut.pc != g_cpu[1].uut.pc) fail("the cores differ in pc");
    if (at < CODE) begin
      code[0][at] = w;
      code[1][at] = w;
      if (g_cpu[0].rd_addr == cpu_pc_t'(at)) g_cpu[0].imem_word = w;
      n_patch++;
    end
  endtask

  //--- the run ---
  logic [31:0] save_c[CODE], save_d[DATA];
  int waited, n0;
  initial begin
    // the first reset falls at 1 ns, not at time 0: with random start values
    // (SEED) an asynchronous reset needs an edge before the first clock
    #1ns;
    for (int p = 0; p < N_PROG; p++) begin
      halt     = 1'b0;
      free_run <= 1'b0;
      arst_n   <= 1'b0;
      for (int i = 0; i < CODE; i++) begin
        code[0][i] = (i == 0) ? 32'h0000_0F93  // li x31, 0
                   : (i < 8) ? {12'(4 * i), 5'd31, 3'd2, 5'(i), 7'b000_0011}  // lw xi
                   : rand_insn(i);
        code[1][i] = code[0][i];
      end
      for (int i = 0; i < DATA; i++) begin
        data[0][i] = $urandom;
        data[1][i] = data[0][i];
      end
      repeat (3) @(negedge clk);
      arst_n <= 1'b1;

      while (!at_ecall()) begin
        repeat ($urandom % (($urandom % 4 == 0) ? 60 : 6)) @(negedge clk);
        halt   = 1'b1;
        waited = 0;
        n0     = cnt[1];
        while (!halted[1] && waited <= HALT_MAX) begin
          @(negedge clk);
          waited++;
        end
        if (!halted[1]) begin
          fail("not halted in time");
          break;
        end
        if (cnt[1] > n0 + 1) fail("more than one instruction retired after halt");
        wait_max = (waited > wait_max) ? waited : wait_max;
        n_halts++;
        // use the memories, then put them back
        save_c = code[1];
        save_d = data[1];
        for (int i = 0; i < CODE; i++) code[1][i] = $urandom;
        for (int i = 0; i < DATA; i++) data[1][i] = $urandom;
        repeat ($urandom % 12) begin
          @(negedge clk);
          if (!halted[1]) fail("halted dropped before halt");
        end
        code[1] = save_c;
        data[1] = save_d;
        if (!at_ecall()) begin
          if (cnt[1] >= N_RET) patch(32'h0000_0073);  // the end
          else if ($urandom % 4 == 0) patch(rand_insn(int'(g_cpu[1].uut.pc)));
        end
        halt = 1'b0;
      end

      // the ecall: the reference gets there too, with the same data
      free_run <= 1'b1;
      repeat (2000) @(negedge clk);
      if (halted != 2'b11) fail("the ecall did not stop both cores");
      if (g_cpu[0].uut.pc != g_cpu[1].uut.pc) fail("stopped at different instructions");
      if (cnt[0] != cnt[1] || exp.size() != 0 || act.size() != 0) fail("instructions lost");
      for (int i = 0; i < DATA; i++) begin
        if (data[0][i] !== data[1][i]) fail("the data memories differ");
      end
    end
    $display("%s: %0d programs, %0d instructions, %0d halts, %0d clocks to halted at most",
             errors ? "FAIL" : "PASS", N_PROG, n_ret, n_halts, wait_max);
    $display("%s: %0d next instructions changed while halted, %0d errors", errors ? "FAIL" : "PASS",
             n_patch, errors);
    $finish;
  end

  // WaveCrux (WAVES=1): the reference core's retired instructions under the
  // riscv-formal RVFI names, which WaveCrux binds by name
  // (../wavecrux/soc_cpu_view.sv)
  if (WAVES) begin : g_waves
    soc_cpu_view cpu_view (
        .clk       (cclk[0]),
        .valid     (ret_vld[0]),
        .order     (ret[0].order),
        .insn      (ret[0].insn),
        .trap      (g_cpu[0].uut.rvfi_trap),
        .halt      (g_cpu[0].uut.rvfi_halt),
        .intr      (g_cpu[0].uut.rvfi_intr),
        .rs1_addr  (g_cpu[0].uut.rvfi_rs1_addr),
        .rs2_addr  (g_cpu[0].uut.rvfi_rs2_addr),
        .rs1_rdata (g_cpu[0].uut.rvfi_rs1_rdata),
        .rs2_rdata (g_cpu[0].uut.rvfi_rs2_rdata),
        .rd_addr   (ret[0].rd),
        .rd_wdata  (ret[0].rd_wdat),
        .pc_rdata  (ret[0].pc),
        .pc_wdata  (ret[0].pc_next),
        .mem_addr  (ret[0].m_addr),
        .mem_rmask (ret[0].m_re),
        .mem_wmask (ret[0].m_we),
        .mem_rdata (ret[0].m_rdat),
        .mem_wdata (ret[0].m_wdat)
    );
    initial begin
      $dumpfile("tb_halt.fst");
      $dumpvars(0, cpu_view);
    end
  end
endmodule : tb_halt

// -----------------------------------------------------------------------------
// Project:     eduBOS5
// Description: RISC-V CPU for teaching and FPGA SoCs
// Version:     1.0
// Date:        Dec 2, 2026
// -----------------------------------------------------------------------------
