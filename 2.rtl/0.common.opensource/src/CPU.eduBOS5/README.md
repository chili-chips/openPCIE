# eduBOS5

<div align="center">
  <a href="https://github.com/chili-chips/eduBOS5"><img alt="eduBOS5 logo" width="25%" src="../../../../0.doc/artwork/eduBOS5.logo.png"></a>
</div>

> This is a copy of the core from the [eduBOS5 repository](https://github.com/chili-chips/eduBOS5), its master: `81ff25e` (2026-12-31), the RTL unchanged but for the file footers. Fixes go there first. eduSOC, lab, JanusHDL and Gowin results and the `rtos`, `rvc` and `imem` benches are that repository's. This page is its core README, with the links set for openPCIE.

eduBOS5 is Chili.CHIPS' compact RISC-V core, RV32I with optional M, C and Zicntr, open source under BSD-3-Clause. The openPCIE SOC runs eduBOS5 (default) or PicoRV32:

| | eduBOS5 (default) | PicoRV32 |
|---|---|---|
| openXC7 build | `make` | `make CPU=picorv32` → `build_artifacts/work/*.picorv32/` |
| co-simulation | `make run` | `make CORE=picorv32 run` |
| ISS timing model | `make CPU=iss run` | `make CPU=iss CORE=picorv32 run` |
| lint, LEQ | `bash run-lint.sh` | `CPU=picorv32 bash run-lint.sh` |
| riscv-formal | `bash formal/run-riscv-formal.sh` ([below](#riscv-formal-every-instruction-against-the-isa)) | in riscv-formal itself: `cores/picorv32` |
| x0 = 0, FPGA (default) | `TARGET_IS_ASIC=0`: register file RAM starts at 0 | `TARGET_IS_ASIC=0`: register file RAM starts at 0 |
| x0 = 0, ASIC | `TARGET_IS_ASIC=1`: read mux | `TARGET_IS_ASIC=1`: read mux |
| store on a bus that can make it wait | always: the store holds its request until `dmem_rdy`, stalling the core; 0 cycles more when `dmem_rdy` comes in the request cycle | waits on `mem_ready` always |
| counters (Zicntr) | `PLUS_COUNTERS=1`: `rdcycle`, `rdtime` (= cycle), `rdinstret` and the `h` halves, 64-bit (`csrrs`/`csrrc` with `x0`, or `csrrsi`/`csrrci` with 0); any other CSR access halts; no extra cycle. 0 (default): none, no logic. openPCIE's SOC sets 1 (`make COUNTERS=0` for none) | `ENABLE_COUNTERS`: the same, set by the SOC alike |
| multiply, divide (RV32M) | `PLUS_HW_MUL=1`: all 8 M instructions, each in a fixed count of clocks, whatever its operands; the product in one 33x33 multiply (a Gowin MULT36X36), or with `USE_MUL17=1` in four 17-bit parts, 3 clocks more (one Xilinx DSP48E1, for 250 MHz). 0 (default): RV32I, no logic. openPCIE's SOC sets `PLUS_HW_MUL=1` (`make MUL=0`: 0; [RV32M](#rv32m-multiply-and-divide-plus_hw_mul)) | `ENABLE_MUL`, `ENABLE_DIV`: openPCIE's SOC sets both to 1 (`make MUL=0`: 0) |
| stopped from outside | `halt` (request) and `halted` (grant), between two instructions ([below](#stopping-the-cpu-halt-halted)). openPCIE's SOC ties `halt` low | none |
| traps, interrupts (FreeRTOS) | `PLUS_IRQ=1`: Zicsr on the machine CSRs FreeRTOS uses, `ecall`, `mret`, the timer and external interrupts ([below](#plus_rtos-what-freertos-needs)). 0 (default: `PLUS_RTOS` in `edubos5_pkg`): none, no logic | `ENABLE_IRQ`: its own interrupt scheme, not RISC-V's |
| register file in block RAM | `USE_BRAMRF=1`, 3-state only: for an FPGA with no LUT RAM, e.g. GateMate ([below](#register-file-in-block-ram-use_bramrf)). openPCIE's SOC: `` `define SOC_EDUBOS5_RF_SYNC `` | LUT RAM or flip-flops |
| custom instructions | `PLUS_CFU=1`: the `custom-0` opcode goes to a unit outside the core, CFU Playground style: `cfu_req` (`funct7`, `funct3`, `rs1`, `rs2`) is held until `cfu_rsp.rdy`, whose `dat` goes to `rd` ([below](#plus_cfu-custom-instructions)). 0 (default): `custom-0` halts, as any unknown opcode; no logic. Lab 22 step 4 uses it for a MAC instruction | `ENABLE_PCPI`: the same idea (PCPI) |
| compressed instructions (RV32C) | `PLUS_RVC=1`, 3-state only: the 16-bit instructions, each expanded to its 32-bit twin beside the decoder; jumps to any 2-byte address ([below](#plus_rvc-compressed-instructions)). 0 (default): none, no logic | `COMPRESSED_ISA` |
| a fetch that waits | 3-state: `imem_rdy` low holds `WAIT4REGS`, with the same address, until the word is there: an instruction cache's miss ([below](#imem_rdy-a-fetch-that-waits)). No clock lost while it is 1. 2-state: the word must come in one clock, `imem_rdy` is not used | `mem_ready` |

x0 is never written, so it must read 0 from the start: an FPGA RAM has a power-up value (its INIT), an ASIC does not, hence the mux.

**In eduSOC** ([`soc_cpu.EDUBOS5.sv`](https://github.com/chili-chips/eduBOS5/blob/main/2.rtl/3.eduSOC/soc_cpu.EDUBOS5.sv)): the 3-state core (`PLUS_3STG=1`, for 108 MHz on the GW2AR-18), RV32M with the 33x33 multiply (a Gowin MULT36X36), the counters on (`PLUS_COUNTERS=1`), the register file in LUT RAM (`USE_BRAMRF=0`), `TARGET_IS_ASIC=0`. `halt` comes from fCAPZ's EIO (`FCAPZ=1`; else tied low). Firmware: `-march=rv32im_zicsr_zicntr`. `PLUS_RVC` follows `soc_pkg`'s `PLUS_RVC_BUILD`, off; `PLUS_ICACHE_BUILD` there, off, puts the instruction cache in front of the fetch (`imem_rdy`). DMEM and IMEM port B answer a load a clock after its request, the CSR two clocks after; a store to DMEM is answered in its request clock.

openPCIE's `soc_top.sv` connects eduBOS5 to the dual-port SOC RAM, no instruction/data mux: fetch on port B (read-only), loads and stores on port A, through the SOC memory bus shared with the CSR. PicoRV32 has one bus for both, on port A.

| File | |
|---|---|
| `edubos5.sv` | the core: control FSM, decode, load/store; multiply and divide (`PLUS_HW_MUL`) |
| `edubos5_alu.sv` | ALU, registered output |
| `edubos5_rf.sv` | register file: 2 read ports, combinational (LUT RAM, 2-state) or registered (`PLUS_RD_REG`, 3-state) in LUT RAM or block RAM (`USE_BRAM`), 1 synchronous write port |
| `edubos5_pkg.sv` | common types and opcodes |
| `edubos5.filelist` | the four files, in order: for `rc.filelist` and the benches |
| [`formal/`](formal) | [riscv-formal](#riscv-formal-every-instruction-against-the-isa): harness and scripts |
| [`wavecrux/`](wavecrux) | the CPU's RVFI view and its pictures ([WaveCrux](#watching-the-cpu-in-wavecrux)) |
| [`sim/`](sim) | the core before reset acts, in Icarus and Verilator ([below](#a-retirement-before-reset-seen-only-in-simulation)); the RV32M test ([below](#rv32m-multiply-and-divide-plus_hw_mul)); the [halt test](#stopping-the-cpu-halt-halted) |

eduBOS5's `imem.sv` (eduSOC's program memory) is not copied: the SOC reads its own RAM for the fetch.

eduBOS5 is a multicycle core: one state machine, one instruction in flight, 2 or 3 states per instruction. `PLUS_3STG=1` adds the `WAIT4REGS` state, which shortens the paths for Fmax. A real pipeline would overlap instructions; this core does not. The one overlap: a store's bus cycle runs in the next instruction's first state after its fetch.

Cycles per instruction (`PLUS_3STG` selects the core):

| | 2-state (`PLUS_3STG=0`, default) | 3-state (`PLUS_3STG=1`) |
|---|---|---|
| ALU, store, branch not taken | 2 | 3 |
| `jal`, `jalr`, branch taken | 2 | 4 |
| load, eduBOS5 own: memory `ready` with `valid` | 4 | 5 |
| load in the openPCIE SOC: RAM/CSR `ready` 1 cycle after `valid` | 5 | 6 |
| `mul`, `mulh`, `mulhsu`, `mulhu` (`PLUS_HW_MUL=1`) | 5 | 6 |
| the same, `USE_MUL17=1` | 8 | 9 |
| the same, reusing the last product ([below](#rv32m-multiply-and-divide-plus_hw_mul)) | 3 | 4 |
| `div`, `divu`, `rem`, `remu` (`PLUS_HW_MUL=1`) | 36 | 37 |

The 3-state core is built for Fmax: `FETCH_INSTR` fetches `pc + 1`, so the RAM address never waits for the ALU, and a jump refetches from its target (`FETCH_TARGET`, 1 cycle); the ALU registers the shift result, like add and sub; the register file reads and the instruction load into registers at the end of `WAIT4REGS`, so every path is 1 clock ([3-state timing](#3-state-timing-no-multicycle-paths)). The 2-state core has none of these.

Both take the values that need no ALU from a register, `rd_early`: the link address of `jal` and `jalr` (the return address, `pc + 4`, or `pc + 2` after a 16-bit one), `auipc`'s `pc + imm` and `lui`'s immediate. It loads with the execute registers (`go2exec`), so the register file write picks only the ALU result, `rd_early` or a load: no adder and no next-PC logic in front of it, no extra clock. Gowin eduSOC at 108 MHz needs it.

eduBOS5 registers `dmem_vld`, so a load requests in `WAIT_DATA`; openPCIE's SOC adds one `WAIT_DATA` cycle (SOC figures measured on the RTL). A store waits for `dmem_rdy`: none more when it comes in the request cycle, one for each clock after. openPCIE's SOC answers a store in its request cycle: the RAM and the CSR take the write at once.

The rv32 ISS models both (`-V EDUBOS5STG2`, `-V EDUBOS5STG3`, see [5.sim](../../../../5.sim/README.md)).

## Stopping the CPU: `halt`, `halted`

`halt` is a level request from any agent that needs the CPU's memories for itself, such as a debug port that loads code, or an accelerator. The core finishes its instruction, a waiting load or store included, and stops for as long as `halt` is high. `halted` is the grant: no fetch and no data access, until `halt` drops or the core is reset. The core then fetches the next instruction anew, so it sees what was written. One instruction at most retires once `halt` is high.

- **The fetch port must not read while `halted` is high:** its read enable is `~halted` (`imem_vld` does not show a halt). After a `SYSTEM` instruction the core still decodes the fetched word, and a new one would set it going.
- **Finish the last write before `halt` drops.** `halted` drops in the same clock as `halt`, and in that clock the port reads the next instruction.
- **A write during reset** must end a clock before the reset does: the core reads word 0 in the last clock of the reset.
- **Drive `halt` from a flop:** it goes combinationally to `halted`.
- **One requester.** Several need an arbiter with a grant for each. With an OR of the requests alone, a second one would see the first one's `halted` and go at once.
- No limit on how long `halt` stays high. The cycle counter (`rdcycle`, `rdtime`) runs on.
- `halted` is also high after an unknown opcode or a `SYSTEM` instruction the core does not run, until reset. It runs counter reads (`PLUS_COUNTERS`) and, with `PLUS_RTOS`, the CSRs, `ecall`, `mret` and `wfi`; `ebreak` always halts.
- Not used: tie `halt` to 0 and leave `halted` open. The core is then the one without them (below).

The openPCIE SOC does that: only the CPU writes its RAM, so nothing has to stop it.

| Check | Result |
|---|---|
| [`sim/run-halt.sh`](sim/run-halt.sh): 400 random RV32IM programs per configuration, halted at random, against a core that never is; the bench overwrites the memories while the core is stopped, and changes its next instruction; both cores, `USE_BRAMRF`, stores answered at once or held at random (`STORE_WAIT`), and `USE_MUL17` 0 and 1 | 0 errors, 12 configurations. With five deliberate faults in the core, it fails |
| riscv-formal, `HALT=1 LEGAL=1` (`halt` free, the code may change while halted) | 44 pass, both cores, also with `STORE_WAIT=1`, `DEPTH=24`, and `BRAMRF=1` (3-state); 52 with `MUL=1 COUNTERS=1`; 48 with `EXTRA=1 NO_SYSTEM=1` |
| `halt` = 0 against the core without `halt`, from reset, any inputs: all outputs and register file writes | proven with a miter of the two cores (ABC `scorr`): both cores, with and without RV32M, counters and `USE_BRAMRF`. `run-leq.sh`, the whole design: PASS, both cores (the core without `halt` given the `NC_decode_reg` line of the one with it: that no-connect net is a bit narrower) |

## Validation

The tools and their versions, also in CI: [Free and Opensource Tooling](https://github.com/chili-chips/eduBOS5/blob/main/README.md#free-and-opensource-tooling). Every check and its result: [3.formal, All results](https://github.com/chili-chips/eduBOS5/blob/main/3.formal/README.md#all-results); the benches: [5.sim](https://github.com/chili-chips/eduBOS5/blob/main/5.sim/README.md). Here, in openPCIE, the core is also checked against the rv32 ISS, cycle-exact ([5.sim](../../../../5.sim/README.md)), in Vivado's simulator, and built with Vivado and openXC7.

## CPU options compared: the SOC only

**Scope:** openPCIE's `soc_top`: the CPU, the 8 KB RAM and the 10-register CSR (read data registered, `soc_csr.sv`). Built in the x4 Gen2 design, where the SOC runs on the 250 MHz `user_clk`: same RTL and firmware, CPU picked with `CPU=` ([openXC7](../../../../4.build/hw_build.openXC7/README.md#cpu-options-compared)) or `::cpu` (Vivado). The 3-state core includes its jump refetch and registered shift. The entire design, openXC7 against Vivado: [openXC7 README](../../../../4.build/hw_build.openXC7/README.md#openxc7-compared-with-vivado-the-entire-design).

| | PicoRV32 | eduBOS5 2-state | eduBOS5 3-state |
|---|---|---|---|
| IPC on this firmware | 0.172 (1x) | **0.345 (2.0x)** | 0.251 (1.5x) |
| Fmax, Vivado 2026.1 estimate | 246 MHz | 203 MHz | **284 MHz** |
| MIPS = IPC × Vivado Fmax | 42 | 70 | **71** |
| Vivado critical path | RAM -> `reg_out` (3 levels) | RAM -> register file -> ALU adder (10) | load data -> register-file write (5) |
| Fmax, openXC7 v1.0.0, target 250 MHz | 173 MHz | 157 MHz | 181 MHz |
| **Resource&nbsp;utilization:&nbsp;CPU&nbsp;LUT&nbsp;(incl.&nbsp;LUT-RAM)&nbsp;/&nbsp;FF**<br>&nbsp;&nbsp;&nbsp;&nbsp;Vivado 2026.1<br>&nbsp;&nbsp;&nbsp;&nbsp;openXC7 v1.0.0 | <br>913 / 416<br>958 / 430 | <br>791 / 456<br>833 / 464 | <br>791 / 447<br>757 / 462 |
| SOC LUT (incl. LUT-RAM) / FF, Vivado | 1199 / 746 | 1042 / 787 | 1043 / 778 |
| BRAM / DSP48 | 2 / 0 | 2 / 0 | 2 / 0 |
| Co-simulation result at, x1, 62.5 MHz | 667.2 µs | **390.2 µs** | 481.2 µs |

- **The 3-state core trades IPC for clock, and breaks even.** 1.40x the 2-state core's Fmax against 0.73x its IPC: 71 against 70 MIPS. It is the only core here that closes timing at x4 Gen2's 250 MHz. Where the clock is free, the 2-state core does the same work with fewer cycles and less latency.
- **IPC:** retired instructions (RVFI) per `user_clk` cycle, from SOC reset release to the firmware result: `make run CORE=... USRSIMOPTS="--define SOC_IPC"` ([openPCIE 5.sim](../../../../5.sim/README.md)). The firmware polls the PCIE stack, so each core retires a different count (6367, 6783, 6368). The 3-state core pays 1 more cycle per instruction, 2 more per jump or taken branch.
- **Vivado Fmax:** the full design at x4 Gen2, `user_clk` over-constrained by 0.8 ns of setup uncertainty (3.2 ns), so that no core meets its target and Vivado keeps optimising. Fmax = 1 / (3.2 ns - WNS). The 3-state core was measured with the multicycle constraint it needed then; it needs none now ([3-state timing](#3-state-timing-no-multicycle-paths)). Area: `report_utilization -hierarchical`.
- **openXC7 Fmax:** nextpnr's report at the 250 MHz target (`make GEN=2 CPU=...`). It was measured on the core of that time, whose 2-cycle paths nextpnr timed as 1-cycle (nextpnr#182). It varies between builds by 10-20 MHz.
- **Yosys area:** `synth_xilinx -flatten` of the sv2v-converted design, the CPU kept as its own hierarchy. sv2v inlines the SOC, so it has no SOC row.
- PicoRV32 with `BARREL_SHIFTER=0`, `ENABLE_COUNTERS=0`, and eduBOS5 with `PLUS_COUNTERS=0`: measured without the counters (`make COUNTERS=0`). The default build (`COUNTERS=1`) adds the counters to both, and its firmware times the waits with them.
- Co-simulation: the same firmware ([openPCIE 5.sim](../../../../5.sim/README.md#what-they-cost)). The result time includes the PCIE link-up, so it improves less than IPC.
- The data bus is lightly loaded: RAM and CSR only, no interconnect mux. A larger SOC lengthens the CPU's external paths. The RAM is comparatively large (8 KB, 2 RAMB36), and eduBOS5's critical paths start or end at it.

### Experiment: CSR read without its output register

Does the CSR's output register favour one CPU? By default the CSR registers its read data and ready, so every CSR access takes 1 cycle more. `` `define SOC_CSR_RD_COMB `` (`soc_csr.sv`, `RD_FLOP=0`) answers straight from the read mux (9 inputs in this build), in the request cycle. CPU clock constrained to 220 MHz.

| Flop (default) / comb | PicoRV32 | eduBOS5 2-state |
|---|---|---|
| Fmax, openXC7 v1.0.0 | 151.9 / 165.4 MHz | 138.6 / 149.0 MHz |
| Fmax, Vivado 2026.1 estimate | **238.0 / 231.0 MHz** | 205.7 / 197.2 MHz |
| Vivado critical path, comb | `mem_addr` -> CSR read mux -> instruction decode | RAM -> ALU, as with the flop |
| SOC LUT / FF, Vivado | 1038 / 714, 1061 / 681 | 975 / 755, 990 / 722 |
| Co-simulation result at | 667.2 / 664.4 µs | 389.5 / 386.7 µs |

- **The critical path tells, not the Fmax figure.** Without the flop, PicoRV32's worst path runs through the read mux: it decodes the read data in the same cycle, and the flop kept that path off. eduBOS5 registers the read data first; its worst path stays RAM -> ALU.
- **The figures alone are noise.** Both PicoRV32 runs met 220 MHz, so Vivado stopped optimising: lower bounds, and the 7 MHz gap proves nothing. eduBOS5's 8.5 MHz drop is on a path the change did not touch: place-and-route variation. The openXC7 rise on both is within nextpnr's build-to-build wobble.
- **The CSR's registers model peripherals well:** each stands in for a peripheral on the bus, typically flopped at its output, as here.
- The comb read saves 33 FF (the 32-bit read data and ready) and costs up to 23 LUT.
- Both pass the co-simulation, under 1% sooner: the PCIE link sets the pace, not the CSR accesses.
- Same setup as the table above. The default stays the flop.

## RV32M: multiply and divide (`PLUS_HW_MUL`)

`PLUS_HW_MUL=1` adds the M extension: `mul`, `mulh`, `mulhsu`, `mulhu`, `div`, `divu`, `rem`, `remu`. Build the firmware with `-march=rv32im` (and `-mabi=ilp32`); with `PLUS_HW_MUL=0` keep `-march=rv32i`.

**Constant time.** Each M instruction takes the same clocks for any operands, so a multiply or divide leaks no secret through timing. On RV32I, libgcc's shift-and-add loops do (X25519, Poly1305). The instruction stays in `EXECUTE` for a fixed count, then retires in `FETCH_INSTR` like an ALU one. Only a store the bus holds adds clocks, as for any instruction.

| Clocks per instruction | 2-state | 3-state |
|---|---|---|
| `mul`, `mulh`, `mulhsu`, `mulhu` | 5 | 6 |
| the same, `USE_MUL17=1` | 8 | 9 |
| the same, reusing the last product | 3 | 4 |
| `div`, `divu`, `rem`, `remu` | 36 | 37 |

**Product reuse (mul/mulh fusion).** gcc builds a 32x32->64 multiply as `mul lo, a, b` and `mulh hi, a, b`. Both need the same 64-bit product, so the multiplier keeps it: a multiply with the same `rs1` and `rs2` register numbers as the last full one, neither register written since, takes 3 clocks (3-state 4), not 5 (`USE_MUL17`: 8). `mul` and `mulh` both form the signed x signed product (the low word is the same for any signedness), `mulhsu` and `mulhu` their own; a high word reuses only a product of its own kind, a `mul` any. The match is on register numbers and on writes to them, never on values: the clocks depend on the code, not on the data, so constant-time code stays constant time. The cost: 24 flip-flops (the kept product's 2 register numbers, kind and valid bit, the instruction's own 2 register numbers and match bit) and four 5-bit compares. X25519 (wireguard-fpga `x25519.c`, gcc `-Os`): 6.1% fewer clocks.

**Multiply: one 33x33 product.** One signed 33x33 multiply covers all four: each operand is sign- or zero-extended by `funct3`. Plain RTL in the DSP template: operand, product and output registers, one clock enable, no reset. Clocks: 1 to load `rs1_reg`/`rs2_reg`, 3 in the multiplier, 1 to retire. Gowin takes it in one MULT36X36, all three registers inside.

**`USE_MUL17=1`: 4 partial products, for a 25x18 DSP.** Split into 17-bit halves (low unsigned, high signed), the 4 partial products go through one DSP (Xilinx DSP48E1: 25x18), one per clock, and its post-adder sums them: `p1 = al*bl`, `p2 = (p1 >>> 17) + al*bh`, `p3 = p2 + ah*bl`, `p4 = (p3 >>> 17) + ah*bh`. The adder's Z input is 0, P or P >>> 17 (OPMODE Z = `000`, `010`, `110`; ALUMODE `0000`), so the sum needs no fabric adder. The low 17 bits of `p1` and `p3` are kept as they shift out; the product is `{p4[29:0], p3[16:0], p1[16:0]}`. The RTL has the DSP's registers: A, B, M, OPMODE and P. Clocks: 1 to load `rs1_reg`/`rs2_reg`, 4 to issue, 2 more for the M and P registers, 1 to retire.

**Divide: restoring, 32 steps.** One quotient bit per clock on the magnitudes, always 32 steps, then the signs. The ISA's corner cases need no special path: divide by 0 gives quotient all ones and remainder the dividend; `INT_MIN / -1` gives `INT_MIN`, remainder 0.

**Which multiply.** The CPU alone, 3-state, `PLUS_COUNTERS=1`, out of context: Vivado 2026.2 on xc7a200t-2 (target 250 MHz), Gowin EDA 1.9.12.04 synthesis on the GW2AR-18.

| | 33x33 (default) | `USE_MUL17=1` |
|---|---|---|
| clocks per multiply, 2-state / 3-state | 5 / 6 | 8 / 9 |
| Xilinx: DSP48E1, LUT, FF | 4, 1287, 855 | 1, 1351, 841 |
| Xilinx: the multiply's worst path | 209 MHz: DSP to DSP cascade, no M register | over 250 MHz (+0.08 ns) |
| Gowin: DSP, LUT, ALU, FF | 1 MULT36X36, 1649, 323, 754 | 1 MULTALU36X18, 1751, 367, 874 |

- **Gowin: the 33x33.** All its registers go into the MULT36X36, and it is 3 clocks faster.
- **Xilinx: `USE_MUL17=1` for 250 MHz.** Vivado splits the 33x33 into 4 DSP48E1 and leaves the M register out: 209 MHz. The 17-bit path takes one DSP48E1; Vivado keeps the A, B and P registers in it and builds the shifted-P sum in fabric. The 2-state core tops out near 205 MHz on its own paths, so there either multiply fits.
- **Most of the LUTs are the divider:** a 34-bit subtractor, and negations for the signs.

Checks:

| Check | Result |
|---|---|
| [`sim/run-muldiv.sh`](sim/run-muldiv.sh): 8 instructions on 16x16 corner pairs (0, ±1, ±2, `INT_MIN`, `INT_MAX`, ...) and 20,000 random pairs, against a reference; both cores, stores answered at once or held at random (`STORE_WAIT`), Verilator | 0 errors; with stores answered at once, a multiply takes exactly 5 (3-state 6) clocks, a divide 36 (37) |
| the same, Icarus, 500 random pairs | 0 errors, same clocks |
| product reuse, in the same runs: per vector, 10 more multiplies that must reuse (`mul` after `mulh`, after another kind, `rd = x0`) or must not (other kind, `rd = rs1`, `addi` or `lw` to `rs2`), against the reference | 0 errors; each takes exactly the hit (3) or the miss (5) clocks (3-state 4 or 6) |
| riscv-formal, `MUL=1 LEGAL=1`, all checks, bound 16, with product reuse | 52 pass, both cores |
| riscv-formal, `MUL=1 LEGAL=1 DEPTH=44`, the 8 M `insn` checks | 8 pass, both cores (2 to 17 s each) |
| riscv-formal, `LEGAL=1`, `PLUS_HW_MUL=0` | 44 pass, both cores |
| `run-leq.sh`, `PLUS_HW_MUL=0` against the RTL without RV32M | PASS, both cores: 79,377 (3-state 79,341) `$equiv` cells proven, the whole design |
| `USE_MUL17=1`: `sim/run-muldiv.sh`; riscv-formal, `MUL=1 MUL17=1 LEGAL=1` (stores held too), and the 8 M `insn` checks with `DEPTH=44` | 0 errors, a multiply in exactly 8 (3-state 9) clocks, a reuse hit 3 (4); 52 and 8 pass, both cores |

riscv-formal runs with `RISCV_FORMAL_ALTOPS`: for M, the core returns riscv-formal's stand-in results (sum or difference XOR a constant). So it checks decode, operands, timing, write-back and the PC, not the arithmetic: a SAT solver cannot prove a 32-bit multiplier or divider in reasonable time. The arithmetic is the simulation's job. `MODE=cover` shows a multiply retires within bound 16, a divide only within 44: at 16 the divide checks pass without being exercised. A test of the test: a wrong stand-in for `div` or `mulhu` fails its check.

## `PLUS_RTOS`: what FreeRTOS needs

`PLUS_IRQ=1` adds what FreeRTOS's RISC-V port uses, and no more. A task yields with `ecall`; the tick is the timer interrupt; the kernel saves `mepc` and `mstatus` per task and switches with `mret`. The project's setting is `PLUS_RTOS` in `edubos5_pkg` (0), the default of the core's `PLUS_IRQ`; a SoC or a bench sets that.

| Added | What it does |
|---|---|
| Zicsr | `csrrw`, `csrrs`, `csrrc` and the `i` forms, on the CSRs below; a counter read (`PLUS_COUNTERS`) as before; any other CSR reads 0 and ignores writes (`mhartid`: hart 0) |
| `mstatus` | `MIE`, `MPIE`; `MPP` reads 3: machine mode only |
| `mie`, `mip` | `MTIE`/`MTIP` (bit 7) and `MEIE`/`MEIP` (bit 11); `mip` shows the inputs `irq_timer`, `irq_ext`, registered |
| `mtvec` | the handler's address, direct mode: every trap goes there |
| `mepc`, `mcause` | where from and why: `ecall` (11), or an interrupt (`0x8000_0007` timer, `0x8000_000B` external). `mcause` is read only |
| `ecall`, `mret` | into the handler, and back. `wfi` is a NOP; `ebreak` still halts |

**Traps.** An interrupt is taken in place of the instruction in `EXECUTE`, in its 1st clock: never in the middle of a multiply, a divide or a halt, nor while the store before it still waits. That instruction does nothing, and runs after `mret` (`mepc` = its address). An `ecall` traps the same way. The CSRs, the trap entry and `mret` all act at the edge that ends `EXECUTE`: one place, so a trap is precise. The external interrupt wins over the timer, as the privileged spec orders them. `irq_timer` and `irq_ext` are levels, high until the handler clears their source.

**Off the critical path.** A trap or `mret` jumps as `jal` does: `pc_imm_reg` holds `mtvec` or `mepc`, so the `next_pc` mux, on the instruction address path, gets no new input. A CSR read is written back through the counters' path, as a `LW`: no new input on the register file's write mux either. Taking an interrupt is a few gates from flops (`mip`, `mie`, `mstatus`, the state), never from an input such as `dmem_rdy`: it feeds the decode.

**Not added:** `mtval`, `mscratch`, vectored `mtvec`, traps on an illegal or misaligned instruction, `minstret` that skips trapped instructions. FreeRTOS does not use them. riscv-formal runs without it (its RVFI shows no traps).

Cost in eduSOC (3-state, RV32M, counters), Gowin EDA 1.9.12, GW2AR-18, `irq_*` driven:

| eduSOC | LUT | FF | `clk_108` Fmax |
|---|---|---|---|
| `PLUS_RTOS=0` | 5094 | 2512 | 111.5 MHz |
| `PLUS_RTOS=1` | 5249 (+155) | 2588 (+76) | 116.7 MHz |

Fmax moves by place-and-route noise. Both meet 108 MHz. This is the core's share; with the machine timer and its CSR: [6.build, Interrupts](https://github.com/chili-chips/eduBOS5/blob/main/6.build/README.md#interrupts-plus_rtos).

| Check | Result |
|---|---|
| [`5.sim/1.core/run-rtos.sh`](https://github.com/chili-chips/eduBOS5/blob/main/5.sim/1.core/run-rtos.sh): every Zicsr form, `ecall`, `wfi`, `mret`, and a loop of adds, multiplies, stores, loads and branches under hundreds of random timer and external interrupts, whose sums must match; both cores, `USE_BRAMRF`, stores held at random (`STORE_WAIT`); JanusHDL, Verilator, Icarus | PASS |
| mutations: `mepc` one instruction on; an interrupt in any `EXECUTE` clock; `mstatus.MIE` not cleared on a trap; `csrrw` written back as an `LH` | each caught |
| `run-leq.sh`, `PLUS_IRQ=0` against the RTL without `PLUS_RTOS`: every eduBOS5 configuration and `eduSOC_top` | PASS. `PLUS_RTOS` adds 2 bits to `instr_decode_reg`, so the other 12 are paired by hand: `LEQ_EXTRA` with `equiv_add -try \instr_decode_reg_gold \instr_decode_reg_gate[11:0]` |

## `PLUS_CFU`: custom instructions

`PLUS_CFU=1` sends the `custom-0` opcode (`0001011`) to a unit outside the core, as [CFU Playground](https://github.com/google/CFU-Playground) does for VexRiscv. Any R-type word: the unit decodes `funct7` and `funct3` itself. GCC writes one with `.insn r CUSTOM_0, funct3, funct7, rd, rs1, rs2`. Lab 22 step 4 builds a MAC unit on it ([`mac_cfu.sv`](https://github.com/chili-chips/eduBOS5/blob/main/2.rtl/1.lib/nn/mac_cfu.sv)).

| Port | Fields | |
|---|---|---|
| `cfu_req` (out) | `vld`, `funct7`, `funct3`, `rs1`, `rs2` | from flops only; held, with the core in `EXECUTE`, until `rdy` |
| `cfu_rsp` (in) | `rdy`, `dat` | one clock: done; `dat` goes to `rd` |

Clock by clock, in the 3-state core:
1. `WAIT4REGS`: `rs1` and `rs2` are read.
2. `EXECUTE` 1: they load into `rs1_reg`, `rs2_reg`; `funct7`, `funct3` into the request's own flops.
3. `EXECUTE` 2 on: `vld`, until the unit says `rdy`. Its `dat` goes into the load data register.
4. `FETCH_INSTR`: `rd` written, as a load's word (`funct3` forced to `LW`). The write-back mux gets no new input.

An instruction with a 2-clock unit takes 6 clocks, 3 more than an `add`. The request waits for a store before it, so a unit never answers a stalled core. An interrupt (`PLUS_RTOS`) comes only in `EXECUTE` 1, before any request.

Retired, a `custom-0` reports `rs1`, `rs2` used and `rd` written on RVFI, as any R-type instruction. In eduSOC it is `PLUS_CFU` of [`soc_cpu.EDUBOS5.sv`](https://github.com/chili-chips/eduBOS5/blob/main/2.rtl/3.eduSOC/soc_cpu.EDUBOS5.sv), 0 there: lab 22 step 4 sets it. It costs 89 LUTs and 7 flops in the core (Gowin, eduSOC); `PLUS_CFU=0` costs none.

| Check | Result |
|---|---|
| riscv-formal, `CFU=1 LEGAL=1 STORE_WAIT=1 EXTRA=1 NO_SYSTEM=1`: the unit answers any value after any number of clocks; the wrapper asserts that a retired `custom-0` writes the last answer to `rd` and moves the PC by 4 | 2-state: 48 pass. 3-state: liveness and hang pass; with `MUL=1 COUNTERS=1`, the 54 others pass. Inverted, the `rd` assertion fails: it is reached |
| the lab's benches (`1.labs/22.soundmind/LAB_4---MacInstruction/2.sim/run-sim.sh`): the unit alone, 2,000 random requests; the chip with both programs, every `mac4` against the C | PASS |
| `run-leq.sh`, `PLUS_CFU=0` against the RTL without it: the gold gets the new package and the two ports, `cfu_req` tied to 0 | PASS: the 5 core configurations of the lint, the 2- and 3-state ones among them |

## `PLUS_RVC`: compressed instructions

`PLUS_RVC=1` adds RV32C, the 16-bit instructions, to the 3-state core. `rvc_expand` ([`edubos5_pkg.sv`](edubos5_pkg.sv)) turns each into its 32-bit twin, a table over typed 16-bit formats. It runs beside the decoder, not in front of it: `rvc_rs1` and `rvc_rs2` take the register numbers straight from the 16-bit fields, x0 aside (`rvc_rs1_x0`, `rvc_rs2_x0` clear the register file's read instead), `rvc_decode` the opcode decode from the instruction's group, and the expanded word ends at the instruction register. A reserved one expands to 0; the core halts on it (`rvc_ill`). Firmware: `-march=rv32imc`. `PLUS_RVC=0` (default): no logic, the same core (LEQ).

The PC counts halfwords: a jump may go to any 2-byte address, `mepc` keeps bit 1, and with `PLUS_IRQ` `misa` reads I, C (and M). The IMEM holds halfwords ([`imem.sv`](https://github.com/chili-chips/eduBOS5/blob/main/2.rtl/2.eduBOS5/imem.sv) with `PLUS_RVC=1`): port A reads `h`, port B `h+1`, so the 32 bits from any 2-byte address come in one read. So every instruction, 16-bit or 32-bit, at any halfword, in sequence or after a jump, takes the clocks of its 32-bit twin. A load or a UART write takes both ports, on the word's two halves; the same block RAMs as with words (16 DPB, 8 RAMB36). With eduSOC's instruction cache (`PLUS_ICACHE`, `ICACHE_WORDS`), IMEM's top 4 KB hold the cache's lines: a fill writes both halves, as the UART does, and the fetch from SDRAM reads its line's slot ([lab 18](https://github.com/chili-chips/eduBOS5/blob/main/1.labs/06.CPU123/LAB_18---ICache/README.md)).

In eduSOC: `PLUS_RVC_BUILD` in [`soc_pkg.sv`](https://github.com/chili-chips/eduBOS5/blob/main/2.rtl/3.eduSOC/soc_pkg.sv), off. On, `6.build/Makefile` adds `c` to `-march`, and the examples' `imem.hex` come in halfwords. A trap handler is `aligned(4)`: `mtvec` takes a word address.

| | `PLUS_RVC=0` | `PLUS_RVC=1` |
|---|---|---|
| Gowin, the core in eduSOC (synthesis) | 2127 LUT, 323 ALU, 922 FF | 2435 LUT, 355 ALU, 927 FF |
| Gowin, eduSOC (GW2AR-18, needs 108 MHz) | 113.9 MHz; 8789 LUT, 1446 ALU, 6040 FF | 110.1 MHz; 9266 LUT, 1476 ALU, 6045 FF |
| Xilinx OOC, xc7a200t-2 at 4 ns, eduSOC's `soc_cpu` (the core and IMEM) | WNS -0.79 ns; 1525 LUT, 1022 FF | ❌ WNS -1.39 ns (about 186 MHz); 1704 LUT, 1032 FF |
| code (`.text`, `-Os`): `main`, `tetris`, `tetris_rtos`, `freertos`, `voice` | 1116, 10264, 15572, 6800, 3956 bytes | 884, 7804, 11852, 4996, 3540: 11 to 27% less |
| clocks: `voice`, one frame; `freertos`: tick, yield switch, tick switch | 30627; 566, 474, 701 | 30624; 566, 474, 701 |

The programs print the same, apart from the clocks, and run as fast: TetriSaraj draws its title line in the same clock.

**The register numbers.** The IMEM data comes in `WAIT4REGS`, which also reads the register file. Without C, the IMEM output is the register file's read address. With C, `rvc_rs1` picks it from the 16-bit fields first: the 5-bit field, the 3-bit one (x8-x15) or sp, by the quadrant and one `funct3` bit (`rvc_rs1_src`). x0 is not among them: `c.li` and `c.mv` read it as rs1, `c.beqz` and `c.bnez` as rs2. `rvc_rs1_x0` and `rvc_rs2_x0` tell those beside the address, and clear the read register (`rs1_x0`, `rs2_x0` of [`edubos5_rf.sv`](edubos5_rf.sv)), after the RAM. Gowin's worst path is now a load address into the halfword IMEM (+0.17 ns); IMEM to the register file is off the list, and so is the ALU to the register file write (`rd_early`). Xilinx's worst paths, near -1.4 ns: the fetch address `pc + 1` and a load address, into the halfword IMEM. 250 MHz with C would take a clock more: a fetch buffer in front of `WAIT4REGS`, 1 clock more on each taken jump.

| Check | Result |
|---|---|
| riscv-formal, `RVC=1 LEGAL=1` (3-state) | 69 of 69, the 25 compressed `insn` checks among them; `MUL=1 COUNTERS=1`: 77 |
| [`tb_rvc.sv`](https://github.com/chili-chips/eduBOS5/blob/main/5.sim/1.core/tb_rvc.sv) (`run-rvc.sh`): a 32-bit instruction across words, jumps onto 2-mod-4 addresses (16-bit and 32-bit), `c.jr` back to one, `ecall` and `mret` there, two 16-bit ones in a word, a jump to IMEM's last halfword and back, `misa`, `c.beqz` and `c.bnez` whose offset bits name a register that is not 0, `c.jal` and `c.jalr` linking to `pc + 2`; the results and the clocks between retirements | PASS: JanusHDL, Icarus, Verilator |
| every 16-bit pattern: `rvc_decode`, and `rvc_rs1`, `rvc_rs2` with `rvc_rs1_x0`, `rvc_rs2_x0`, against `rvc_expand` (Verilator) | the same for all 28,823 legal ones of 65,536 |
| eduSOC bench, Verilator: `voice`, `irq`, `freertos`, `tetris` (`TETRIS_SHORT`), built with C | PASS, the same output as without |
| [`tb_imem.sv`](https://github.com/chili-chips/eduBOS5/blob/main/5.sim/3.blocks/tb_imem.sv) (`run-imem.sh`): `imem.sv` in words and halfwords, every word's initial value, random fetches at any alignment, loads, UART writes | PASS: JanusHDL, Icarus, Verilator. Planted: port B at `h`, or the write halves swapped: FAIL |
| planted: `c.li`'s rs1 not cleared (`rvc_rs1_x0`) | `tb_rvc` fails; riscv-formal `insn_c_li` and `reg` fail |
| planted: `c.beqz`, `c.bnez` compare with the register read, not x0 (`rvc_rs2_x0`) | `tb_rvc` fails (both branches not taken); riscv-formal `insn_c_beqz`, `insn_c_bnez` and `reg` fail |
| planted: the link address always `pc + 4`, also after a 16-bit `c.jal` or `c.jalr` (`link_addr`) | `tb_rvc` fails (`pc + 4` stored); riscv-formal `insn_c_jal`, `insn_c_jalr` fail |
| planted: `c.sw` offset bits 2 and 6 swapped (`sw_off`) | `tb_rvc` fails; riscv-formal `insn_c_sw` fails |
| planted: `rvc_ill` never set | riscv-formal `ill` fails; `tb_rvc` passes (it runs no reserved instruction) |
| `run-leq.sh`, `PLUS_RVC=0` against the core without it | PASS: the 10 core configurations of the lint |

## `imem_rdy`: a fetch that waits

The 3-state core takes the fetched word at the end of `WAIT4REGS`. `imem_rdy` low holds it there: the address stays. The register file and the instruction flops load in each clock of `WAIT4REGS` (`rf_re`), and the last load counts. So `imem_rdy` steers only the state, not the load enable of some 100 flops: a cache's hit logic stays off their path. `imem_vld` says the core takes the word this clock. eduSOC's instruction cache (`PLUS_ICACHE`, [lab 18](https://github.com/chili-chips/eduBOS5/blob/main/1.labs/06.CPU123/LAB_18---ICache/README.md)) holds it low on a miss. IMEM keeps it at 1, and no clock is lost: the same core (LEQ). The 2-state core reads the word in `EXECUTE`, straight from the RAM: it cannot wait, and `imem_rdy` goes unused.

| Check | Result |
|---|---|
| riscv-formal, the 3-state configurations of the CI, `imem_rdy` free (`EDUBOS5_IMEM_WAIT` in [`rvfi_wrapper.sv`](formal/rvfi_wrapper.sv)) | PASS: `LEGAL` 44, `MUL` 52, `MUL17` 52, `BRAMRF` 44, `RVC` 69, `DEPTH44` 8 |
| the core benches ([`sim/`](sim)), 3-state: an IMEM that holds `imem_rdy` low one clock in four, at random, with a junk word | PASS: `run-halt`, `run-muldiv`, `run-rtos`, `run-rvc` (JanusHDL, Verilator; `tb_rvc` Icarus too) |
| planted: the fetch ignores `imem_rdy` | `tb_rvc` and every 3-state `tb_halt` run fail. riscv-formal cannot see it: its IMEM gives any word |
| `run-leq.sh`, eduSOC's `soc_cpu` (the core and IMEM) with `PLUS_ICACHE=0` against the core before: `imem_rdy` is 1 there | PASS: 3359 of 3359 proven |

## Watching the CPU in WaveCrux

[WaveCrux](https://github.com/Ferrite-Engineering/wavecrux) by Ferrite Engineering disassembles each retired instruction, and its RVFI Commit Inspector replays and cross-checks the whole run. Both read RVFI, the [riscv-formal](https://github.com/YosysHQ/riscv-formal) interface: standard `rvfi_*` signals a core raises once per retired instruction.

eduBOS5 and PicoRV32 have RVFI outputs with `` `define RISCV_FORMAL `` (simulation and formal only); [`wavecrux/soc_cpu_view.sv`](wavecrux/soc_cpu_view.sv) shows them under the standard names, whichever the CPU:

```sh
cd 5.sim
make run SIM_GEN=1 USRSIMOPTS="--define DUMP_VCD --define DUMP_SOC_CPU"   # -> tb.vcd + tb.x1g1.direct.fst, signals under tb.cpu_view
```

Then open [`5.sim/tb.x1g1.direct.RISCV-ISA.wavecrux`](../../../../5.sim/tb.x1g1.direct.RISCV-ISA.wavecrux) in WaveCrux 1.0.1 or later: rows, decoder and inspector come bound.

In eduBOS5, the halt bench shows the same views: `make -C 5.sim waves` there runs it with the view (`WAVES=1`) and writes its session, [`tb_halt.RISCV-ISA.wavecrux`](https://github.com/chili-chips/eduBOS5/blob/main/5.sim/5.wavecrux/tb_halt.RISCV-ISA.wavecrux).

The pictures below are of the firmware run above. **The decoded instructions** (View -> Toggle Transactions Panel). eduBOS5 leaves reset at PC 0, sets the stack, jumps to `main` at `0x904` and builds its frame:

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
- eduBOS5 has no traps or interrupts (without [`PLUS_RTOS`](#plus_rtos-what-freertos-needs)), and runs in machine mode: `rvfi_trap`, `rvfi_halt`, `rvfi_intr` stay 0. A `SYSTEM` instruction halts the core and does not retire, except a counter read (`PLUS_COUNTERS=1`), which retires as a `LW` would.
- The decoder row on the waveform shows only a tick per instruction, because WaveCrux gives each one zero width. Read the disassembly in the Transactions panel.

To set it up by hand, on another VCD:
1. Display format: right-click a value in the Value column -> Display Format -> Hexadecimal.
2. Decoder: Ctrl+Shift+D -> RISC-V Instruction Trace; bind `clk`, `instruction`, `valid`, `pc` to `rvfi_clk`, `rvfi_insn`, `rvfi_valid`, `rvfi_pc_rdata`; XLEN 32, no extensions.
3. Inspector: View -> Toggle Stage Panel -> Add Widget -> Instrument -> RVFI Commit Inspector. Click the widget, then bind the `rvfi_*` signals one by one in Signal Bindings (Auto-Bind does not find them yet). Bind `rvfi_order` too, or the Commits list stops after two rows.

### A retirement before reset, seen only in simulation

Martin Fink (Ferrite Engineering) caught it with WaveCrux's checks on a Verilator capture: a retirement at time 0 with `rvfi_order` 0, then the first real instruction with `rvfi_order` 0 again. The order and control-flow checks flag it.

It is not the core: reset puts the FSM in `EXECUTE`, which does not retire. But before the first clock, reset has not acted yet:
- The asynchronous reset acts on a falling edge of `arst_n`. A reset already low at time 0 has no edge, so it acts at the first clock (Icarus, Verilator). JanusHDL takes the X to 0 of `arst_n` at time 0 for an edge: its reset has acted by 2 ns.
- Until then, flip-flops hold their power-up value. Verilator (2-state) starts them at 0 with `SEED=off`, which encodes `FETCH_INSTR`, the state that raises `rvfi_valid`; with a random seed (the default of `run-power-up.sh`) at random values. Icarus and JanusHDL (4-state) start them at X.

| | Icarus (4-state) | JanusHDL (4-state) | Verilator, `SEED=off` (2-state, 0) | Verilator, a random seed |
|---|---|---|---|---|
| time 0 to 5 ns, before the first clock | `state` X, `rvfi_valid` X, `rvfi_order` X | X at 0 ns; from 2 ns as after the reset | `state` `FETCH_INSTR`, `rvfi_valid` 1, `rvfi_order` 0 | random: `state` may be no state of the FSM (e.g. `111`), `rvfi_order` any |
| after the first clock, reset acts | `state` `EXECUTE`, `rvfi_valid` 0 | the same | the same | the same |

Both cores behave the same. Hardware does not: an asynchronous reset acts as soon as it is low. To see it (Icarus runs after sv2v, which converts the `unique if` Icarus cannot read):

```
bash sim/run-power-up.sh
```

**Lesson:** a trace check sees the simulator as well as the core; check a finding against the RTL before blaming the core, and read an RVFI trace from the end of reset.

## riscv-formal: every instruction against the ISA

[riscv-formal](https://github.com/YosysHQ/riscv-formal) checks a core through its RVFI outputs. For each RV32I instruction, with any operands and any history, the retired record must match the ISA. Other checks span instructions: register values (`reg`), the PC chain (`pc_fwd`, `pc_bwd`), unique order, causality, illegal instructions (`ill`), and a cover that two instructions retire.

```bash
RISCV_FORMAL=<riscv-formal clone> bash formal/run-riscv-formal.sh 0          # 2-state, any code
RISCV_FORMAL=<riscv-formal clone> LEGAL=1 bash formal/run-riscv-formal.sh 1  # 3-state, legal code
RISCV_FORMAL=<riscv-formal clone> ALIGNED=1 bash formal/run-riscv-formal.sh 1  # 3-state, aligned only
RISCV_FORMAL=<riscv-formal clone> EXTRA=1 NO_SYSTEM=1 LEGAL=1 bash formal/run-riscv-formal.sh 0  # + liveness, hang, memory model
RISCV_FORMAL=<riscv-formal clone> LEGAL=1 DEPTH=32 bash formal/run-riscv-formal.sh 0  # deeper bound (default 16)
RISCV_FORMAL=<riscv-formal clone> MODE=cover bash formal/run-riscv-formal.sh 0 "" "ill_ch0 insn_add_ch0"  # is each check exercised?
RISCV_FORMAL=<riscv-formal clone> MUL=1 LEGAL=1 bash formal/run-riscv-formal.sh 0  # RV32IM (PLUS_HW_MUL=1)
RISCV_FORMAL=<riscv-formal clone> MUL=1 MUL17=1 LEGAL=1 bash formal/run-riscv-formal.sh 0  # the same, USE_MUL17=1
RISCV_FORMAL=<riscv-formal clone> HALT=1 LEGAL=1 bash formal/run-riscv-formal.sh 0  # halt free: stopped between any two instructions
RISCV_FORMAL=<riscv-formal clone> CFU=1 LEGAL=1 bash formal/run-riscv-formal.sh 0  # PLUS_CFU=1: custom-0 to a free unit
RISCV_FORMAL=<riscv-formal clone> RVC=1 LEGAL=1 bash formal/run-riscv-formal.sh 1  # PLUS_RVC=1: RV32C
```

- `LEGAL=1` is two halves, each settable alone: `ALIGNED=1` (natural alignment, word-aligned targets) and `LEGAL_STORES=1` (stores have a legal `funct3`).
- `EXTRA=1` adds `liveness`, `hang`, `causal_mem` and `causal_io`. `NO_SYSTEM=1` keeps SYSTEM and unknown opcodes out of IMEM, which the first two need (see below).
- `DEPTH=<n>` sets the bound of the standard checks.
- `MUL=1` checks RV32IM with `PLUS_HW_MUL=1` ([RV32M](#rv32m-multiply-and-divide-plus_hw_mul)).
- `CFU=1` checks `PLUS_CFU=1`: the unit is free in the wrapper ([`PLUS_CFU`](#plus_cfu-custom-instructions)).
- `RVC=1` checks `PLUS_RVC=1` (3-state only): isa `rv32ic` and riscv-formal's compressed checks; `LEGAL=1` then allows 2-byte aligned jump targets ([`PLUS_RVC`](#plus_rvc-compressed-instructions)).
- `MODE=cover` asks whether each check's cover statement can be reached at all. A FAIL there means the check is never exercised, so its PASS in the normal run proves nothing.

Two files set it up:

- [`formal/rvfi_wrapper.sv`](formal/rvfi_wrapper.sv): free instruction and data memory, connected as a SoC does. A synchronous IMEM, and `dmem_rdy` answers a read in its request clock (a memory that is always ready) or any clock after it (eduSOC's DMEM), never with no read pending. A store is answered in its request clock; `STORE_WAIT=1` lets `dmem_rdy` hold it for any number of clocks.
- [`formal/checks.cfg`](formal/checks.cfg): RV32I, bounded to 16 clocks (about 7 instructions), ABC `bmc3`. Z3 replays a failure into a VCD.

Results, 44 checks. Each run takes 9 to 14 s, with 12 checks in parallel:

| Code | 2-state | 3-state |
|---|---|---|
| any | 31 pass, 13 fail | 29 pass, 15 fail |
| legal and aligned (`LEGAL=1`) | 44 pass | 44 pass |
| aligned only (`ALIGNED=1`) | 44 pass | 39 pass, 5 fail |
| legal stores only (`LEGAL_STORES=1`) | 31 pass, 13 fail | 31 pass, 13 fail |
| `EXTRA=1 NO_SYSTEM=1 LEGAL=1` | 48 pass | 48 pass |
| `LEGAL=1 COUNTERS=1` (`PLUS_COUNTERS=1`: counter reads retire among the rest, and an assertion in `edubos5.sv` checks each value) | 44 pass | 44 pass |

The failures are expected:
- **Misaligned load, store or jump target.** The ISA requires a trap, and eduBOS5 has none. It uses the aligned word, or drops the low PC bits. This fails all 6 branches, `JAL`, `JALR`, `LH`, `LHU`, `LW`, `SH` and `SW`.
- **3-state only: all five loads.** A store with an illegal `funct3` retires as a no-op, but makes a bus read. Its `dmem_rdy` reaches the next load's `EXECUTE`, which skips `LOAD_DATA` and loads a stale word. That is [Found by formal](#found-by-formal) item 1, found again by another method. With any code it shows on `LB` and `LBU` only: `LH`, `LHU` and `LW` already fail for misalignment. `ALIGNED=1` separates the two causes and shows it on all five. The 2-state core shows no such load failure, up to a 32-clock bound.

`LEGAL=1` assumes the code GCC emits: legal store encodings, natural alignment. With it, every check passes on both cores, within the 16-clock bound.

**A test of the test.** An injected XOR bug (bit 0 flips when bit 5 of `rs1` and bit 9 of the 2nd operand are both 1) is caught by `insn_xor` and `insn_xori` in seconds; `insn_add` still passes.

**Liveness, hang and the memory model** (`EXTRA=1`). `liveness` and `hang` fail with any code: a `SYSTEM` instruction or an unknown opcode (an all-zero word included) halts eduBOS5 in `EXECUTE` without `rvfi_halt`. With `NO_SYSTEM=1` both pass on both cores. riscv-formal turns on `RISCV_FORMAL_FAIRNESS` for those two checks, and the wrapper then answers every read on the next clock. `causal_mem` and `causal_io` pass with any code, both cores.

**`ill` passes, but is not exercised.** It needs an illegal instruction to retire, and eduBOS5 never retires one: it decodes an unknown opcode as `SYSTEM` and halts. With `MODE=cover`, its cover statement is unreachable within the bound on both cores (`ill_ch0` FAIL), while an ordinary check's, such as `insn_add`, is reached (PASS). So `ill`'s PASS says nothing either way.

**Deeper bounds** (`DEPTH=`). With legal code, all 44 checks also pass at bounds 24 and 32 on both cores (bound 32: 78 s for the 2-state core, 415 s for the 3-state core). Ferrite reports all but `reg` and `cover` passing at 48.

<a id="3-state-timing-no-multicycle-paths"></a>

## 3-state timing: no multicycle paths

The 3-state core loads what `EXECUTE` needs into registers at the end of `WAIT4REGS` (`rf_re`), so every path is 1 clock:

- the register file reads: LUT RAM with read registers (`edubos5_rf.sv`, `PLUS_RD_REG`);
- the instruction word and its opcode decode (`instr`, `instr_dec`).

The SYSTEM instructions (counter and CSR reads, `ecall`, `mret`, `wfi`) are told apart in `EXECUTE`, from `instr`: that decode is off the fetch path. No multicycle constraint, nothing to prove about one, and a tool without `set_multicycle_path` (nextpnr) times the core right.

Vivado may put a 32-word RAM with registered reads in block RAM, 2 RAMB18 with a 2 ns clock-to-out: 250 MHz missed by 1.4 ns. `edubos5_rf.sv` asks each tool for LUT RAM: `ram_style` (Vivado, Yosys), `syn_ramstyle` (Gowin).

| 3-state core | Vivado, xc7a200t-2, 4 ns, OOC | Gowin GW2AR-18 |
|---|---|---|
| WNS / Fmax | +0.078 ns (255 MHz); +0.102 ns with `ExtraTimingOpt`, `AggressiveExplore` | eduSOC 111.4 MHz (108 needed) |
| worst path | `instr` -> the shifter register, 5 LUTs | `instr_decode.JALR` -> the ALU -> the register file's write data, 7 levels, +0.28 ns |
| CPU LUT (incl. LUT RAM) / FF | 1250 (44) / 928 | 2132 LUT, 323 ALU, 32 RAM16 / 922 Reg |

Vivado: `USE_MUL17=1`, `PLUS_COUNTERS=1`, with the SOC RAM of openPCIE's `soc_top` around it. Gowin: the core with its register file and ALU, from the per-module report of eduSOC's build (`eduSOC_syn_resource.html`), and eduSOC's place and route. The read and instruction registers cost about 106 flip-flops; the 2-state core has none of them.

### Register file in block RAM (`USE_BRAMRF`)

| `edubos5` | `edubos5_rf` | Register file |
|---|---|---|
| `PLUS_3STG=0` | `PLUS_RD_REG=0` | LUT RAM, combinational reads; `USE_BRAM` not looked at |
| `PLUS_3STG=1` | `PLUS_RD_REG=1`, `USE_BRAM=0` | LUT RAM, reads registered on `rf_re` |
| `PLUS_3STG=1`, `USE_BRAMRF=1` | `PLUS_RD_REG=1`, `USE_BRAM=1` | block RAM, reads registered on `rf_re` |

An FPGA with no LUT RAM (GateMate) builds the asynchronous register file from 1,024 flip-flops and two 32-bit 32:1 read muxes. Block RAM reads only on a clock, one cycle late for the 2-state core. The 3-state core already has that cycle: the register file reads in `WAIT4REGS`, as with LUT RAM, so the timing is the same. Writes come in `FETCH_INSTR`, one clock before the next read: no bypass, and the RAM's read-during-write mode does not matter.

GateMate (`synth_gatemate`, the core alone, 3-state):

| | LUT RAM read (default) | `USE_BRAMRF=1` |
|---|---|---|
| `CC_DFF` | 1,490 | 466 |
| `CC_MX4` + `CC_MX2` | 1,101 | 405 |
| `CC_L2T4` + `CC_L2T5` + `CC_LUT1/2` | 555 | 506 |
| `CC_BRAM_20K` | 0 | 2 (one per read port) |

The GateMate figures predate the read registers of the LUT RAM column. GateMate has no LUT RAM: the 3-state core there needs `USE_BRAMRF=1`; with 0, Yosys stops (no LUT RAM for `ram_style`).

## Found by formal

A multicycle proof of the earlier 3-state core (it is in the git history) found two things in eduBOS5 itself:

1. **An illegal store goes unnoticed.** A store with `funct3` 3 to 7 issues a bus cycle without write strobes, which the SOC takes for a read. A CSR or FIFO with read side effects loses data, and the returned `dmem_rdy` makes the next load write a stale value. GCC never emits such a store, but a jump into data or corrupted code does. [riscv-formal](#riscv-formal-every-instruction-against-the-isa) finds it too. **Proposal:** an illegal-instruction trap that rejects unknown opcodes and `funct3` values.
2. **A hidden bus assumption.** In `EXECUTE`, the 3-state core takes any `dmem_rdy` as the answer to the current load and skips `LOAD_DATA` (the FSM's `EXECUTE` branch in `edubos5.sv`). Right only if `dmem_rdy` is a one-cycle pulse answering a pending read: never high before it, never held after. The openPCIE SOC guarantees this (`load_wait` in `soc_top.sv`); an always-ready memory does not, and then loads return stale data. **Proposal:** document this rule at the `dmem_rdy` port and in this README.

**Kept simple: unknown variants of known opcodes.** eduBOS5 halts on an unknown major opcode, but its ALU looks only at `funct3` and bit 5 of `funct7`, so an instruction from a missing extension can run as an RV32I one: with `PLUS_HW_MUL=0`, a `mul` (`funct7` = 1, `funct3` = 0) runs as an `add`. We keep the decoder small. openPCIE's firmware is built for the core it runs on, `-march=rv32im` with `MUL=1` and `rv32i` with `MUL=0` (eduSOC's: `-march=rv32im_zicsr_zicntr`, with `PLUS_HW_MUL=1`), and in openPCIE's co-simulation the ISS halts on every word outside RV32I ([RV32I only](../../../../5.sim/README.md#our-local-vip-improvements)), so code built for the wrong ISA shows up there first.

### Open-source formal tools

| Tool | What it is | Reads declarative SVA? |
|---|---|---|
| Yosys `sat` | built-in SAT solver: BMC and k-induction | no, front end as below |
| Yosys `read_slang` / `read_verilog -formal` | front ends for the tools below | no: immediate asserts, `$past`. The `$changed`/`$stable` rejection is already fixed on sv-elab `main` ([sv-elab#382](https://github.com/povik/sv-elab/pull/382)) |
| ABC (`pdr`, `bmc3`) | model checker on the gate-level netlist; used here | no, takes the netlist |
| SymbiYosys (SBY) + Yices, Z3, Bitwuzla, Boolector | driver around Yosys with SMT solvers or ABC; used here for riscv-formal | only with the commercial Verific front end |
| EQY | equivalence checking with Yosys | no |
| rIC3, AVY, Pono | model checkers on AIGER / BTOR2 netlists | no, take a netlist |
| [EBMC](https://www.cprover.org/ebmc/) | model checker with its own SystemVerilog front end | **yes** |
| [Spot](https://spot.lre.epita.fr/) | library from LRE/EPITA (`ltl2tgba`) that turns temporal formulas into automata; EBMC needs it for unbounded proofs of SVA sequences such as `##2` | not a checker; a helper for EBMC |
| Verilator | simulator, no formal | accepts it, checks it in simulation only |

**Why EBMC:** every other open-source tool reads a Yosys netlist and inherits Yosys's SVA limits. EBMC alone has its own SVA front end: the candidate for proving the declarative assertions as written.

EBMC status here (proofs run on 6.2):
- It proves `$changed |-> $past` both bounded (BMC) and unbounded.
- For `|-> ##2` it gives bounded proofs only. Its unbounded engines need Spot, which is not in Ubuntu's apt.
- It cannot read eduBOS5 yet: it stops at the `default:` of an assignment pattern (`'{TRAP: HI, default: LO}`).

EBMC's sister tools are CBMC (C/C++) and JBMC (Java), for software.

## Future improvement ideas

- **A 3-state core that wins on MIPS, not only breaks even** ([CPU options compared](#cpu-options-compared-the-soc-only)): its critical path is load data -> `rf_wdat` -> register-file write.
- **An illegal-instruction trap**, and a documented `dmem_rdy` rule: see [Found by formal](#found-by-formal), items 1 and 2.
- **A misaligned trap**, so that riscv-formal passes without `LEGAL=1`.

## References

- RISC-V International, [*The RISC-V Instruction Set Manual, Volume I: Unprivileged ISA*](https://riscv.org/specifications/ratified/) -- RV32I, the base integer ISA that eduBOS5 implements.
- [tarik-ibrahimovic/eduBOS5](https://github.com/tarik-ibrahimovic/eduBOS5) -- the original core.
- T. Ibrahimović, N. Osmić, [*eduBOS5: A Case Study in Structured SystemVerilog and PPA Optimization for Resource-Constrained RISC-V FPGA Cores*](https://ieeexplore.ieee.org/document/11183711), Austrochip 2025, pp. 57-60 -- the paper on the core.
- [Ferrite-Engineering/wavecrux](https://github.com/Ferrite-Engineering/wavecrux) -- WaveCrux, the waveform viewer, with its built-in RISC-V instruction-trace decoder.

-----------
#### End-of-Document
