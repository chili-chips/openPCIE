# RISC-V Bare-Metal PCIE Driver

The **open-source driver** of the RISC-V Root Complex: C sources, startup assembly and linker script. It enumerates the link and runs memory transactions as the PCIE host. Build it in [`4.build/sw_build`](../4.build/sw_build) (`make`, or `make VARIANT=switched`).

<div align="center"><img src="../0.doc/3.sw/sw-structure.drawio.png" width="100%" alt="Firmware layers: application, PCIE driver, HAL, register map and startup, talking to the CSR block over the CPU memory bus, then through pcie_top to a direct endpoint or a switch with up to 4 endpoints"></div>

Diagram source: [`0.doc/3.sw/sw-structure.drawio`](../0.doc/3.sw/sw-structure.drawio).

## File Structure

| Directory | Contents |
| :--- | :--- |
| [`common/`](common) | `pcie.c` / `pcie.h`, `start.S`, `sections.lds` - used by both |
| [`RC-direct/`](RC-direct) | `main.c` for one Endpoint, straight RC-to-EP link |
| [`RC-switched/`](RC-switched) | `main.c` for the ASM1184e switch with up to 4 Endpoints behind it - see the [RC-switched README](../2.rtl/3.Bonus--RC-switched.opensource/README.md#2-firmware-the-bring-up-sequence) |
| [`tests/`](tests) | `soc_tx`, `soc_rx`, `soc_cpl`: firmware for the SOC-alone bench, [`5.sim/soc`](../5.sim/soc/run-soc.sh) |

| File | Does |
| :--- | :--- |
| `common/pcie.c`, `common/pcie.h` | HAL and driver: register access, TLP send, Completion wait (with Completion Status and CRS retry), Memory bursts, config read/write helpers, BAR sizing |
| `common/interop.c`, `common/interop.h` | the interoperability and throughput test with an endpoint's DMA, only with `make INTEROP=1` ([below](#5-interoperability-test-with-an-endpoints-dma)) |
| `main.c` | **enumeration** (discovery, BAR placement, Command Register; `RC-switched` also the switch's bus numbers and windows) and the **app**: Memory Write, Memory Read, data check |
| `common/start.S` | zeroes `.bss`, sets the stack pointer, jumps to `main()` |
| `common/sections.lds` | maps code and data to the 8 KB BRAM at `0x00000000` |

The API and register map are common to both; the enumeration below is `RC-direct`'s.

### Code and data size

RV32IM without C (`MUL=1`, the default; no compressed instructions), `-Os -flto` (since 2026-11-26; `-O0` before: 2,548 B and 3,532 B of code), riscv-none-elf-gcc 15.2; `riscv-none-elf-size -A` on the board build. Code, data and stack share the 8 KB SOC RAM; the stack starts at its top (`_stack_top` from `sections.lds`).

| Firmware | Code (`.text`) | Read-only data | Data (`.data` + `.bss`) | Stack, worst case | Of the 8 KB RAM |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `RC-direct` | 1,440 B | 0 B | 4 B | 144 B | 19% |
| `RC-switched` | 2,484 B | 0 B | 4 B | 224 B | 33% |

Board build (`PIO_BURST=0`), 2027-01-01. The leaf `request()` (below) took about 130 B off each; the `0xBAD00005` hang guard added about 60 B, and `RC-switched` grew with the bridge-window and link checks. Data lives on the stack. The globals, in `.bss` (`start.S` zeroes it), are `tx_tag` (`common/pcie.c`), the next non-posted request's tag, and, where the batch API is used (`PIO_BURST=1`), the batch's `tx_pos` / `tx_tlps`. `sections.lds` keeps at least 1 KB free for the stack. Worst-case stack is the deepest call chain, from the disassembly (each function's `addi sp,sp,-N`, followed along its calls; `-fcallgraph-info` writes nothing with `-flto`): LTO inlines most of the chain into `main`, which leaves `main` → `cfg_read32_checked` → `request` (`RC-direct`) and `main` → `cfg_read32_checked` → `cfg_read32` → `request` (`RC-switched`). No recursion, no variable-size frames.

**Fast on eduBOS5 means few saved registers.** A call costs little; restoring a register the callee saved is a 5-cycle load. So every non-posted request goes through one leaf, `request()`: the CRS retry, the send and the Completion wait, all inlined (`wait_tx_ready`, `wait_cycles` and `wait_for_completion` are `always_inline`). `-fno-move-loop-invariants` on it keeps `-Os` from hoisting a dozen constants into saved registers. A 1-DW write has its own four stores. Against the first `-Os` build: a third fewer cycles, about 10% less code.

---

## API Reference

Six functions hide TLP construction and handshakes:

| Function | Does | Returns |
| :--- | :--- | :--- |
| `uint32_t pcie_cfg_read(uint32_t bus, uint32_t dev, uint32_t func, uint32_t reg, uint32_t *val);` | Configuration Read: IDs, status, BARs. `*val` gets the raw (byte-swapped) value, only on success | Completion Status: `CPL_STAT_SC` (0), `_UR` (1), `_CRS` (2, after 100 retries), `_CA` (4), or `CPL_TIMEOUT` (8) |
| `uint32_t pcie_cfg_write(uint32_t bus, uint32_t dev, uint32_t func, uint32_t reg, uint32_t val);` | Configuration Write: BARs, Command register. A CRS answer is re-issued, as for reads | Completion Status, as above |
| `void pcie_mem_write(uint32_t addr, uint32_t val);` | Memory Write to BAR space, `addr` 4-byte aligned. Posted: returns at once, no Completion | - |
| `uint32_t pcie_mem_read(uint32_t addr, uint32_t *val);` | Memory Read from BAR space. `*val` written only on success | Completion Status, as above |
| `void pcie_mem_write_burst(uint32_t addr, const uint32_t *data, uint32_t n);` | Memory Write of `n` DW (1 to 32, Max_Payload_Size) in one TLP, within one 4 KB page | - |
| `uint32_t pcie_mem_read_burst(uint32_t addr, uint32_t *data, uint32_t n);` | Memory Read of `n` DW in one TLP; the CplDs it comes back in (the completer may split at its 64-byte Read Completion Boundary) are gathered in address order | Completion Status, as above |

`bus, dev, func` is usually `1, 0, 0` on a direct link. The configuration calls share `pcie_request()`; they pick Type 0 for bus 1 and Type 1 beyond it. `main()` uses the wrappers `cfg_read32()` / `cfg_write32()`, which add `bswap32()`; `cfg_write32()` and `cfg_read32_checked()` stop with `0xBAD00002` on failure. Memory data is not swapped: it travels in TLP byte order, byte 0 in bits `[31:24]`.

```c
if (pcie_cfg_read(1, 0, 0, 0x00, &id) == CPL_STAT_SC) ...   // Vendor ID
status = pcie_cfg_write(1, 0, 0, 0x10, 0xFFFFFFFF);         // size BAR0
pcie_mem_write(0x80000000, 0x00000006);
if (pcie_mem_read(0x80000000, &data) == CPL_STAT_SC) ...
```

---

## Hardware Abstraction Layer (HAL)

The driver talks to the PCIE bridge RTL through memory-mapped registers.

### Register Map
`common/pcie.h` takes these from `csr.h` (generated from `csr.rdl`) through `csr_regs.h`; see [4.build/README.md](../4.build/README.md#the-register-map).

The same layout as openCologne-PCIE's EP firmware sees.

| Register Name | Address | R/W | Description |
| :--- | :--- | :--- | :--- |
| `PCIE_TX_SEND` | `0x3000000C` | W | **Send:** the number of TLPs in `tx_payload`, written last; starts the transfer. |
| `PCIE_RX_VALID` | `0x30000020` | RW | 1 while a TLP waits in `rx_payload`; writing 1 frees it, and the next in the ring takes its place. |
| `PCIE_ERR_STATUS` | `0x30000024` | RW1C | **Error Status:** a flag for a received fatal-error Message (bit 16). The `PCIE_2_1` hard block does not export its PCI Status register, so bits [15:0] read 0. |
| `PCIE_PHY_STATUS` | `0x30000028` | R | `tx_busy` (bit 0) and the number of free hard-macro Tx buffers (bits [13:8]) - polled before every send (`wait_tx_ready()`). |
| `PCIE_RESULT` | `0x3000002C` | RW | **Result marker** the firmware writes when it stops (table below). Sends nothing; drives the PASS LED and a logic-analyzer probe. |
| `PCIE_RX_PAYLOAD(i)` | `0x30001000` + 4i | R | DW i of the TLP at the head of the RX ring, header first (1024 entries). |
| `PCIE_TX_PAYLOAD(i)` | `0x30002000` + 4i | W | DW i of the TLPs to send, back to back from entry 0, header first (1024 entries). |

---

## Driver Logic & Features

### 1. Robust TLP Transmission
A TLP goes out as its header and payload in `tx_payload`, then `PCIE_TX_SEND` (`send_tlp()`). Several go as one batch: `tx_add()` or `tx_mem_write()` for each, back to back in `tx_payload`, then `tx_go()` writes their number to `PCIE_TX_SEND`. A full batch goes out by itself.

**Tags only where a Completion comes back.** The RC has 32 tags (no Extended Tag). A posted write gets no Completion, so its tag means nothing: it sends tag 0 and leaves the counter alone. All 32 tags then go to reads and config requests, so a tag comes round again only after 32 of those, not after any 32 TLPs.

Every non-posted request checks the **Completion Status** (SC / UR / CRS / CA) or reports a timeout, and returns read data separately, so a genuine `0xFFFFFFFF` is never taken for an error. `wait_for_completion()` takes the TLPs from the RX ring one by one: a Completion with its tag is used, anything else (a stale Completion, a Message) is freed unread. A **CRS** answer (Configuration Retry Status) to a config request, read or write, is re-issued with a fresh tag up to 100 times. A config request that fails after the device was found stops the firmware with `0xBAD00002`.

### 2. Enumeration Sequence (in `main`)
1.  **Wait** for the link to settle.
2.  **Discovery:** read the `Device ID` on bus 1.
3.  **BAR sizing:** with memory decoding off, write `0xFFFFFFFF` to each of the six BARs and read back. `0` = not implemented; bit 0 = I/O BAR (left unassigned: this RC has no I/O space); bits `[2:1] = 10` = 64-bit BAR, the next BAR is its upper half. Size = `~(readback & ~0xF) + 1`.
4.  **Assignment:** place each memory BAR, aligned to its size, in `0x80000000 - 0xFFFFFFFF` (`RC-switched`: the 1 MB window of the endpoint's switch port). BAR0 lands at the base: `0x80000000` for the AMD EP's 2 KB BAR0. A BAR that does not fit is parked (64-bit above 4 GB, 32-bit at 0); if it is BAR0, the firmware stops with `0xBAD00003`.
5.  **Enable:** set **Memory Space** in the Command Register. **Bus Master** stays off: the RC answers no request from a device (it frees it unread), so no device may send one. With `make INTEROP=1` the test sets it, and the RC's [host memory](../2.rtl/README.md#host-memory-for-an-endpoints-dma) answers the endpoint's DMA.

Configuration payloads are big-endian on this RC (register byte 0 in bits `[31:24]`), so config data goes through `bswap32()` and source values read as the spec prints them.

### 3. Self-Test & Debug Codes
With `make PIO_BURST=1` (the [co-simulation](../5.sim/README.md)'s default; the board build is 0, as the AMD PIO endpoint answers only 1-DW requests) the self-test adds a **burst check**: 32 DW written in one Memory Write and read back in one Memory Read. RC-direct then runs the **throughput test** below. When the endpoint has a memory BAR2 that landed in the window (32-bit, or 64-bit below 4 GB), RC-direct runs both again there.

**Example: openCologne-PCIE's BAR2 Burst PIO on the board.** Its GateMate endpoint serves BAR2 in hardware (`PLUS_BAR2_BURSTPIO`), and BAR0 too, or in firmware when built with its CPU. Build RC-direct for it with [`::interop 1`](../2.rtl/README.md#host-memory-for-an-endpoints-dma): the firmware writes and reads 32 DW in one TLP each, then runs the throughput test, in BAR0, then in BAR2 (64 KB each, so BAR2 lands at `0x80010000`), and goes on to the endpoint's DMA ([below](#5-interoperability-test-with-an-endpoints-dma)). `0xBAD00004` means a burst or the throughput test failed. Each throughput report goes to its BAR at `+0x300`.

The driver ends by writing a marker to `PCIE_RESULT`. Unlike `PCIE_TX_SEND`, this sends no TLP. On the board, PASS lights `led_link_up[3]`, and the logic analyzer can watch every marker ([On-chip debug](../2.rtl/README.md#on-chip-debug-fpgacapzero)).

| Magic Number | Meaning |
| :--- | :--- |
| **`0x0000FACE`** | **PASS:** Data `0x6` was written and successfully read back. |
| **`0x0000DEAD`** | **FAIL:** Readback data did not match the written value, or the memory read was not completed with SC. |
| **`0xBAD00000`** | **ERROR:** Device ID read failed: no device at bus 1, or no Completion. (Not a link down: the SOC is held in reset until the link is up.) In `RC-switched`: the switch upstream port did not answer. |
| **`0xBAD00001`** | **ERROR** (`RC-switched` only): the switch is up, but no Endpoint was found behind it. |
| **`0xBAD00002`** | **ERROR:** A config request to a device that had answered failed (UR, CA, timeout, or CRS after 100 retries). |
| **`0xBAD00003`** | **ERROR:** The Endpoint's BAR0 is not implemented, is an I/O BAR, or does not fit the window. |
| **`0xBAD00004`** | **ERROR** (`PIO_BURST=1`): a burst, or the throughput test, read back other data, or no SC. |
| **`0xBAD00005`** | **ERROR:** the Tx side stayed busy, or no hard-macro transmit buffer came free, for longer than the Completion timeout (`wait_tx_ready()`). |
| **`0xBAD00006`** | **ERROR** (`INTEROP=1`): the interoperability test failed. Its report says where ([below](#5-interoperability-test-with-an-endpoints-dma)). |

### 4. PIO throughput: bursts against 1-DW requests
`pcie_perf_test()` (`PIO_BURST=1`, RC-direct) moves the same 32 DW (128 bytes) as 32 one-DW requests, as one batch of them, and as one 32-DW burst, written, then read back. Each phase is timed with `rdcycle` from its first CSR access until its last TLP has left (writes) or its last Completion is read (reads): loading `tx_payload`, polling, reading `rx_payload`. The five counts go to the endpoint in a report TLP (BAR0 + `0x300`); the co-simulation prints them and fails a run above its ceilings (`PERF_MAX` in [5.sim/Makefile](../5.sim/Makefile)). x1 Gen2, eduBOS5 2-state at 62.5 MHz, firmware `-Os -flto`, pcieVHost endpoint:

| 32 DW, 128 bytes | 1-DW requests | One batch (one `tx.send`) | One 32-DW burst | Burst gain |
| :--- | ---: | ---: | ---: | ---: |
| Memory Write | 2,084 cycles, 3.8 MB/s | 2,134 cycles, 3.7 MB/s | 592 cycles, 13.5 MB/s | **3.5x** |
| Memory Read | 9,962 cycles, 0.8 MB/s | | 1,312 cycles, 6.1 MB/s | **7.6x** |

A 1-DW write costs about 65 cycles: four `tx_payload` stores, `tx.send` and a status poll (with its `0xBAD00005` hang-guard counter), for 4 bytes. A burst pays that once, then one store per DW. The batch saves the polls but not the stores, so on this core it is no faster (a little slower); it matters where TLPs must leave back to back. A read waits a round trip for each Completion, so it gains the most. The 32-DW read came back as two 16-DW CplDs (the endpoint's 64-byte Read Completion Boundary).

**On hardware:** the same test against openCologne-PCIE's GateMate endpoint gives the same write rates; reads wait for the endpoint and the link too ([results](https://github.com/chili-chips/openCologne-PCIE/blob/main/6.test/2.a7rc-tests/README.md)).

### 5. Interoperability test with an endpoint's DMA
`make INTEROP=1 PIO_BURST=1` (RC-direct) adds [`interop.c`](common/interop.c) after the self-test, for an RC with the [host memory](../2.rtl/README.md#host-memory-for-an-endpoints-dma). The endpoint is [openCologne-PCIE](https://github.com/chili-chips/openCologne-PCIE) with its DMA and the DMA's test: LitePCIe's registers, with a picture generator and checker behind them.

1. **PIO:** `pcie_perf_test()` 100 times in BAR0 and in BAR2, the clocks added up.
2. **DMA write:** the endpoint's generator fills 248 KB of host memory through its DMA.
3. **DMA read:** the endpoint reads the same bytes back, and its checker compares every pixel, sequence number, checksum and buffer number. Steps 2 and 3 are one round; the picture changes every round.
4. **Control:** the firmware flips one bit in memory. The checker must find that one word and that one checksum, no more and no less.

Steps 2 to 4 run at Max_Payload_Size 128, then 256: 100 rounds each, or as many as the JTAG host asks for. While a run lasts the CPU sends nothing, so the DMA has the link for itself. The rates come from the host memory's counters, not from the endpoint.

The result is a report in the last 4 KB of the host memory ([layout](#layouts-of-the-interoperability-test)), with the endpoint's link error counters at the start and at the end. openCologne-PCIE's [`rc-interop.py`](https://github.com/chili-chips/openCologne-PCIE/blob/main/6.test/2.a7rc-tests/1.interop-test/rc-interop.py) loads both boards, starts the test, reads the report over JTAG and judges it. Code and data, the picture mode below included: 6,744 of the 8,192 bytes.

**Picture mode.** When the JTAG host asks for it at the start of a run, the firmware skips the test after the self-test and moves the host's data instead:

1. The JTAG host sends words of 16 bits of address and 16 bits of data; the firmware stores them in the host memory, up to 120 KB.
2. On the host's command it sums the data up, puts the same bytes inverted in a second place, and starts the endpoint's DMA in loopback: the endpoint reads the first place and writes the second.
3. The JTAG host reads the second place, the sums and the DMA's clocks, and may send the next data.

openCologne-PCIE's [demo programs](https://github.com/chili-chips/openCologne-PCIE/blob/main/6.test/2.a7rc-tests/README.md#demos) use it to send a picture from one PC to another, and it has run on the boards. The endpoint hands the bytes on at a cable's pace, so the DMA may take up to 4 s. The host chooses how they cross PCIe: by the endpoint's DMA, or by the CPU's Singular or Burst PIO writes.

**Live mode.** `make INTEROP=1 LIVE=1 PIO_BURST=1` leaves the test out and goes straight to the picture mode, with one more command. The JTAG host then sends a description of up to 8 KB instead of a picture: rectangles with a small figure in front, or pieces of 16x32 pixels, such as letters or parts of a drawing ([layout](#layouts-of-the-interoperability-test)). The CPU makes the picture from it, and the endpoint's DMA fetches it. From one picture to the next only the changes cross JTAG, which is what makes motion possible. openCologne-PCIE's [game and drawing page](https://github.com/chili-chips/openCologne-PCIE/blob/main/6.test/2.a7rc-tests/README.md#a-game-and-a-drawing-page) use it, and both have run on the boards. Code and data: 6,668 of the 8,192 bytes.

#### Layouts of the interoperability test

The names are those of [`interop.h`](common/interop.h).

**The report,** 32-bit words in the last 4 KB of the host memory. `REP_MAGIC` is written last, so a report with it is complete:

| Words | What |
|---|---|
| `REP_MAGIC`, `REP_BOOTS`, `REP_STAGE`, `REP_RESULT` | `0x5243_5031` ("RCP1"); runs since configuration; how far this run has come (`STAGE_*`); 0 or `REP_E_*` bits |
| `REP_CPU_KHZ`, `REP_EP_ID`, `REP_LINK`, `REP_ROUNDS` | the CPU's clock; Device and Vendor ID; the endpoint's Link Status and Control; DMA rounds asked for |
| `REP_CNT0`-`2`, `REP_CNT0`-`2_START` | the endpoint's link counters (its A4h, A8h, ACh) at the end, and at the start |
| `REP_BAR0`, `REP_BAR2`, 8 words each | PIO: runs of `pcie_perf_test()`, then the clocks of all runs for 32 1-DW writes, one 32-DW write, 32 1-DW reads, one 32-DW read, and 32 1-DW writes sent as one batch; runs with a wrong DW |
| `REP_DMA`, 2 x 24 words | DMA at Max_Payload_Size 128, then 256: rounds done, DWs and clocks each way (64 bits each), what the checker counted, runs that did not end in time, requests outside the memory, the control run's two counts, bytes a run moves |
| `REP_PIC`, 16 words | the picture and live modes: `REP_G_SEQ`, written last, is the number of the command done; errors (`PIC_E_*`), bytes, the two sums, clocks, DWs each way, the link counters, the endpoint's tap, and how the bytes went |

**Words from the JTAG host** (arg, `HM_ARG`). At the start of a run, [23:0] is the number of DMA rounds, or 0 for 100, and `0xF000_0000` asks for the picture mode. In that mode:

| Word | Meaning |
|---|---|
| [31:16] below `0xF000` | [15:0] goes to that halfword of the source |
| `0xF000_0000` | nothing |
| `0xF1..` | send: [14:13] by DMA (0), Singular PIO (1) or Burst PIO (2), [12:8] buffers of 8 KB, up to 15, [7:0] a new number |
| `0xF2..` | with `LIVE=1`, draw the scene and send it: [12:8] KB of the scene to sum up, 1 to 8, [7:0] a new number |

**The scene of the live mode,** in halfwords from the start of the host memory. Halfword 0 is its kind:

| Kind | Halfwords |
|---|---|
| 1, shapes | 1: how many rectangles; 2: the background's colour, in [15:12]; 3 to 18: 16 colours, RGB565; 19, 20, 21: the figure's left edge, its top row, how many rows; 22: the halfword where its rows start; from 24, four for each rectangle: colour [15:12] with x0, then x1, y0, y1 |
| ... the figure's rows | one after the other. A row is one halfword, [7:0] how many runs, [14:8] where the last one ends, [15] this row has more, then its runs: [11:0] first x, [15:12] colour. x counts from the figure's left edge |
| 2, pieces | 1: the row to draw; 2, 3: from this column to before that one; from 256: a byte a cell, 40 to a row, the number of the piece in it; from 512: 112 pieces of 32 rows, 16 pixels a row, [15] on the left. The drawing page sends piece 0 first, as a list of where the others go |

**What the DMA then fetches:** eight 32-bit words, then halfwords, padded to 8 bytes.

| Part | What |
|---|---|
| Head | "oCP-live" (2 words), a number, bytes in all, the size (or row and columns), the kind, two sums over all words but "oCP-live" and the sums |
| Shapes | 16 colours, then the rows; rows alike go once: [8:0] how many, [15:9] runs; each run [11:0] pixels, [15:12] colour |
| Pieces | 32 rows of the cells' pixels |

Both sums, here and in the report, are 32 bits: the sum of the words, and the sum of those sums.


----------------
#### End-of-Document
