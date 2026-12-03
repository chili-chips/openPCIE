# eduBOS5

<div align="center">
  <a href="https://github.com/tarik-ibrahimovic/eduBOS5"><img alt="eduBOS5 logo" width="25%" src="../../../../0.doc/artwork/eduBOS5.logo.png"></a>
</div>

[eduBOS5](https://github.com/tarik-ibrahimovic/eduBOS5) is Chili.CHIPS' compact RV32I RISC-V core, open source under BSD-3-Clause. The openPCIE SOC runs eduBOS5 (default) or PicoRV32:

| | eduBOS5 (default) | PicoRV32 |
|---|---|---|
| openXC7 build | `make` | `make CPU=picorv32` → `build_artifacts/work/*.picorv32/` |
| co-simulation | `make run` | `make CORE=picorv32 run` |
| ISS timing model | `make CPU=iss run` | `make CPU=iss CORE=picorv32 run` |
| lint, LEQ | `bash run-lint.sh` | `CPU=picorv32 bash run-lint.sh` |
| riscv-formal | `bash formal/run-riscv-formal.sh` ([below](#riscv-formal-every-instruction-against-the-isa)) | in riscv-formal itself: `cores/picorv32` |
| x0 = 0, FPGA (default) | `TARGET_IS_ASIC=0`: register file RAM starts at 0 | `TARGET_IS_ASIC=0`: register file RAM starts at 0 |
| x0 = 0, ASIC | `TARGET_IS_ASIC=1`: read mux | `TARGET_IS_ASIC=1`: read mux |
| store on a bus that can make it wait | `STORE_WAITS_RDY=1`: the store holds its request until `dmem_rdy`, stalling the core; 0 cycles more when `dmem_rdy` comes in the request cycle | waits on `mem_ready` always |
| counters (Zicntr) | `EN_COUNTERS=1`: `rdcycle`, `rdtime` (= cycle), `rdinstret` and the `h` halves, 64-bit (`csrrs`/`csrrc` with `x0`, or `csrrsi`/`csrrci` with 0); any other CSR access halts; no extra cycle. 0 (default): none, no logic. The SOC sets 1 (`make COUNTERS=0` for none) | `ENABLE_COUNTERS`: the same, set by the SOC alike |
| multiply, divide (RV32M) | `USE_HW_MUL=1`: all 8 M instructions, each in a fixed count of clocks, whatever its operands; `USE_DSP48E1=1` multiplies in one DSP48E1 primitive (Xilinx 7-series); `MUL_33X33=1` in one 33x33 multiply, 3 clocks fewer (Gowin). 0 (default): RV32I, no logic. The SOC sets both to 1 (`make MUL=0`: 0; [RV32M](#rv32m-multiply-and-divide-use_hw_mul)) | `ENABLE_MUL`, `ENABLE_DIV`: the SOC sets both to 1 (`make MUL=0`: 0) |
| stopped from outside | `halt` (request) and `halted` (grant), between two instructions ([below](#stopping-the-cpu-halt-halted)). The SOC ties `halt` low | none |
| register file in block RAM | `RF_SYNC_READ=1`, 3-stage only: for an FPGA with no LUT RAM, e.g. GateMate ([below](#register-file-in-block-ram-rf_sync_read)). SOC: `` `define SOC_EDUBOS5_RF_SYNC `` | LUT RAM or flip-flops |

x0 is never written, so it must read 0 from the start: an FPGA RAM has a power-up value (its INIT), an ASIC does not, hence the mux.

`soc_top.sv` connects eduBOS5 to the dual-port SOC RAM, no instruction/data mux: fetch on port B (read-only), loads and stores on port A, through the SOC memory bus shared with the CSR. PicoRV32 has one bus for both, on port A.

| File | |
|---|---|
| `edubos5.sv` | the core: control FSM, decode, load/store; multiply and divide (`USE_HW_MUL`) |
| `edubos5_alu.sv` | ALU, registered output |
| `edubos5_rf.sv` | register file: 2 read ports, asynchronous (LUT RAM) or registered (block RAM, `RF_SYNC_READ`), 1 synchronous write port |
| `edubos5_pkg.sv` | common types and opcodes |
| [`formal/`](formal) | the multicycle proof ([formal proving](#getting-started-with-formal-proving-a-worked-example)) and [riscv-formal](#riscv-formal-every-instruction-against-the-isa): harnesses and scripts |
| [`wavecrux/`](wavecrux) | the CPU's RVFI view and its pictures ([WaveCrux](#watching-the-cpu-in-wavecrux)) |
| [`sim/`](sim) | the core before reset acts, in Icarus and Verilator ([below](#a-retirement-before-reset-seen-only-in-simulation)); the RV32M test ([below](#rv32m-multiply-and-divide-use_hw_mul)); the [halt test](#stopping-the-cpu-halt-halted) |

Cycles per instruction (`EN_WAIT4REGS` selects the pipeline):

| | 2-stage (`EN_WAIT4REGS=0`, default) | 3-stage (`EN_WAIT4REGS=1`) |
|---|---|---|
| ALU, store, branch not taken | 2 | 3 |
| `jal`, `jalr`, branch taken | 2 | 4 |
| load, eduBOS5 own: memory `ready` with `valid` | 4 | 5 |
| load in the openPCIE SOC: RAM/CSR `ready` 1 cycle after `valid` | 5 | 6 |
| `mul`, `mulh`, `mulhsu`, `mulhu` (`USE_HW_MUL=1`) | 8 | 9 |
| the same, `MUL_33X33=1` | 5 | 6 |
| the same, reusing the last product ([below](#rv32m-multiply-and-divide-use_hw_mul)) | 3 | 4 |
| `div`, `divu`, `rem`, `remu` (`USE_HW_MUL=1`) | 36 | 37 |

The 3-stage is built for Fmax: `FETCH_INSTR` fetches `pc + 1`, so the RAM address never waits for the ALU, and a jump refetches from its target (`FETCH_TARGET`, 1 cycle); the ALU registers the shift result, like add and sub. The 2-stage has neither.

Both take the `jal`/`jalr` return address from a register (`link_pc`, 30 flops), not from `pc + 4` in the write clock: no adder before the register file write, no extra clock. A Gowin GW2A design at 108 MHz needed it.

eduBOS5 registers `dmem_vld`, so a load requests in `WAIT_DATA`; the SOC adds one `WAIT_DATA` cycle (SOC figures measured on the RTL). Stores do not wait (`STORE_WAITS_RDY=0`: default, and the openPCIE SOC). With `STORE_WAITS_RDY=1`, each clock without `dmem_rdy` adds one.

The rv32 ISS models both (`-V EDUBOS5STG2`, `-V EDUBOS5STG3`, see [5.sim](../../../../5.sim/README.md)).

## Stopping the CPU: `halt`, `halted`

`halt` is a level request from any agent that needs the CPU's memories for itself, such as a debug port that loads code, or an accelerator. The core finishes its instruction, a waiting load or store included, and stops for as long as `halt` is high. `halted` is the grant: no fetch and no data access, until `halt` drops or the core is reset. The core then fetches the next instruction anew, so it sees what was written. One instruction at most retires once `halt` is high.

- **The fetch port must not read while `halted` is high:** its read enable is `~halted` (`imem_vld` does not show a halt). After a `SYSTEM` instruction the core still decodes the fetched word, and a new one would set it going.
- **Finish the last write before `halt` drops.** `halted` drops in the same clock as `halt`, and in that clock the port reads the next instruction.
- **A write during reset** must end a clock before the reset does: the core reads word 0 in the last clock of the reset.
- **Drive `halt` from a flop:** it goes combinationally to `halted`.
- **One requester.** Several need an arbiter with a grant for each. With an OR of the requests alone, a second one would see the first one's `halted` and go at once.
- No limit on how long `halt` stays high. The cycle counter (`rdcycle`, `rdtime`) runs on.
- `halted` is also high after a `SYSTEM` instruction (other than a counter read) or an unknown opcode, until reset.
- Not used: tie `halt` to 0 and leave `halted` open. The core is then the one without them (below).

The openPCIE SOC does that: only the CPU writes its RAM, so nothing has to stop it.

| Check (2026-12-02) | Result |
|---|---|
| [`sim/run-halt.sh`](sim/run-halt.sh): 400 random RV32IM programs per configuration, halted at random, against a core that never is; the bench overwrites the memories while the core is stopped, and changes its next instruction; both pipelines, `RF_SYNC_READ`, `STORE_WAITS_RDY` and `MUL_33X33` 0 and 1 | 0 errors, 12 configurations. With five deliberate faults in the core, it fails |
| riscv-formal, `HALT=1 LEGAL=1` (`halt` free, the code may change while halted) | 44 pass, both pipelines, also with `STORE_WAIT=1`, `DEPTH=24`, and `RF_SYNC=1` (3-stage); 52 with `MUL=1 COUNTERS=1`; 48 with `EXTRA=1 NO_SYSTEM=1` |
| `run-mcp-formal.sh`, 3-stage, `halt` free; also that `halted` stays as long as `halt` does | proven, also with `RF_SYNC=1` |
| `halt` = 0 against the core before it, from reset, any inputs: all outputs and register file writes | proven with a miter of the two cores (ABC `scorr`): both pipelines, with and without RV32M, counters, `STORE_WAITS_RDY` and `RF_SYNC_READ`. `run-leq.sh`, the whole design: PASS, both pipelines (the old core given the new `NC_decode_reg` line: that no-connect net lost a bit) |

## Validation tools

| Tool | Version | Checks | Where |
|---|---|---|---|
| Vivado simulator (`xsim`) | 2026.1 | co-simulation with the firmware; the SVA multicycle check (dynamic) | [5.sim](../../../../5.sim/README.md), `` `define EDUBOS5_MCP_CHECK `` |
| rv32 ISS | 1.3.3, modified | instruction-level model, cycle-exact against the RTL | [5.sim](../../../../5.sim/README.md), `make CPU=iss` |
| Verilator | 5.052 | lint; accepts the SVA too (`--assert`); 2-state power-up; RV32M and halt tests (5.055) | `run-lint.sh`, [`sim/run-power-up.sh`](sim/run-power-up.sh), [`sim/run-muldiv.sh`](sim/run-muldiv.sh), [`sim/run-halt.sh`](sim/run-halt.sh) |
| Icarus Verilog + sv2v | 13.0, v0.0.13 | 4-state power-up; RV32M test, also with the DSP48E1 primitive (14.0) | [`sim/run-power-up.sh`](sim/run-power-up.sh), [`sim/run-muldiv.sh`](sim/run-muldiv.sh) |
| Verible | v0.0-4302-gc6b29d62 | style lint, format | `run-lint.sh`, `run-format.sh` |
| Yosys + slang (`read_slang`), openXC7 v1.0.0 | 0.69 | lint; equivalence (LEQ): an RTL change keeps behaviour | `run-lint.sh`, `run-leq.sh` |
| Yosys `sat` (k-induction) | 0.71+134 | the static multicycle proof, unbounded | [`formal/run-mcp-formal.sh`](formal/run-mcp-formal.sh) |
| ABC `bmc3`, `pdr` (`yosys-abc`) | 1.01, in Yosys 0.69 | the miter; bounded runs | [`formal/run-mcp-formal.sh`](formal/run-mcp-formal.sh) |
| Vivado | 2026.1 | timing with the multicycle constraint; Fmax, area | [`edubos5.3STG-ONLY.mcp.tcl`](edubos5.3STG-ONLY.mcp.tcl) |
| openXC7 (nextpnr) | v1.0.0 | Fmax, area | [4.build/hw_build.openXC7](../../../../4.build/hw_build.openXC7/README.md) |
| WaveCrux | 1.0.1 | retired instructions, decoded and cross-checked (RVFI) | [Watching the CPU in WaveCrux](#watching-the-cpu-in-wavecrux) |
| EBMC | 6.2 | declarative SVA; cannot read eduBOS5 yet: it rejects an enum assignment in `edubos5_pkg.sv` ([#10](https://github.com/chili-chips/openPCIE/issues/10), gotcha 6) | tried |
| SymbiYosys (`sby`) + ABC `bmc3` | v0.69 | riscv-formal: RV32I against the ISA, bounded | [`formal/run-riscv-formal.sh`](formal/run-riscv-formal.sh) |
| Z3 | 5.3.1, pip `z3-solver` | replays a riscv-formal failure into a VCD | [`formal/run-riscv-formal.sh`](formal/run-riscv-formal.sh) |

The scripts named `run-*.sh` are in [4.build/hw_build.openXC7](../../../../4.build/hw_build.openXC7). Board tests are still to come.

## CPU options compared: the SOC only

**Scope:** `soc_top`: the CPU, the 8 KB RAM and the 10-register CSR (read data registered, `soc_csr.sv`). Built 2026-10-25 in the x4 Gen2 design, where the SOC runs on the 250 MHz `user_clk`: same RTL and firmware, CPU picked with `CPU=` ([openXC7](../../../../4.build/hw_build.openXC7/README.md#cpu-options-compared)) or `::cpu` (Vivado). The 3-stage includes its jump refetch and registered shift (October 2026). The entire design, openXC7 against Vivado: [openXC7 README](../../../../4.build/hw_build.openXC7/README.md#openxc7-compared-with-vivado-the-entire-design).

| | PicoRV32 | eduBOS5 2-stage | eduBOS5 3-stage |
|---|---|---|---|
| IPC on this firmware | 0.172 (1x) | **0.345 (2.0x)** | 0.251 (1.5x) |
| Fmax, Vivado 2026.1 estimate | 246 MHz | 203 MHz | **284 MHz** |
| MIPS = IPC × Vivado Fmax | 42 | 70 | **71** |
| Vivado critical path | RAM -> `reg_out` (3 levels) | RAM -> register file -> ALU adder (10) | load data -> register-file write (5) |
| Fmax, openXC7 v1.0.0, target 250 MHz | 173 MHz | 157 MHz | 181 MHz, without its multicycle paths |
| **Resource&nbsp;utilization:&nbsp;CPU&nbsp;LUT&nbsp;(incl.&nbsp;LUT-RAM)&nbsp;/&nbsp;FF**<br>&nbsp;&nbsp;&nbsp;&nbsp;Vivado 2026.1<br>&nbsp;&nbsp;&nbsp;&nbsp;openXC7 v1.0.0 | <br>913 / 416<br>958 / 430 | <br>791 / 456<br>833 / 464 | <br>791 / 447<br>757 / 462 |
| SOC LUT (incl. LUT-RAM) / FF, Vivado | 1199 / 746 | 1042 / 787 | 1043 / 778 |
| BRAM / DSP48 | 2 / 0 | 2 / 0 | 2 / 0 |
| Co-simulation result at, x1, 62.5 MHz | 667.2 µs | **390.2 µs** | 481.2 µs |

- **The 3-stage now trades IPC for clock, and breaks even.** 1.40x the 2-stage's Fmax against 0.73x its IPC: 71 against 70 MIPS. It is the only core here that closes timing at x4 Gen2's 250 MHz. Where the clock is free, the 2-stage does the same work with fewer cycles and less latency.
- **IPC:** retired instructions (RVFI) per `user_clk` cycle, from SOC reset release to the firmware result: `make run CORE=... USRSIMOPTS="--define SOC_IPC"` ([5.sim](../../../../5.sim/README.md)). The firmware polls the PCIE stack, so each core retires a different count (6367, 6783, 6368). The 3-stage pays 1 more cycle per instruction, 2 more per jump or taken branch.
- **Vivado Fmax:** the full design at x4 Gen2, `user_clk` over-constrained by 0.8 ns of setup uncertainty (3.2 ns), so that no core meets its target and Vivado keeps optimising. Fmax = 1 / (3.2 ns - WNS). The 3-stage uses [`edubos5.3STG-ONLY.mcp.tcl`](edubos5.3STG-ONLY.mcp.tcl). Area: `report_utilization -hierarchical`.
- **openXC7 Fmax:** nextpnr's report at the 250 MHz target (`make GEN=2 CPU=...`). It cannot apply the multicycle paths (nextpnr#182), so it times the 3-stage's 2-cycle paths as 1-cycle. It varies between builds by 10-20 MHz.
- **Yosys area:** `synth_xilinx -flatten` of the sv2v-converted design, the CPU kept as its own hierarchy. sv2v inlines the SOC, so it has no SOC row.
- PicoRV32 with `BARREL_SHIFTER=0`, `ENABLE_COUNTERS=0`, and eduBOS5 with `EN_COUNTERS=0`: measured before the counters, as the SOC built them then (now `make COUNTERS=0`). The default build (`COUNTERS=1`) adds the counters to both, and its firmware times the waits with them.
- Co-simulation: the same firmware ([5.sim](../../../../5.sim/README.md#what-they-cost)). The result time includes the PCIE link-up, so it improves less than IPC.
- The data bus is lightly loaded: RAM and CSR only, no interconnect mux. A larger SOC lengthens the CPU's external paths. The RAM is comparatively large (8 KB, 2 RAMB36), and eduBOS5's critical paths start or end at it.

### Experiment: CSR read without its output register

Does the CSR's output register favour one CPU? By default the CSR registers its read data and ready, so every CSR access takes 1 cycle more. `` `define SOC_CSR_RD_COMB `` (`soc_csr.sv`, `RD_FLOP=0`) answers straight from the read mux (9 inputs then; 10 since `status.result`), in the request cycle. Built 2026-10-16, before the user-clock fix, CPU clock constrained to 220 MHz.

| Flop (default) / comb | PicoRV32 | eduBOS5 2-stage |
|---|---|---|
| Fmax, openXC7 v1.0.0 | 151.9 / 165.4 MHz | 138.6 / 149.0 MHz |
| Fmax, Vivado 2026.1 estimate | **238.0 / 231.0 MHz** | 205.7 / 197.2 MHz |
| Vivado critical path, comb | `mem_addr` -> CSR read mux -> instruction decode | RAM -> ALU, as with the flop |
| SOC LUT / FF, Vivado | 1038 / 714, 1061 / 681 | 975 / 755, 990 / 722 |
| Co-simulation result at | 667.2 / 664.4 µs | 389.5 / 386.7 µs |

- **The critical path tells, not the Fmax figure.** Without the flop, PicoRV32's worst path runs through the read mux: it decodes the read data in the same cycle, and the flop kept that path off. eduBOS5 registers the read data first; its worst path stays RAM -> ALU.
- **The figures alone are noise.** Both PicoRV32 runs met 220 MHz, so Vivado stopped optimising: lower bounds, and the 7 MHz gap proves nothing. eduBOS5's 8.5 MHz drop is on a path the change did not touch: place-and-route variation. The openXC7 rise on both is within nextpnr's build-to-build wobble.
- **9 registers (10 now) model peripherals well:** each stands in for a peripheral on the bus, typically flopped at its output, as here.
- The comb read saves 33 FF (the 32-bit read data and ready) and costs up to 23 LUT.
- Both pass the co-simulation, under 1% sooner: the PCIE link sets the pace, not the CSR accesses.
- Same setup as the table above. The default stays the flop.

## RV32M: multiply and divide (`USE_HW_MUL`)

`USE_HW_MUL=1` adds the M extension: `mul`, `mulh`, `mulhsu`, `mulhu`, `div`, `divu`, `rem`, `remu`. Build the firmware with `-march=rv32im` (and `-mabi=ilp32`); with `USE_HW_MUL=0` keep `-march=rv32i`.

**Constant time.** Each M instruction takes the same clocks for any operands, so a multiply or divide leaks no secret through timing. On RV32I, libgcc's shift-and-add loops do (X25519, Poly1305). The instruction stays in `EXECUTE` for a fixed count, then retires in `FETCH_INSTR` like an ALU one. Only a store the bus holds (`STORE_WAITS_RDY=1`) adds clocks, as for any instruction.

| Clocks per instruction | 2-stage | 3-stage |
|---|---|---|
| `mul`, `mulh`, `mulhsu`, `mulhu` | 8 | 9 |
| the same, `MUL_33X33=1` | 5 | 6 |
| the same, reusing the last product | 3 | 4 |
| `div`, `divu`, `rem`, `remu` | 36 | 37 |

**Product reuse (mul/mulh fusion).** gcc builds a 32x32->64 multiply as `mul lo, a, b` and `mulh hi, a, b`. Both need the same 64-bit product, so the multiplier keeps it: a multiply with the same `rs1` and `rs2` register numbers as the last full one, neither register written since, takes 3 clocks (3-stage 4), not 8. `mul` and `mulh` both form the signed x signed product (the low word is the same for any signedness), `mulhsu` and `mulhu` their own; a high word reuses only a product of its own kind, a `mul` any. The match is on register numbers and on writes to them, never on values: the clocks depend on the code, not on the data, so constant-time code stays constant time. The cost: 24 flip-flops (the kept product's 2 register numbers, kind and valid bit, the instruction's own 2 register numbers and match bit) and four 5-bit compares. X25519 (wireguard-fpga `x25519.c`, gcc `-Os`): 6.1% fewer clocks.

**Multiply: one DSP48E1, 4 partial products.** One signed 33x33 multiply covers all four: each operand is sign- or zero-extended by `funct3`. Split into 17-bit halves (low unsigned, high signed), the 4 partial products go through one DSP48E1 (25x18), one per clock, and its post-adder sums them: `p1 = al*bl`, `p2 = (p1 >>> 17) + al*bh`, `p3 = p2 + ah*bl`, `p4 = (p3 >>> 17) + ah*bh`. The adder's Z input is 0, P or P >>> 17 (OPMODE Z = `000`, `010`, `110`; ALUMODE `0000`), so the sum needs no fabric adder. The low 17 bits of `p1` and `p3` are kept as they shift out; the product is `{p4[29:0], p3[16:0], p1[16:0]}`. All DSP registers are used: A, B, M, OPMODE and P. Clocks: 1 to load `rs1_reg`/`rs2_reg`, 4 to issue, 2 more for the M and P registers, 1 to retire.

**Divide: restoring, 32 steps.** One quotient bit per clock on the magnitudes, always 32 steps, then the signs. The ISA's corner cases need no special path: divide by 0 gives quotient all ones and remainder the dividend; `INT_MIN / -1` gives `INT_MIN`, remainder 0.

`USE_DSP48E1=1` instantiates the primitive. `USE_DSP48E1=0` (default) is the same registers in plain RTL, for simulation, lint, formal and other FPGAs; neither tool infers the shifted-P accumulation from it. Yosys packs only the M register into the DSP48E1, Vivado the A, B and product registers (the product as P), and both build the accumulator in fabric (Vivado: +48 LUT, +50 FF). On Xilinx, set 1.

**`MUL_33X33=1`: the whole product in one multiply**, for a DSP that takes 33x33 in one primitive (Gowin MULT36X36). Plain RTL in the DSP template: operand, product and output registers, one clock enable, no reset. Clocks: 1 to load `rs1_reg`/`rs2_reg`, 3 in the multiplier, 1 to retire: 5, not 8. It overrides `USE_DSP48E1`. A Gowin GW2A design at 108 MHz uses it. On Xilinx keep 0 (default): a 33x33 multiply takes several DSP48E1.

Cost and Fmax, the CPU alone (out of context, xc7a200t-2; LUT/FF after synthesis, Fmax after routing at a 4 ns target, 2026-11-23, before product reuse):

| | 2-stage | 3-stage |
|---|---|---|
| LUT / FF / DSP48E1, Vivado 2026.2, `USE_HW_MUL=0` | 748 / 468 / 0 | 710 / 459 / 0 |
| LUT / FF / DSP48E1, Vivado 2026.2, `USE_HW_MUL=1 USE_DSP48E1=1` | 1235 / 607 / 1 | 1096 / 600 / 1 |
| Fmax, Vivado, `USE_HW_MUL=0` / `1` | 232 / 213 MHz | 248 / 233 MHz |
| LUT (+ RAM32M) / FF / DSP48E1, Yosys 0.70 `synth_xilinx`, `USE_HW_MUL=0` | 785 (+12) / 464 / 0 | 800 (+12) / 462 / 0 |
| the same, `USE_HW_MUL=1 USE_DSP48E1=1` | 1106 (+12) / 603 / 1 | 1096 (+12) / 601 / 1 |

- **The DSP48E1:** Vivado and Yosys both keep AREG, BREG, MREG, PREG, OPMODEREG = 1. Its paths have slack to spare: DSP P -> register file 3.1 ns, operand mux -> DSP B 3.0 ns. Far above 80 MHz.
- **The critical path stays the core's own:** ALU shifter -> register-file write. The M result is one more input on its mux.
- **Most of the LUTs are the divider:** a 34-bit subtractor, and negations for the signs.

Checks:

| Check | Result |
|---|---|
| [`sim/run-muldiv.sh`](sim/run-muldiv.sh): 8 instructions on 16x16 corner pairs (0, ±1, ±2, `INT_MIN`, `INT_MAX`, ...) and 20,000 random pairs, against a reference; both pipelines, `STORE_WAITS_RDY` 0 and 1, Verilator | 0 errors; with `STORE_WAITS_RDY=0`, every M instruction takes exactly 8 or 36 (3-stage 9 or 37) clocks |
| the same, Icarus, 500 random pairs, the RTL multiplier and the DSP48E1 primitive (AMD's `unisims/DSP48E1.v`) | 0 errors, same clocks |
| product reuse, in the same runs: per vector, 10 more multiplies that must reuse (`mul` after `mulh`, after another kind, `rd = x0`) or must not (other kind, `rd = rs1`, `addi` or `lw` to `rs2`), against the reference | 0 errors; each takes exactly the hit (3) or the miss (8) clocks (3-stage 4 or 9) |
| riscv-formal, `MUL=1 LEGAL=1`, all checks, bound 16, with product reuse (2026-11-24) | 52 pass, both pipelines |
| `run-mcp-formal.sh`, 3-stage, with product reuse (2026-11-24) | proved (785 s) |
| riscv-formal, `MUL=1 LEGAL=1 DEPTH=44`, the 8 M `insn` checks | 8 pass, both pipelines (2 to 17 s each) |
| riscv-formal, `LEGAL=1`, `USE_HW_MUL=0` | 44 pass, both pipelines, as before |
| `run-leq.sh`, `USE_HW_MUL=0` against the RTL before it | PASS, both pipelines: 79,377 (3-stage 79,341) `$equiv` cells proven, the whole design |
| `MUL_33X33=1` (2026-12-02): `sim/run-muldiv.sh`; riscv-formal, `MUL=1 MUL33=1 LEGAL=1`, and the 8 M `insn` checks with `DEPTH=44` | 0 errors, a multiply in exactly 5 (3-stage 6) clocks; 52 and 8 pass, both pipelines |
| `run-leq.sh`, `MUL_33X33=0` against the RTL before it (2026-12-02) | PASS, both pipelines |

riscv-formal runs with `RISCV_FORMAL_ALTOPS`: for M, the core returns riscv-formal's stand-in results (sum or difference XOR a constant). So it checks decode, operands, timing, write-back and the PC, not the arithmetic: a SAT solver cannot prove a 32-bit multiplier or divider in reasonable time. The arithmetic is the simulation's job. `MODE=cover` shows a multiply retires within bound 16, a divide only within 44: at 16 the divide checks pass without being exercised. A test of the test: a wrong stand-in for `div` or `mulhu` fails its check.

## Watching the CPU in WaveCrux

[WaveCrux](https://github.com/Ferrite-Engineering/wavecrux) by Ferrite Engineering disassembles each retired instruction, and its RVFI Commit Inspector replays and cross-checks the whole run. Both read RVFI, the [riscv-formal](https://github.com/YosysHQ/riscv-formal) interface: standard `rvfi_*` signals a core raises once per retired instruction.

eduBOS5 and PicoRV32 have RVFI outputs with `` `define RISCV_FORMAL `` (simulation and formal only); [`wavecrux/soc_cpu_view.sv`](wavecrux/soc_cpu_view.sv) shows them under the standard names, whichever the CPU:

```sh
cd 5.sim
make run SIM_GEN=1 USRSIMOPTS="--define DUMP_VCD --define DUMP_SOC_CPU"   # -> tb.vcd + tb.x1g1.direct.fst, signals under tb.cpu_view
```

Then open [`5.sim/tb.x1g1.direct.RISCV-ISA.wavecrux`](../../../../5.sim/tb.x1g1.direct.RISCV-ISA.wavecrux) in WaveCrux 1.0.1 or later: rows, decoder and inspector come bound.

**The decoded instructions** (View -> Toggle Transactions Panel). eduBOS5 leaves reset at PC 0, sets the stack, jumps to `main` at `0x904` and builds its frame:

<div align="center">
<img alt="WaveCrux: eduBOS5 retired instructions, decoded" src="wavecrux/wavecrux-riscv-transactions.png" width=1000>
</div>

**The RVFI Commit Inspector** (View -> Toggle Stage Panel). Each commit with its effect: the register written, or the store `[0x0000_1ffc] <- 0x0000_0008`:

<div align="center">
<img alt="WaveCrux RVFI Commit Inspector: commits of eduBOS5" src="wavecrux/wavecrux-rvfi-commits.png" width=1000>
</div>

Its Registers tab rebuilds the register file from the RVFI writes: the state at the cursor, after 9 instructions, with the PC of the next one.

<div align="center">
<img alt="WaveCrux RVFI register file of eduBOS5 at the cursor" src="wavecrux/wavecrux-rvfi-registers.png" width=750>
</div>

Its Memory tab lists every access up to the cursor, newest first, with address, data and size. Commit 7 is `sb zero, -0x618(a5)`: one byte at `0x9e8`.

<div align="center">
<img alt="WaveCrux RVFI memory log: eduBOS5 stores" src="wavecrux/wavecrux-rvfi-memory.png" width=750>
</div>

Its Checks tab checks all 7,096 instructions of the dump (the 6,783 up to the firmware result, then the halt loop until the run ends) for consistency, memory access, retirement order and traps. No complaint:

<div align="center">
<img alt="WaveCrux RVFI checks: 7096 retirements, no inconsistency" src="wavecrux/wavecrux-rvfi-checks.png" width=500>
</div>

This checks the RVFI record of one firmware run. riscv-formal checks it against the ISA for every instruction sequence within its bound: [next section](#riscv-formal-every-instruction-against-the-isa).

With these views, the instruction trace, register writes and memory accesses come cycle-true from the RTL core itself. The [rv32 ISS](../../../../5.sim/README.md#the-three-cpu-options) still adds source-level stepping in gdb.

What to know:
- eduBOS5 retires an instruction in `FETCH_INSTR`, one every 2 clocks. The CPU starts at 75.3 µs: it waits in reset until the PCIE link is up.
- eduBOS5 has no traps or interrupts, and runs in machine mode: `rvfi_trap`, `rvfi_halt`, `rvfi_intr` stay 0. A `SYSTEM` instruction halts the core and does not retire, except a counter read (`EN_COUNTERS=1`), which retires as a `LW` would.
- The decoder row on the waveform shows only a tick per instruction, because WaveCrux gives each one zero width. Read the disassembly in the Transactions panel.

To set it up by hand, on another VCD:
1. Display format: right-click a value in the Value column -> Display Format -> Hexadecimal.
2. Decoder: Ctrl+Shift+D -> RISC-V Instruction Trace; bind `clk`, `instruction`, `valid`, `pc` to `rvfi_clk`, `rvfi_insn`, `rvfi_valid`, `rvfi_pc_rdata`; XLEN 32, no extensions.
3. Inspector: View -> Toggle Stage Panel -> Add Widget -> Instrument -> RVFI Commit Inspector. Click the widget, then bind the `rvfi_*` signals one by one in Signal Bindings (Auto-Bind does not find them yet). Bind `rvfi_order` too, or the Commits list stops after two rows.

### A retirement before reset, seen only in simulation

Martin Fink (Ferrite Engineering) caught it with WaveCrux's checks on a Verilator capture: a retirement at time 0 with `rvfi_order` 0, then the first real instruction with `rvfi_order` 0 again. The order and control-flow checks flag it.

It is not the core: reset puts the FSM in `EXECUTE`, which does not retire. But before the first clock, reset has not acted yet:
- The asynchronous reset acts on a falling edge of `arst_n`. A reset already low at time 0 has no edge, so it acts at the first clock.
- Until then, flip-flops hold their power-up value. Verilator (2-state) starts them at 0, which encodes `FETCH_INSTR`, the state that raises `rvfi_valid`. Icarus (4-state) starts them at X.

| | Icarus 13.0 (4-state) | Verilator 5.052 (2-state) |
|---|---|---|
| time 0 to 5 ns, before the first clock | `state` X, `rvfi_valid` X, `rvfi_order` X | `state` `FETCH_INSTR`, `rvfi_valid` 1, `rvfi_order` 0 |
| after the first clock, reset acts | `state` `EXECUTE`, `rvfi_valid` 0 | the same |

Both pipelines behave the same. Hardware does not: an asynchronous reset acts as soon as it is low. To see it (Icarus runs after sv2v, which converts the `unique if` Icarus cannot read):

```
bash sim/run-power-up.sh
```

**Lesson:** a trace check sees the simulator as well as the core; check a finding against the RTL before blaming the core, and read an RVFI trace from the end of reset. Power-up values differ between tools in formal too: [gotcha 2](#gotchas).

## riscv-formal: every instruction against the ISA

[riscv-formal](https://github.com/YosysHQ/riscv-formal) checks a core through its RVFI outputs. For each RV32I instruction, with any operands and any history, the retired record must match the ISA. Other checks span instructions: register values (`reg`), the PC chain (`pc_fwd`, `pc_bwd`), unique order, causality, illegal instructions (`ill`), and a cover that two instructions retire.

```bash
RISCV_FORMAL=<riscv-formal clone> bash formal/run-riscv-formal.sh 0          # 2-stage, any code
RISCV_FORMAL=<riscv-formal clone> LEGAL=1 bash formal/run-riscv-formal.sh 1  # 3-stage, legal code
RISCV_FORMAL=<riscv-formal clone> ALIGNED=1 bash formal/run-riscv-formal.sh 1  # 3-stage, aligned only
RISCV_FORMAL=<riscv-formal clone> EXTRA=1 NO_SYSTEM=1 LEGAL=1 bash formal/run-riscv-formal.sh 0  # + liveness, hang, memory model
RISCV_FORMAL=<riscv-formal clone> LEGAL=1 DEPTH=32 bash formal/run-riscv-formal.sh 0  # deeper bound (default 16)
RISCV_FORMAL=<riscv-formal clone> MODE=cover bash formal/run-riscv-formal.sh 0 "" "ill_ch0 insn_add_ch0"  # is each check exercised?
RISCV_FORMAL=<riscv-formal clone> MUL=1 LEGAL=1 bash formal/run-riscv-formal.sh 0  # RV32IM (USE_HW_MUL=1)
RISCV_FORMAL=<riscv-formal clone> MUL=1 MUL33=1 LEGAL=1 bash formal/run-riscv-formal.sh 0  # the same, MUL_33X33=1
RISCV_FORMAL=<riscv-formal clone> HALT=1 LEGAL=1 bash formal/run-riscv-formal.sh 0  # halt free: stopped between any two instructions
```

- `LEGAL=1` is two halves, each settable alone: `ALIGNED=1` (natural alignment, word-aligned targets) and `LEGAL_STORES=1` (stores have a legal `funct3`).
- `EXTRA=1` adds `liveness`, `hang`, `causal_mem` and `causal_io`. `NO_SYSTEM=1` keeps SYSTEM and unknown opcodes out of IMEM, which the first two need (see below).
- `DEPTH=<n>` sets the bound of the standard checks.
- `MUL=1` checks RV32IM with `USE_HW_MUL=1` ([RV32M](#rv32m-multiply-and-divide-use_hw_mul)).
- `MODE=cover` asks whether each check's cover statement can be reached at all. A FAIL there means the check is never exercised, so its PASS in the normal run proves nothing.

Two files set it up:

- [`formal/rvfi_wrapper.sv`](formal/rvfi_wrapper.sv): free instruction and data memory, connected as the SOC does. A synchronous IMEM, and `dmem_rdy` only answers a pending read. `STORE_WAIT=1` sets `STORE_WAITS_RDY=1` and lets `dmem_rdy` hold a store for any number of clocks.
- [`formal/checks.cfg`](formal/checks.cfg): RV32I, bounded to 16 clocks (about 7 instructions), ABC `bmc3`. Z3 replays a failure into a VCD.

Results, 44 checks. Each run takes 9 to 14 s, with 12 checks in parallel:

| Code | 2-stage | 3-stage |
|---|---|---|
| any | 31 pass, 13 fail | 29 pass, 15 fail |
| legal and aligned (`LEGAL=1`) | 44 pass | 44 pass |
| aligned only (`ALIGNED=1`) | 44 pass | 39 pass, 5 fail |
| legal stores only (`LEGAL_STORES=1`) | 31 pass, 13 fail | 31 pass, 13 fail |
| `EXTRA=1 NO_SYSTEM=1 LEGAL=1` | 48 pass | 48 pass |
| `LEGAL=1 COUNTERS=1` (`EN_COUNTERS=1`: counter reads retire among the rest, and an assertion in `edubos5.sv` checks each value) | 44 pass | 44 pass |

The failures are expected:
- **Misaligned load, store or jump target.** The ISA requires a trap, and eduBOS5 has none. It uses the aligned word, or drops the low PC bits. This fails all 6 branches, `JAL`, `JALR`, `LH`, `LHU`, `LW`, `SH` and `SW`.
- **3-stage only: all five loads.** A store with an illegal `funct3` retires as a no-op, but makes a bus read. Its `dmem_rdy` reaches the next load's `EXECUTE`, which skips `LOAD_DATA` and loads a stale word. That is [Bonus goodies](#bonus-goodies-from-fv) item 1, found again by another method. With any code it shows on `LB` and `LBU` only: `LH`, `LHU` and `LW` already fail for misalignment. `ALIGNED=1` separates the two causes and shows it on all five. The 2-stage core shows no such load failure, up to a 32-clock bound.

`LEGAL=1` assumes the code GCC emits: legal store encodings, natural alignment. With it, every check passes on both pipelines, within the 16-clock bound.

**A test of the test.** An injected XOR bug (bit 0 flips when bit 5 of `rs1` and bit 9 of the 2nd operand are both 1) is caught by `insn_xor` and `insn_xori` in seconds; `insn_add` still passes.

**Liveness, hang and the memory model** (`EXTRA=1`). `liveness` and `hang` fail with any code: a `SYSTEM` instruction or an unknown opcode (an all-zero word included) halts eduBOS5 in `EXECUTE` without `rvfi_halt`. With `NO_SYSTEM=1` both pass on both pipelines. riscv-formal turns on `RISCV_FORMAL_FAIRNESS` for those two checks, and the wrapper then answers every read on the next clock. `causal_mem` and `causal_io` pass with any code, both pipelines.

**`ill` passes, but is not exercised.** It needs an illegal instruction to retire, and eduBOS5 never retires one: it decodes an unknown opcode as `SYSTEM` and halts. With `MODE=cover`, its cover statement is unreachable within the bound on both pipelines (`ill_ch0` FAIL), while an ordinary check's, such as `insn_add`, is reached (PASS). So `ill`'s PASS says nothing either way.

**Deeper bounds** (`DEPTH=`). With legal code, all 44 checks also pass at bounds 24 and 32 on both pipelines (bound 32: 78 s for the 2-stage, 415 s for the 3-stage). Ferrite reports all but `reg` and `cover` passing at 48.

## 3-stage multicycle paths

[`edubos5.3STG-ONLY.mcp.tcl`](edubos5.3STG-ONLY.mcp.tcl) gives Vivado 2 cycles from the instruction port and the register file. It finds the instruction port by connectivity (the RAM port on `imem_addr`) and stops the run if that is not exactly one port, so a different RAM mapping cannot relax the data port instead. This is safe only if the RTL really gives those paths 2 cycles: the next section proves it.

### Register file in block RAM (`RF_SYNC_READ`)

An FPGA with no LUT RAM (GateMate) builds the asynchronous register file from 1,024 flip-flops and two 32-bit 32:1 read muxes. Block RAM reads only on a clock, one cycle late for the 2-stage core. The 3-stage core already has that cycle:

1. In `WAIT4REGS` the instruction word is valid. The register file reads there (`rf_re`), and `rs1`, `rs2` are ready for `EXECUTE`. They hold until the next `WAIT4REGS`.
2. Writes come in `FETCH_INSTR`, one clock before the next read: no bypass, and the RAM's read-during-write mode does not matter.
3. Reset enters `WAIT4REGS`, not `EXECUTE`, so the first instruction reads its registers too: 1 clock more, once.

The timing changes with it. The register file is no longer a 2-cycle source: it reads at the 1st edge after launch, a 1-cycle path from the instruction port. The Tcl file sees the read registers or block RAM in `u_rf` and keeps those paths 1 cycle. The checks (`EDUBOS5_MCP_CHECK`, `EDUBOS5_MCP_FORMAL`) leave `rs1`, `rs2` out of the sources and assert instead that they change only at the edge that ends `WAIT4REGS`.

GateMate (`synth_gatemate`, the core alone, 3-stage):

| | LUT RAM read (default) | `RF_SYNC_READ=1` |
|---|---|---|
| `CC_DFF` | 1,490 | 466 |
| `CC_MX4` + `CC_MX2` | 1,101 | 405 |
| `CC_L2T4` + `CC_L2T5` + `CC_LUT1/2` | 555 | 506 |
| `CC_BRAM_20K` | 0 | 2 (one per read port) |

Checks (2026-11-24):

| Check | Result |
|---|---|
| riscv-formal, `RF_SYNC=1 LEGAL=1`, 3-stage | 44 pass |
| `RF_SYNC=1 run-mcp-formal.sh` | proved (14 s) |
| the same, `rf_re` always 1 (correct, but reads outside `WAIT4REGS`) | fails at clock 7; riscv-formal passes |
| the same, `rf_re` in `EXECUTE` (wrong) | fails at clock 8; riscv-formal `reg`, `insn_add` fail |
| `sim/run-muldiv.sh`, `sim/run-power-up.sh` | 0 errors; 1 clock more per run (the reset) |
| 5.sim, `make run CORE=edubos5_3stg USRSIMOPTS="--define EDUBOS5_MCP_CHECK --define SOC_EDUBOS5_RF_SYNC"` | firmware PASS, 0 assertion errors; result 16 ns (1 clock) later |
| `run-lint.sh` with `SOC_EDUBOS5_RF_SYNC`, `run-format.sh --check` | 0 findings |

## Getting started with formal proving: a worked example

How the multicycle constraint above was proven, gotchas included: a first exercise in formal verification (FV), all on open-source tools.

### 1. State the claim in plain words

In the 3-stage pipeline, an instruction moves `FETCH_INSTR` → `WAIT4REGS` → `EXECUTE`; after a jump, `FETCH_INSTR` → `FETCH_TARGET` → `WAIT4REGS` → `EXECUTE`. The instruction word (`imem_rdat`) and the register-file reads (`rs1`, `rs2`) change on the edge that ends a fetch state. The last one, into `WAIT4REGS`, is the **launch** edge. The constraint is safe if:

1. **Source side:** they change only on a fetch edge, and hold for 2 clocks from the launch edge.
2. **Capture side:** whatever a register captures from them on the 1st edge after launch is never used. Only the 2nd edge counts.

Both are needed. Point 1 alone is not enough: see gotcha 3.

### 2. Write it as assertions

The source side in SVA, under `` `define EDUBOS5_MCP_CHECK `` in `edubos5.sv`:

```systemverilog
$changed({imem_rdat, rs1, rs2}) |-> $past(state) inside {FETCH_INSTR, FETCH_TARGET}  // change only on a fetch
$past(state) inside {FETCH_INSTR, FETCH_TARGET} && state != FETCH_TARGET            // the cycle after launch
    |=> $stable({imem_rdat, rs1, rs2})                                                // hold 2 clocks
```

These are *declarative* (concurrent) assertions: what must hold over time, not how to check it.

### 3. Dynamic proof: simulation

```sh
cd 5.sim && make run CORE=edubos5_3stg USRSIMOPTS="--define EDUBOS5_MCP_CHECK"
```

Vivado XSIM checks the assertions on every clock of the firmware run: 0 errors. Verilator 5.052 accepts them too (`--assert`).

The same define also checks that `link_pc` is `pc + 1` whenever the register file is written (`a_link_pc`).

**Limit: coverage.** A simulator checks only what it runs; a sequence the firmware never runs is never checked.

### 4. Static proof: formal

A formal tool checks **every** input sequence from reset, with no test vectors. It needs three things:

| What | Here | File |
|---|---|---|
| The design | the eduBOS5 core, unchanged | `edubos5.sv` |
| A harness: free inputs and assumptions | any instruction word, any data; a synchronous RAM model; a 2-clock reset | `formal/edubos5_mcp_formal.sv` |
| The properties | the two above, plus the capture side ([section 7](#7-the-lesson-rtl-and-formal-help-each-other)) | `edubos5.sv`, `` `define EDUBOS5_MCP_FORMAL `` |

```sh
bash formal/run-mcp-formal.sh source      # Induction step proven: SUCCESS!
```

**Limit: syntax.** The open-source formal front ends do not read declarative SVA.
- With Yosys 0.69 (openXC7 v1.0.0), `read_slang` and `read_verilog -formal` both reject `assert property (@(posedge clk) ...)`.
- `read_slang` also rejects `$changed` and `$stable`. sv-elab `main` accepts them in immediate asserts ([sv-elab#382](https://github.com/povik/sv-elab/pull/382)), but still not concurrent SVA.

A known gap of the open-source Yosys flow, not a bug: full SVA there needs the commercial Verific front end. So the formal copy uses immediate asserts and `$past` only:

| SVA (simulation) | Immediate form (formal) |
|---|---|
| `p \|-> ##2 q` | `if ($past(p, 2)) assert (q);` |
| `$stable(x)` | `x == $past(x)` |
| `$changed(x)` | `x != $past(x)` |

Both copies stay in the RTL, side by side.

### How a formal tool answers: examples and counterexamples

A formal tool searches all inputs, over all clocks, for a **counterexample**: a trace from reset that breaks an assertion while obeying every assumption.

- **Counterexample found:** the property is false. Read the trace (VCD) like a failing simulation: which input, which clock, which signal went wrong.
- **None up to N clocks** (BMC, `bmc3 -F N`): a bounded proof.
- **None ever** (k-induction, PDR): the property holds on every reachable state. A full proof.

An **example** (a *cover*, or *witness*) asks the opposite: "show me one trace where X happens". Use it to check the harness reaches what matters: a launch, a load, a store. If the tool cannot produce one, the proof is vacuous (gotcha 1).

A counterexample is either:
- **a real bug**: fix the design, or the claim; or
- **an impossible input** the real system never produces: add an assumption for it, and write down why (gotcha 7).

Every assumption narrows the proof. Keep them few, and true for the system the design really sits in.

### 5. The capture side: why one DUT is not enough

Before the clock enable of section 7, eduBOS5 loaded its pipeline registers on every clock: at the 1st edge after launch, then overwritten at the 2nd. The claim "the 1st-edge value never matters" compares two runs, good data against junk; no property of a single run can state it.

**A miter** feeds two copies of the design the same inputs, except for the one thing under test, and asserts their outputs always match. It answers "does X matter?", the classic equivalence check.

**Here** (`formal/edubos5_mcp_miter.sv`), copy B got junk instructions in the cycle after each launch. The 2-stage core failed at clock 6 in 0.1 s, and its counterexamples found the [Bonus goodies](#bonus-goodies-from-fv). On the 3-stage core it crawled, needed bus assumptions and helper invariants that are hard to get right (gotchas 7, 8), and gave no full proof. **Wrong tool for this job:** [section 7](#7-the-lesson-rtl-and-formal-help-each-other) gets the answer from one DUT, after a small RTL change.

### 6. Results

| Check | 3-stage | 2-stage (paths are 1 cycle) |
|---|---|---|
| Source side, simulation (one firmware run) | 0 errors | 0 errors |
| Source side, formal | proved, 235 s, in one run with the last row | proved |
| Capture side, miter | not proven: bounded runs only, 38 min (gotcha 8) | fails at clock 6, 0.1 s |
| Capture side, one DUT, with a clock enable ([section 7](#7-the-lesson-rtl-and-formal-help-each-other)) | proved, 235 s, in one run with the source side | fails at clock 6, 1 s |

**Since then: k-induction, seconds.** The times above are ABC's `pdr`; as the core grew it took 785 s, then half an hour. With a helper invariant in the harness (outside the fetch states the fetch address holds), Yosys's `sat -tempinduct` proves the same assertions in 8 s (2026-12-03). It is the default engine of `source` now.

The 2-stage column is the **negative test**. It must fail somewhere, and only a capture-side check makes it fail.

### Gotchas

1. **A proof can pass because nothing happens (vacuity).** The first harness let the instruction RAM change only when its address changed. After reset `pc` stays 0, so the instruction word stayed at its power-up value 0: opcode 0 decodes as `SYSTEM`, which halts the core. Every check "passed" on a core that never ran. **Fix:** leave the RAM free during reset. **Habit:** add an assertion that must fail (here: "no launch ever happens"), and check that it does.
2. **Reset and `$past`.** In the first clocks, `$past(x)` refers to cycles before reset, and the checks failed on garbage. **Fix:** check only from the clock after reset (`fv_on`). Tools also differ on power-up: Yosys `sat -set-init-zero` starts every flip-flop at 0; the AIGER flow leaves flip-flops without `init` free, the hidden `$past` ones included. The same harness passed in one flow and failed in the other. The script now sets every power-up value to 0 (`setundef -init -zero`).
3. **Necessary is not sufficient.** The 2-stage core passes the source side too: its sources also hold 2 clocks. Only a negative test shows the property does not prove the claim; the capture side tells the two apart (section 5).
4. **Don't mix harnesses.** With the core's own source checks on in the miter, copy B's checks fire on the junk the miter injects on purpose: a false failure.
5. **Pick an engine that scales.** Yosys's built-in `sat` proved the source side in seconds, but needed 15 minutes for 7 clocks on two cores. ABC's `pdr` and `bmc3` (in openXC7's Yosys build) are much faster: BMC found the 2-stage counterexample in 0.1 s.
6. **Front ends have bugs too.** `read_slang` cannot reach an enum constant through a hierarchical name (`u_a.FETCH_INSTR`); use its value. EBMC 6.2 stops on `edubos5_pkg.sv` line 14 ("assignment to enum requires enum of the same type, but got bool"), so it cannot elaborate this core ([#10](https://github.com/chili-chips/openPCIE/issues/10); 6.1 had another error, fixed in 6.2). Work around them in the harness, never in the RTL.

7. **Read every counterexample.** The 3-stage miter first failed at clock 9:
   1. `dmem_rdy` was already high in a load's `EXECUTE`, so the core skipped `LOAD_DATA` (the FSM's `EXECUTE` branch in `edubos5.sv`).
   2. It then selected the load's byte lane with a `dmem_addr` built from a 1st-edge value.

   A real path through the multicycle constraint. But in this SOC, `dmem_rdy` only follows a pending read (`soc_top.sv`, `load_wait`), so it cannot occur; the harness now assumes that bus rule.

   The next counterexample, at clock 10, needed a store with an illegal `funct3` (111). The core issues a bus cycle without write strobes; the SOC takes it for a read and answers with `dmem_rdy`, which reaches the next load's `EXECUTE`. GCC never emits that encoding, so the harness now assumes legal RV32I stores.

   **Lesson:** each assumption is part of the result. The proof holds for this SOC's bus and for legal code; a SOC whose `dmem_rdy` can be high in `EXECUTE` breaks the constraint. Formal also found a robustness issue no simulation had: an illegal store corrupts the next load.

8. **Formal blows up fast.** The work grows with the state and with the depth:

   | Model | Free inputs | State bits | AND gates | Asserts | Run |
   |---|---|---|---|---|---|
   | One core, 3-stage, with `go2exec` | 66 | 2,022 | 15,411 | 6 | PDR: proved in 235 s |
   | One core, 2-stage | 66 | 1,868 | 14,212 | 5 | BMC: fails at clock 6 in 1 s |
   | Miter, two 3-stage cores | 98 | 3,116 | 28,251 | 6 | BMC: 20 min to reach clock 10; 38 min not enough for 14 |
   | Miter, two 2-stage cores | 98 | 3,048 | 26,065 | 6 | BMC: fails at clock 6 in 0.1 s |

   Model size: `bash formal/run-mcp-formal.sh source 1 print_stats`. State bits are flip-flops, the hidden ones behind `$past` included. A short counterexample is quick to find; a full proof must cover every state.

   Each extra clock adds a full copy of the design. A miter also makes the tool relate two cores bit by bit, register file included. The textbook fix is *helper invariants* (e.g. both cores always have the same `pc`, `state` and register file), so the induction need not discover them. Here they did not close the proof, and one hand-written helper was wrong: BMC refuted it at clock 7. Helpers must be exact. The better fix is a smaller problem (section 7).

### 7. The lesson: RTL and formal help each other

**RTL helps formal.** The capture side needed two DUTs only because the pipeline registers loaded on every clock, junk included. With a clock enable, the 3-stage pipeline loads them only at the edge that ends `EXECUTE`, so nothing fed by the sources loads at the 1st edge after launch. That is a property of one DUT, as small as the source side:

```systemverilog
state == FETCH_INSTR |-> ##2 $stable({rs1_reg, rs2_reg, instr_decode_reg, ...})   // the 1st edge after launch loads nothing
```

It needs only the source-side harness: no miter, no helper invariants, no bus assumptions. **Done:** the enable is `go2exec` ([Bonus goodies](#bonus-goodies-from-fv), item 3). Source and capture side together prove in 235 s, where the miter ran 38 minutes without a proof. The 2-stage core fails it, as it must: there, the 1st edge after launch ends `EXECUTE`. Cost: 2 LUTs, 1 FF, no Fmax loss ([CPU options compared](#cpu-options-compared-the-soc-only)).

**Formal helps RTL.** The miter's counterexamples found two weaknesses no simulation had shown ([Bonus goodies](#bonus-goodies-from-fv)), both with small RTL fixes.

The habit: when a property is hard to prove, ask whether the RTL could make it easy; when a proof fails, ask whether the RTL should be more robust.

### Bonus goodies from FV

Formal found two things in eduBOS5 itself, and pointed to a third improvement:

1. **An illegal store goes unnoticed.** A store with `funct3` 3 to 7 issues a bus cycle without write strobes, which the SOC takes for a read. A CSR or FIFO with read side effects loses data, and the returned `dmem_rdy` makes the next load write a stale value. GCC never emits such a store, but a jump into data or corrupted code does. [riscv-formal](#riscv-formal-every-instruction-against-the-isa) finds it too. **Proposal:** an illegal-instruction trap that rejects unknown opcodes and `funct3` values.
2. **A hidden bus assumption.** In `EXECUTE`, the 3-stage core takes any `dmem_rdy` as the answer to the current load and skips `LOAD_DATA` (the FSM's `EXECUTE` branch in `edubos5.sv`). Right only if `dmem_rdy` is a one-cycle pulse answering a pending read: never high before it, never held after. The openPCIE SOC guarantees this (`load_wait` in `soc_top.sv`); an always-ready memory does not, and then loads return stale data and the multicycle constraint is unsafe. **Proposal:** document this rule at the `dmem_rdy` port and in this README.
3. **A capture side that is hard to prove.** The 3-stage pipeline registers loaded junk at the 1st edge and relied on the 2nd to overwrite it. **Done:** `go2exec`, a clock-enable flop in the 3-stage build only, loads them only at the edge that ends `EXECUTE` ([section 7](#7-the-lesson-rtl-and-formal-help-each-other)):
   - The constraint is safe by construction: nothing loads an unsettled value. Before, any new logic reading these registers in `EXECUTE` could have broken it, unnoticed.
   - `dmem_addr` is never built from an unsettled value, which removes the multicycle part of finding 2.
   - It does not fix finding 1: an illegal store still makes a bus cycle without write strobes.

**Kept simple: unknown variants of known opcodes.** eduBOS5 halts on an unknown major opcode, but its ALU looks only at `funct3` and bit 5 of `funct7`, so an instruction from a missing extension can run as an RV32I one: with `USE_HW_MUL=0`, a `mul` (`funct7` = 1, `funct3` = 0) runs as an `add`. We keep the decoder small. The firmware is built with `-march=rv32i`, and in co-simulation the ISS halts on every word outside RV32I ([RV32I only](../../../../5.sim/README.md#our-local-vip-improvements)), so code built for the wrong ISA shows up there first.

### Open-source formal tools

| Tool | What it is | Reads declarative SVA? |
|---|---|---|
| Yosys `sat` | built-in SAT solver: BMC and k-induction; used here for the multicycle proof | no, front end as below |
| Yosys `read_slang` / `read_verilog -formal` | front ends for the tools below | no: immediate asserts, `$past`. The `$changed`/`$stable` rejection is already fixed on sv-elab `main` ([sv-elab#382](https://github.com/povik/sv-elab/pull/382)) |
| ABC (`pdr`, `bmc3`) | model checker on the gate-level netlist; used here | no, takes the netlist |
| SymbiYosys (SBY) + Yices, Z3, Bitwuzla, Boolector | driver around Yosys with SMT solvers or ABC; used here for riscv-formal | only with the commercial Verific front end |
| EQY | equivalence checking with Yosys | no |
| rIC3, AVY, Pono | model checkers on AIGER / BTOR2 netlists | no, take a netlist |
| [EBMC](https://www.cprover.org/ebmc/) | model checker with its own SystemVerilog front end | **yes** |
| [Spot](https://spot.lre.epita.fr/) | library from LRE/EPITA (`ltl2tgba`) that turns temporal formulas into automata; EBMC needs it for unbounded proofs of SVA sequences such as `##2` | not a checker; a helper for EBMC |
| Verilator | simulator, no formal | accepts it, checks it in simulation only |

**Why EBMC:** every other open-source tool reads a Yosys netlist and inherits Yosys's SVA limits. EBMC alone has its own SVA front end: the candidate for proving the declarative assertions as written.

EBMC 6.2 status here:
- It proves `$changed |-> $past` both bounded (BMC) and unbounded.
- For `|-> ##2` it gives bounded proofs only. Its unbounded engines need Spot, which is not in Ubuntu's apt.
- It cannot read eduBOS5 yet (gotcha 6).

EBMC's sister tools are CBMC (C/C++) and JBMC (Java), for software.

## Future improvement ideas

- **A 3-stage pipeline that pays off.** Done for clock, October 2026: fetch from `pc + 1` with a refetch after a jump, and a registered shift. It now breaks even on MIPS ([CPU options compared](#cpu-options-compared-the-soc-only)). Its critical path is now load data -> `rf_wdat` -> register-file write.
- **An illegal-instruction trap**, and a documented `dmem_rdy` rule: see [Bonus goodies from FV](#bonus-goodies-from-fv), items 1 and 2.
- **A misaligned trap**, so that riscv-formal passes without `LEGAL=1`.

## References

- RISC-V International, [*The RISC-V Instruction Set Manual, Volume I: Unprivileged ISA*](https://riscv.org/specifications/ratified/) -- RV32I, the base integer ISA that eduBOS5 implements.
- [tarik-ibrahimovic/eduBOS5](https://github.com/tarik-ibrahimovic/eduBOS5) -- the original core.
- T. Ibrahimović, N. Osmić, [*eduBOS5: A Case Study in Structured SystemVerilog and PPA Optimization for Resource-Constrained RISC-V FPGA Cores*](https://ieeexplore.ieee.org/document/11183711), Austrochip 2025, pp. 57-60 -- the paper on the core.
- [Ferrite-Engineering/wavecrux](https://github.com/Ferrite-Engineering/wavecrux) -- WaveCrux, the waveform viewer, with its built-in RISC-V instruction-trace decoder.

-----------
#### End-of-Document
