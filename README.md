[![NLnet:Funded](https://badgen.net/badge/NLnet/Funded/08C)](https://nlnet.nl/)
[![Stars](https://badgen.net/github/stars/chili-chips/openPCIE?label=Stars)](https://github.com/chili-chips/openPCIE/stargazers)
[![GitLab:Mirror](https://badgen.net/badge/GitLab/Mirror/08C)](https://gitlab.com/chili-chips/openPCIE)
[![License:BSD-3/CC-BY-SA](https://badgen.net/badge/License/BSD-3%2FCC-BY-SA/blue)](LICENSES)
[![KiBot:Pass](https://badgen.net/badge/KiBot/Pass/green)](1.pcb/openpci2-backplane/openpci2-backplane.kibot.yaml)
[![eduBOS5:Pass](https://badgen.net/badge/eduBOS5/Pass/green)](2.rtl/0.common.opensource/src/CPU.eduBOS5/README.md#riscv-formal-every-instruction-against-the-isa)
[![Lint](https://badgen.net/github/checks/chili-chips/openPCIE/main/run-lint?label=Lint)](https://github.com/chili-chips/openPCIE/actions/workflows/lint.yml)
[![Verible](https://badgen.net/github/checks/chili-chips/openPCIE/main/verible?label=Verible)](https://github.com/chili-chips/openPCIE/actions/workflows/verible.yml)
[![Firmware](https://badgen.net/github/checks/chili-chips/openPCIE/main/firmware?label=Firmware)](https://github.com/chili-chips/openPCIE/actions/workflows/firmware.yml)
[![Sim:Pass](https://badgen.net/badge/Sim/Pass/green)](5.sim)
[![WaveCrux:YES](https://badgen.net/badge/WaveCrux/YES/green)](https://wavecrux.app)
[![fCAPZ:Yes](https://badgen.net/badge/fCAPZ/Yes/green)](2.rtl/README.md#on-chip-debug-fpgacapzero)
[![Verilator:YES](https://badgen.net/badge/Verilator/YES/grey)](5.sim/README.md#why-xsim-and-not-verilator)
[![Icarus:YES](https://badgen.net/badge/Icarus/YES/grey)](5.sim/README.md#why-xsim-and-not-verilator)
[![XSIM:YES](https://badgen.net/badge/XSIM/YES/green)](5.sim)
[![JanusHDL:YES](https://badgen.net/badge/JanusHDL/YES/grey)](5.sim/README.md#why-xsim-and-not-verilator)
[![openXC7:Pass](https://badgen.net/badge/openXC7/Pass/green)](4.build/hw_build.openXC7)
[![PCIE:Pass](https://badgen.net/badge/PCIE/Pass/green)](https://github.com/chili-chips/openPCIE#bench-validation-results)

<div align="center" width="100%">
  <img alt="openPCIE Root Complex project logo" width="25%" src="0.doc/artwork/pcie2rootc.hex.png">
</div>

**openPCIE is an open-source PCIE Root Complex (RC) for the Artix-7 FPGA**, driven by a soft RISC-V SoC. It wraps the Xilinx Series-7 PCIE and GTP hard macros in open RTL, adds a bare-metal driver with a demo app, full HW/SW co-simulation, and an open backplane PCB to plug it all into. Gen2 link up on hardware; builds with Vivado or the fully open openXC7 toolchain.

Open PCIE peripherals for Artix-7 exist, but they are always controlled by a proprietary RC: a PC, or a Raspberry Pi. openPCIE lets makers drive PCIE peripherals from their own soft RISC-V SoC. It answers the call for open critical IP in _"Recommendations and Roadmap for European Sovereignty in open source HW, SW and RISC-V Technologies (2021)"_. Looking for an open soft PCIE EndPoint (EP)? See [openCologne-PCIE](https://github.com/chili-chips/openCologne-PCIE).

| Where | What |
|---|---|
| [1.pcb](1.pcb) | openBackplane PCB (KiCad) |
| [2.rtl](2.rtl/README.md) | open RC RTL: [RC-direct](2.rtl/2.RC-direct.opensource/README.md), [RC-switched](2.rtl/3.Bonus--RC-switched.opensource/README.md), [eduBOS5 CPU](2.rtl/0.common.opensource/src/CPU.eduBOS5/README.md) |
| [3.sw](3.sw/README.md) | bare-metal PCIE driver and demo app |
| [4.build](4.build/README.md) | CSR, firmware and bitstream builds ([openXC7](4.build/hw_build.openXC7/README.md)) |
| [5.sim](5.sim/README.md) | HW/SW co-simulation with the pcieVHost VIP |
| [2.amd-rtl-with-Vivado-build](2.amd-rtl-with-Vivado-build/README.md) | AMD/Vivado-IP reference designs |

Long-term goal: a full open PCIE stack, phasing out the Xilinx hard macros, mixed-signal SerDes and PLLs included. This first phase builds on the Series-7 PCIE hard macro, the GTPs and their low-jitter PLL.

#### References
- [PCIE Primer](http://www.anita-simulators.org.uk/wyvernsemi/articles/pci_express.pdf) by Simon Southwell
- [eduBOS5](https://github.com/chili-chips/eduBOS5), our open-source RISC-V CPU (RV32IM): the default CPU of the RC SoC

--------------------

# HW Architecture

Our openPCIE Backplane, SQRL Acorn CLE-215+ FPGA modules and PCIE adapters form the test platform.

<div align="center">
 <img alt="openPCIE hardware ecosystem" src="0.doc/pictures/openPCIE-hardware-ecosystem.jpg" width="60%">
</div>

--------------------
### openBackplane PCB

<div align="center" width="100%">
    <a href="https://www.canva.com/design/DAHXSTcjxEc/odZj_VbgU20EEeZ1zuJlJA/watch?utm_content=DAHXSTcjxEc&utm_campaign=designshare&utm_medium=link2&utm_source=uniquelinks&utlId=h8306e0024f" target="_blank" rel="noopener"><img alt="openPCIE backplane intro video (click to watch)" width="50%" src="0.doc/artwork/openPCIE-backplane.png"></a>
    <img alt="openPCIE backplane block diagram" width="50%" src="1.pcb/0.doc/openPCIE-BlockDiagram.jpg">
</div>

Why a backplane: an RC and an EP card do not plug into each other. Without one, the TX and RX diff pairs get crossed by hand, the crude way:

<div align="center">
 <img alt="Cut PCIE traces with hand-soldered magnet wires crossing over to swap a diff pair" width="60%" src="1.pcb/0.doc/images/PCIE-diff-pair-swap--The-Crude-Way.jpg">
</div>

Details: [1.pcb](1.pcb). KiCad library: [1.pcb/KiCad-library](1.pcb/KiCad-library/README.md). Plain-text versions of the PDF and slide documents: [0.doc/1.pcb](0.doc/1.pcb/README.md).

### FPGA Carrier

The **SQRL Acorn CLE-215+**, a former crypto-accelerator, is two boards:

*  **M.2 FPGA module (Acorn CLE-215+):** the **Xilinx Artix-7 XC7A200T** in an M.2 M-key form factor.

<table align="center" style="border: none; border-collapse: collapse;">
  <tr style="border: none;">
    <td align="center" style="border: none;">
      <img alt="M.2 FPGA module, top view" src="0.doc/pictures/M.2 FPGA Module (Top View).png" width="60%">
    </td>
    <td align="center" style="border: none;">
      <img alt="M.2 FPGA module, bottom view" src="0.doc/pictures/M.2 FPGA Module (Bottom View).png" width="60%">
    </td>
  </tr>
  <tr style="border: none;">
    <td align="center" style="border: none;"><b>M.2 FPGA Module (Top View)</b></td>
    <td align="center" style="border: none;"><b>M.2 FPGA Module (Bottom View)</b></td>
  </tr>
</table>

*  **PCIE adapter board (Acorn Baseboard Mini):** adapts M.2 to a **PCIE x4 edge connector**, for a regular motherboard slot.

<table align="center" style="border: none; border-collapse: collapse;">
  <tr style="border: none;">
    <td align="center" style="border: none;">
      <img alt="PCIE adapter board, top view" src= "0.doc/pictures/PCIe Adapter Board (Top View).png" width="60%">
    </td>
    <td align="center" style="border: none;">
      <img alt="PCIE adapter board, bottom view" src="0.doc/pictures/PCIe Adapter Board (Bottom View).png" width="60%">
    </td>
  </tr>
  <tr style="border: none;">
    <td align="center" style="border: none;"><b>PCIE Adapter Board (Top View)</b></td>
    <td align="center" style="border: none;"><b>PCIE Adapter Board (Bottom View)</b></td>
  </tr>
</table>


<div align="center">
  <img alt="Fully assembled Acorn CLE-215+" src="0.doc/pictures/The fully assembled Acorn CLE-215+.png" width="60%">
  <br>
  <b>The fully assembled Acorn CLE-215+ development board, ready for use in a PCIE slot.</b>
</div>

The Acorn CLE-215+ is a NiteFury with 1 GB of DDR3 instead of 512 MB, so the [NiteFury schematic](https://github.com/chili-chips/openPCIE/blob/main/0.doc/Reference-SCH/Schematic.FPGA-NiteFury.pdf) is an accurate reference. Its **Xilinx Artix-7 XC7A200T-FBG484** hosts the RC, and on the other card the EP:

<div align="center">

| Specification | Value |
|---|---|
| Family | Xilinx Artix-7 |
| Speed Grade | -3 |
| Logic Cells (LUT4-Equivalent)¹ | 215,360 |
| LUT6 | 134,600 |
| Flip-Flops | 269,200 |
| Block RAM | 13 Mbit |
| DSP Slices | 740 |
| GTP Transceivers | 4 (up to 6.6 Gbit/s) |
| DDR3 SDRAM (Board) | 1 GB, 16-bit |
| QSPI Flash (Board) | 32 MB |
| User LEDs | 4 |
| General Purpose IOs | 4 |
| LVDS Pairs | 4 |

<small>¹ A Xilinx metric: the physical 6-input LUTs expressed as equivalent 4-input LUTs. The other counts are exact for the XC7A200T.</small>
</div>

#### References:
- [Acorn-CLE215+ QuickStart](https://github.com/SMB784/SQRL_quickstart)
- [NiteFury](https://github.com/RHSResearchLLC/NiteFury-and-LiteFury/tree/master)
- [fpgas.online-test-designs](https://github.com/fpgas-online/fpgas.online-test-designs/tree/main/designs/pcie-enumeration) PCIE ENUMERATION by RPI, for Acorn-CLE215+ EP

--------------------

# RTL Architecture

A chain of blocks joined by SystemVerilog interfaces: the RISC-V SoC hands TLPs over AXI-Stream to the PCIE stack, which converts them for the `PCIE_2_1` hard block and drives the GTP transceiver over PIPE.

<div align="center">
 <img alt="RTL blocks of the opensource Root Complex and the SystemVerilog interfaces between them" src="0.doc/2.rtl/block-diagram.drawio.png" width="100%">
</div>

Details: [RTL README](2.rtl/README.md#systemverilog-interfaces). Per design: [common RTL](2.rtl/0.common.opensource/README.md), [EP](2.rtl/1.EP.opensource/README.md), [RC-direct](2.rtl/2.RC-direct.opensource/README.md), [RC-switched](2.rtl/3.Bonus--RC-switched.opensource/README.md). AMD/Vivado-IP references: [2.amd-rtl-with-Vivado-build](2.amd-rtl-with-Vivado-build/README.md) ([EP](2.amd-rtl-with-Vivado-build/1.EP.amd/README.md), [RC-direct](2.amd-rtl-with-Vivado-build/2.RC-direct.amd/README.md), [RC-switched](2.amd-rtl-with-Vivado-build/3.Bonus--RC-switched.amd/README.md)).

#### References:
- [Basic PCIE EP for LiteFury](https://github.com/hdlguy/litefury_pcie)
- [Regymm PCIE](https://github.com/regymm/pcie_7x)
- [Regymm pci_eerie: open-source PCIE EP soft stack, replaces the 7-series HM](https://github.com/regymm/pci_eerie)
- [LiteX PCIE EP](https://github.com/enjoy-digital/litepcie)
- [PCIE EP DMA - Wupper](https://gitlab.nikhef.nl/franss/wupper)
- [Xilinx UG477 - 7Series Integrated Block PCIe](https://docs.xilinx.com/v/u/en-US/ug477_7Series_IntBlock_PCIe)
- [Xilinx DS821 - 7series_PCIE Datasheet](https://docs.xilinx.com/v/u/en-US/ds821_7series_pcie)
- [Xapp1052 - BusMaster DMA for EP](https://docs.xilinx.com/v/u/en-US/xapp1052)
- [Xilinx DS180 - 7 Series FPGAs Overview](https://docs.amd.com/v/u/en-US/ds180_7Series_Overview)
- [Xilinx DS181 - Artix-7 Data Sheet: DC and AC Switching Characteristics](https://docs.amd.com/v/u/en-US/ds181_Artix_7_Data_Sheet)
- [Xilinx XMP101 - 7 Series Product Selection Guide](https://docs.amd.com/v/u/en-US/7-series-product-selection-guide)

--------------------

# SW Architecture

The driver runs **bare-metal** on the soft RISC-V SoC and does every enumeration step itself, the job an OS does on a PC.

<div align="center">
 <img alt="Firmware layers: application, PCIE driver, HAL, register map and startup, talking to the CSR block over the CPU memory bus, then through pcie_top to a direct endpoint or a switch with up to 4 endpoints" src="0.doc/3.sw/sw-structure.drawio.png" width="100%">
</div>

| Layer | Does |
|---|---|
| Application | **Memory Write** of a payload to the EP, **Memory Read** to check it |
| PCIE driver | enumeration: discovers the device, sizes the BARs by read-back, assigns aligned addresses, checks every Completion Status, sets the **Command Register** |
| HAL | register reads and writes at fixed addresses |

The HAL and the CSR RTL are [auto-generated](4.build/README.md#csr-hal-compilation) by [`peakrdl`](https://peakrdl-cheader.readthedocs.io/en/latest/) from one SystemRDL file, [`4.build/csr_build/csr.rdl`](4.build/csr_build/csr.rdl): the register RTL (`csr.sv`, `csr_pkg.sv`, bridged to the CPU bus by [`soc_csr.sv`](2.rtl/0.common.opensource/src/soc_csr.sv)) and the header `csr.h`. The firmware reaches every register through `CSR_REG32()`: a load or store on eduBOS5 or PicoRV32, a *VProc* bus cycle when compiled for the host in co-sim.

Details: [SW README](3.sw/README.md).

--------------------

# Simulation Architecture

### Sim Test Bench

One [test bench](5.sim/README.md), three interchangeable CPUs: the RTL core that goes into the bitstream (eduBOS5 by default, or PicoRV32), or the [_VProc_ virtual processor](https://github.com/wyvernSemi/vproc), which runs the firmware much faster.

<div align="center">
<img alt="openPCIE Root Complex test bench structure" src="0.doc/5.sim/tb-structure.drawio.png" width="100%">
</div>

* CPU: [`make CPU=rtl|vproc|iss`](5.sim/README.md#the-three-cpu-options), all running the same firmware source and reaching the same result over the same link ([measured](5.sim/README.md#what-they-cost))
  * `vproc`: a [_VProc_](https://github.com/wyvernSemi/vproc)-based [`soc_cpu.VPROC.native`](5.sim/models/README.md#soc_cpuvprocnative), firmware compiled for the host
  * `iss`: RISC-V code on the [rv32 ISS model](5.sim/models/rv32/README.md)
* Link: the [_pcieVHost VIP_](https://github.com/wyvernSemi/pcievhost), from [openPCIE_BFM](https://github.com/chili-chips/openPCIE_BFM), our PCIE model on it (PIPE wrappers, the Artix-7 RC model)
  * x1 or x4 (`make SIM_LANES=4`), Gen2 at x1 (default), Gen1 at x4 (`SIM_GEN=2` for x4 Gen2)
  * RC-direct, or RC-switched (`make VARIANT=switched`): a switch with two endpoints and two empty slots, walked through in a [hands-on tutorial](5.sim/README.md#pcie-through-a-switch-a-hands-on-tutorial)
* Memory: a C [sparse memory model](https://github.com/wyvernSemi/mem_model), reachable from logic through an [HDL component](5.sim/models/README.md#vproc-and-mem_model) and from _pcieVHost_ software through an API

openPCIE_BFM is a submodule (`5.sim/vip/openPCIE_BFM`): clone with `git clone --recurse-submodules`, or run `git submodule update --init` in a clone.

<div align="center">
  <a href="https://github.com/chili-chips/openPCIE_BFM"><img width="13%" alt="openPCIE_BFM logo" src="0.doc/artwork/openPCIE_BFM.hex.png"></a>
</div>

**A first for open source:** to our knowledge, no open-source, rule-based PCIE protocol checker exists at any layer. Our Artix-7 RC model drives the EP and [checks every TLP and DLLP](5.sim/README.md#drive-and-check) against PCIe Base 2.1 rules, failing the run on any violation ([the gap](5.sim/README.md#open-source-pcie-validation-stacks)).

Follow the co-simulation at TLP level in [WaveCrux](https://wavecrux.app), with the [open-source PCIE TLP decoder plugin](https://github.com/Ferrite-Engineering/wavecrux-decoders/tree/main/decoders/pcie-tlp) and a ready-made session. Here the firmware sizes BAR0 by read-back and places it at `0x80000000` ([more](5.sim/README.md#viewing-the-tlps-in-wavecrux)):

<div align="center">
<img alt="WaveCrux TLP view: firmware sizing BAR0" src="5.sim/images/wavecrux-tlp-bar-sizing.png" width="75%">
</div>

One level down, Ferrite's [PCIe PIPE and Data Link Layer decoders](https://github.com/Ferrite-Engineering/wavecrux-decoders) show link training, flow-control credits, and every TLP with its sequence number and Ack ([more](5.sim/README.md#viewing-the-pipe-in-wavecrux)). With all three layers in one view, a TLP spends about 0.4 µs each way inside the hard macro ([more](5.sim/README.md#how-long-a-tlp-spends-in-the-hard-macro)).

#### References
- [pcieVHost](https://github.com/wyvernSemi/pcievhost/blob/master/doc/pcieVHost.pdf)
- [WaveCrux](https://wavecrux.app) waveform viewer, [decoder plugin interface](https://github.com/Ferrite-Engineering/wavecrux/blob/main/include/wavecrux_decoder.h)
- [wavecrux-decoders](https://github.com/Ferrite-Engineering/wavecrux-decoders): Ferrite's open-source PCIE PIPE and Data Link Layer decoders for WaveCrux

--------------------

# Implementation Workflow

<div align="center">
 <img alt="Build flow: CSR generation, firmware, bitstream through Vivado or openXC7, co-simulation, lint and formal equivalence" src="0.doc/4.build/build-flow.drawio.png" width="100%">
</div>

| Step | Do | Details |
|---|---|---|
| 1. Tools | install an FPGA toolchain (**AMD Vivado** or **openXC7**), a bare-metal **RISC-V GCC** and Python; `source set-env.sh` checks them | [4.build](4.build/README.md#build-environment) |
| 2. Co-sim | run the HW/SW co-simulation: init, register access, link, RC-EP data exchange | [5.sim](5.sim/README.md) |
| 3. SW build | compile the bare-metal driver and test app | [4.build/sw_build](4.build/sw_build/README.md) |
| 4. HW build | synthesize, place, route, make the `.bit` (RC or EP) | [openXC7](4.build/hw_build.openXC7/README.md), [Vivado](4.build/README.md#hw-compilation) |
| 5. Deploy | program RC and EP boards, press reset, check link LED and payload | [below](#bringup-debug-bench-testing-and-demo) |

---
<a name="functional-verification"></a>

# Bringup, Debug, Bench Testing and Demo

### FPGA Board Setup

The SQRL board needs a custom JTAG cable, external power, and an open desktop chassis.

#### 1. Custom JTAG Cable

The board's JTAG connector does not fit the Xilinx Platform Cable's 14-pin plug.

<table align="center" style="border: none; border-collapse: collapse; width="60%">
  <tr style="border: none;">
    <td align="center" style="border: none;" width="60%">
      <img alt="FPGA JTAG connection" src="0.doc/pictures/FPGA-JTAG.jpg" width="60%">
    </td>
    <td align="center" style="border: none;" width="30%">
      <img alt="JTAG connector pinout on the board" src="0.doc/pictures/JTAG Connector Pinout on the Board.png" width="50%">
    </td>
  </tr>
  <tr style="border: none;">
    <td align="center" style="border: none;"><b>Custom JTAG Cable connecting the Xilinx Programmer to the board</b></td>
    <td align="center" style="border: none;"><b>JTAG Connector Pinout on the Board</b></td>
  </tr>
</table>

The board has a **Molex Pico-Lock 1.50 mm pitch male header**; DuPont cables do not fit. Buy **[Molex 0369200603 on Digi-Key](https://www.digikey.com/en/products/detail/molex/0369200603/10233020)** (female on both ends), cut it in half, and splice one end onto the Xilinx programmer's wires per this diagram:

<div align="center">
  <img alt="Acorn JTAG wiring diagram" src="0.doc/pictures/acorn-jtag-wiring-diagram.PNG" width="60%">
  <br><em>JTAG Connection Guide: Physical Pinout and Wiring Diagram.</em>
</div>

#### 2. External 12V Power Supply

Slot power is not enough to program or run the board. Feed 12 V through a 6-pin PCIE connector from an ATX supply.

<div align="center">
  <img alt="External 12 V power connection" src="0.doc/pictures/External 12V power connection.jpg" width="40%">
  <br><em>External 12V power connection.</em>
</div>

#### 3. Final Assembly

<div align="center">
  <img alt="Complete FPGA system mounted in a PCIE slot" src="0.doc/pictures/The complete FPGA system mounted in a PCIe slot.jpg" width="50%">
  <br><em>The complete FPGA system mounted in a PCIE slot.</em>
</div>

#### 4. JTAG Connectivity Test

**Vivado Hardware Manager** must detect the programmer and the `xc7a200t_0` FPGA:

<div align="center">
  <img alt="Successful device detection in Vivado Hardware Manager" src="0.doc/pictures/Successful device detection in Vivado Hardware Manager.png" width="50%">
  <br><em>Successful device detection in Vivado Hardware Manager.</em>
</div>

### Test Jig
- **PCB:** **openPCIE Backplane** ([1.pcb](1.pcb/)), with slots for RC, EP and the switch, on external 12 V.
- **FPGA boards:** two **SQRL Acorn CLE-215+**, one RC, one EP.
- **JTAG:** two **Xilinx Platform Cable USB**, each with the custom adapter.

<div align="center">
  <img alt="Validation environment for the direct connection" src="0.doc/pictures/openPCIE-direct-connection-validation-environment.jpg" width="60%">
  <br>
  <em>The complete hardware validation environment for the Direct connection test.</em>
</div>

#### The "Dual-PC" JTAG Approach
**PC 1** drives the RC's JTAG, **PC 2** the EP's. No cable swapping, no flashing per iteration, and two **Vivado Hardware Manager** ILAs triggering at once show a transaction from both sides of the link.

### Test Procedure

1. Insert both FPGA cards into the **openPCIE Backplane** and connect **12 V**.
2. Program the RC from **PC 1** and the EP from **PC 2** (Vivado Hardware Manager).
3. Press and release the backplane's **reset button**: the RC enumerates and links with the EP. Each press re-initializes the link, no re-programming needed.

**Goal:** the RC enumerates, writes a payload to the EP, the EP stores it in its BRAM, and the RC reads it back (**Memory Write** and **Memory Read**).

### Bench Validation Steps

1. **LEDs:** the RC's **4 user LEDs** show **link status**; the EP's show the received data.
2. **ILA:** Vivado's Integrated Logic Analyzer on both PCs shows the data sent and received, its timing, and the transaction details.

### Bench Validation Results

**Verified on hardware, x1 Gen2:** link up and payload transfer, RC to EP.

- RC board: LED **A3** lit = PCIE link up.
- EP board: the LEDs show the payload. The RC sent decimal **6**, binary **`0110`**, and the LEDs match.

<table align="center" style="border: none; border-collapse: collapse;">
  <tr style="border: none;">
    <td align="center" style="border: none;">
       <img alt="LEDs showing link up" src="0.doc/pictures/led_link_up.jpg" width="60%">
    </td>
    <td align="center" style="border: none;">
       <img alt="LEDs showing the data payload" src="0.doc/pictures/led_data_payload.jpg" width="60%">
    </td>
  </tr>
  <tr style="border: none;">
    <td align="center" style="border: none;"><b>RC-LED-Link-Up</b></td>
    <td align="center" style="border: none;"><b>EP-LED-Data-Payload</b></td>
  </tr>
</table>

### Interoperability with a GateMate endpoint

Our RC against [openCologne-PCIE](https://github.com/chili-chips/openCologne-PCIE)'s GateMate endpoint on its ULX5M-M2 card, both in the backplane, Gen1 x1, both ends open source. One command loads both FPGAs, runs PIO and DMA both ways, and prints PASS or FAIL. Two demos send pictures from one PC to another over PCIe only ([the test and the demos](https://github.com/chili-chips/openCologne-PCIE/blob/main/6.test/2.a7rc-tests/README.md)).

<div align="center">
  <img alt="The openPCIE backplane with the Artix-7 RC on its baseboard and openCologne-PCIE's ULX5M-M2 card with a GateMate, a Xilinx Platform Cable USB and a Raspberry Pi Pico as JTAG probes" src="0.doc/pictures/A7RC-with-ULX5M-M2.png" width="60%">
  <br><em>Our Artix-7 RC and the GateMate endpoint in the backplane, each with its own JTAG probe</em>
</div>

<div align="center">
  <img alt="The interoperability setup: a PC drives the Artix-7 RC over a Xilinx Platform Cable USB and fpgacapZero's JTAG window; in the RC, eduBOS5 runs the test and the GateMate endpoint's DMA writes and reads 256 KB of host memory over PCIe Gen1 x1; in the demos a Raspberry Pi Pico reads the GateMate's JTAG pins as SPI, and a second PC shows the picture" src="0.doc/pictures/a7rc-gatemate-interop.drawio.png" width="90%">
  <br><em>The test and the demos (<a href="0.doc/pictures/a7rc-gatemate-interop.drawio">draw.io source</a>)</em>
</div>

**eduBOS5 runs the test.** The RC has no DMA of its own: the endpoint's DMA moves the data. Our RISC-V CPU does the rest, from 8 KB of firmware (`make INTEROP=1 PIO_BURST=1`, [3.sw](3.sw/README.md#5-interoperability-test-with-an-endpoints-dma)):

1. **Enumerates** the endpoint: its BARs, Memory Space, Max_Payload_Size.
2. **Times PIO:** single and burst writes and reads in BAR0 and BAR2.
3. **Drives the DMA:** the endpoint writes 248 KB into the host memory and reads it back, and its checker compares every pixel. 100 rounds at Max_Payload_Size 128, then 256, then one flipped bit that the checker must find.
4. **Writes the report** into the host memory, with the endpoint's link counters. The PC reads it over JTAG.
5. **In the demos,** it takes a picture from the PC, or draws one (640x360, 16 colours) from a short description, for the endpoint's DMA to fetch.

**Results:** 219.2 MB/s into the host memory and 222.3 MB/s out of it, and 34 minutes without an error.

**More:**
- The setup, how to run it, its output and the 34-minute run: [openCologne-PCIE's test](https://github.com/chili-chips/openCologne-PCIE/blob/main/6.test/2.a7rc-tests/README.md#interoperability-test)
- A picture, a game and a drawing page from one PC to another: [the demos](https://github.com/chili-chips/openCologne-PCIE/blob/main/6.test/2.a7rc-tests/README.md#demos)
- The firmware, its report and the picture modes: [3.sw](3.sw/README.md#5-interoperability-test-with-an-endpoints-dma)
- The host memory, its JTAG window and the build: [2.rtl](2.rtl/README.md#host-memory-for-an-endpoints-dma)
- Why the GateMate's SerDes PLL needed a higher gain with our backplane's spread-spectrum clock: [PHY settings](https://github.com/chili-chips/openCologne-PCIE/blob/main/6.test/2.a7rc-tests/README.md#phy-settings)

#### Primary References
- [PCIE Utils](https://mj.ucw.cz/sw/pciutils)
- [Debug PCIE issues using 'lspci' and 'setpci'](https://adaptivesupport.amd.com/s/article/1148199?language=en_US)
- Using [busybox (devmem)](0.doc/using-busybox-devmem-for-reg-access.txt) for register access
- [fpgacapZero](https://github.com/lcapossio/fpgacapZero), open-source on-chip logic analyzer, our replacement for the closed-source ChipScope ILA ([2.rtl](2.rtl/README.md#on-chip-debug-fpgacapzero))

#### Secondary References
PCIE Protocol Analyzers
- [PCIE Sniffing](https://ctf.re/pcie/experiment/linux/keysight/protocol-analyzer/2024/03/26/pcie-experiment-1)
- [Stark 75T Card](https://www.ebay.com/itm/396313189094?var=664969332633)
- [ngscopeclient](http://www.ngscopeclient.org/protocol-analysis)
- [PCI Leech](https://github.com/ufrisk/pcileech)
- [PCI Leech/ZDMA](https://github.com/ufrisk/pcileech-fpga/tree/master/ZDMA)
- [LiteX PCIE Screamer](https://github.com/enjoy-digital/pcie_screamer)
- [LiteX PCIE Analyzer](https://github.com/enjoy-digital/pcie_analyzer)
- [Wireshark PCIe Dissector](https://github.com/antmicro/wireshark-pcie-dissector)
- [PCIe Tool Hunt](https://scolton.blogspot.com/2023/05/pcie-deep-dive-part-1-tool-hunt.html)
- [PCIe network simulator](https://github.com/antmicro/warp-pipe)
- [An interesting PCIE tidbit: Peer-to-Peer communication](https://xilinx.github.io/XRT/2025.1/html/p2p.html). Also see [this](https://xillybus.com/tutorials/pci-express-tlp-pcie-primer-tutorial-guide-1)
- [NetTLP - An invasive method for intercepting PCIE TLPs](https://haeena.dev/nettlp)
- [PCIe on STM32MP257 with ngscopeclient](https://www.youtube.com/watch?v=qxdK3mjHNBM)
- [opensource PCIE Controller](https://www.mdpi.com/2076-3417/16/7/3409)

--------------------

# Project Status

All six parts of the plan are done.

#### `PART 1. Mini PCIE Backplane PCB`

Consumer RCs are soldered onto the motherboard, and FPGA boards are built as EPs: they expect clock, reset and sideband signals from the slot. Only professional systems (VPX, VITA 46.4) put RC and EP on add-on cards. No suitable ready-made backplane existed, so we built one: a mini backplane that gives the PCIE context of a motherboard, minus the soldered-down RC. **[Envox.eu](https://www.envox.eu)** developed the PCB.

 - ✅ Requirements document.
 - ✅ Components, schematic and PCB layout.
 - ✅ Review and iteration for 5 GT/s (PCIE Gen2), high-speed traces simulated with openEMS.
 - ✅ Prototype manufactured, brought up, Signal Integrity checked with AMD's on-chip IBERT.
 - ✅ Second batch with all improvements; design files released with full documentation.

#### `PART 2. Project setup and preparatory activities`
 - ✅ FPGA boards and PCIE accessories procured.
 - ✅ Prototype system brought up with proprietary RTL IP, SW driver, TestApp and Vivado.

#### `PART 3. Initial HW/SW implementation`
 - ✅ Open RTL that mimics the proprietary PCIE RC.
 - ✅ Open bare-metal driver for the RC, on the RISC-V SoC, no Linux ([SW Architecture](#sw-architecture)).
 - ✅ RISC-V SoC with the PCIE RC as its main peripheral.

#### `PART 4. HW/SW co-simulation using full PCIE EP model`

Planned as a simple EP BFM; grown, after NLnet's questions, into a full SoC co-simulation with **[wyvernSemi](https://github.com/wyvernSemi/pcievhost)** onboard. Their VProc models the RISC-V CPU and its SW, and their PCIE model provides an EP with a configurable configuration space, paired with our RC RTL.

 - ✅ PCIE model extended for more configurable EP capabilities.
 - ✅ Testbench built; testcases run and debugged.
 - ✅ EP model, TB and sim environment documented for reuse in other projects.

#### `PART 5. Integration, testing and iterative design refinements`
 - ✅ Proprietary elements of the PART 2 prototype replaced one by one with ours (except Vivado and TestApp), tested along the way.

#### `PART 6. Prepare Demo and port it to openXC7`

 - ✅ Open PIO TestApp and demo.
 - ✅ Design built with _openXC7_; issues reported and worked with the developers.

_ScalePNR_ was planned as a fallback for _nextpnr-xilinx_'s timing shortcomings; it was not needed. The _nextpnr-xilinx_ bitstream brings the link up at **Gen2** on hardware, as Vivado does. That took six fixes: one latent RTL bug and five workarounds for openXC7 defects, documented with the filed issues in [4.build/hw_build.openXC7](4.build/hw_build.openXC7/README.md).

The design now builds with [_openXC7_](https://lnkd.in/p/gsDArjSt) (1.0.0, now main), what _"ScalePNR"_ evolved into: _Yosys_ with integrated _**Slang**_ (0.72 or later, from the OSS CAD Suite), _**nextpnr-himbaechel**_ and _**fpga-as**_. Slang makes the sv2v prep step unnecessary; sv2v stays as a cross-check option. We assemble with _fasm2frames_ and _xc7frames2bit_; _fpga-as_ 1.0.0 wrote one GTP setting wrong ([#12](https://github.com/chili-chips/openPCIE/issues/12)). The new toolchain's bitstreams are not tested on hardware yet; the Gen2 result is from the earlier flow ([versions](4.build/README.md#tool-versions)).

--------------------

### Beyond the plan

- **x4 and Gen2.** The RC builds as x4 Gen1 (default), x4 Gen2 or x1 Gen2, with the user clock scaled to the link (62.5, 125 or 250 MHz). The x4 co-simulation passes; x4 Gen2's 250 MHz is the tight one ([timing](4.build/README.md#openxc7-timing-closure-gap)). On hardware, the x4 link trained before the user-clock fix; x4 TLP traffic is not re-tested yet ([2.rtl](2.rtl/README.md#link-width-speed-and-user-clock)).
- **eduBOS5, our own RISC-V core.** It replaces PicoRV32 as the default CPU, with twice its IPC: the board firmware (`PIO_BURST=0`, x1 Gen1, 2026-10) finished in 390.2 µs instead of 667.2 µs. Its 3-state form is the only core here that closes 250 MHz in Vivado (the core alone), with no multicycle paths. Checked against the ISA with riscv-formal ([eduBOS5](2.rtl/0.common.opensource/src/CPU.eduBOS5/README.md)).
- **PIO bursts.** The SOC hands TLPs to the firmware whole, header and payload, through two block RAM windows, in the same layout as openCologne-PCIE. A Memory Write or Read carries up to 32 DW in one TLP: in simulation, 3.5x the throughput of 1-DW requests for writes and 7.6x for reads. Incoming TLPs queue in a ring, so none is lost ([3.sw](3.sw/README.md#4-pio-throughput-bursts-against-1-dw-requests), [4.build](4.build/README.md#the-register-map)).
- **Interoperability with a GateMate endpoint.** openCologne-PCIE's M.2 card runs PIO, bursts and its own DMA against our RC on the backplane, both ends open source: 219.2 MB/s into the RC's new host memory and 222.3 out of it, at Gen1 x1. 34 minutes ran without an error. One command repeats it ([setup and eduBOS5's role](#interoperability-with-a-gatemate-endpoint), [2.rtl](2.rtl/README.md#host-memory-for-an-endpoints-dma), [the test](https://github.com/chili-chips/openCologne-PCIE/blob/main/6.test/2.a7rc-tests/README.md)).
- **RC-switched in simulation.** A switch model behind the link (two endpoints, two empty ports) runs the RC-switched firmware end to end, enumeration through memory traffic ([5.sim](5.sim/README.md#rc-switched-a-switch-behind-the-link)).
- **A PCIE TLP decoder in WaveCrux.** Our experimental TLP decoder is now Ferrite's official `pcie-tlp` decoder in [wavecrux-decoders](https://github.com/Ferrite-Engineering/wavecrux-decoders/tree/main/decoders/pcie-tlp): every TLP of the co-simulation, named and paired, in the waveform viewer ([5.sim](5.sim/README.md#wavecrux-decoders)).

--------------------

### Academia Outreach
openPCIE is the basis of several Master's theses at the Faculty of Electrical Engineering, University of Sarajevo (ETF Sarajevo), among them those of Anes Vrce and [Aladin Brdar](https://www.linkedin.com/posts/abrdar1_proud-to-share-that-i-have-successfully-share-7512945056492904448-Ugtq/), shown here presenting his work on its hardware, software and simulation.

<div align="center">
 <img alt="Aladin Brdar presenting his work on the openPCIE platform at ETF Sarajevo" src="0.doc/pictures/Aladin-Brdar-Master-Thesis-Oct2026.png" width="80%">
</div>

--------------------

### Acknowledgements
We are grateful to **NLnet Foundation** for their sponsorship of this development activity.

<div align="center">
   <a href="https://nlnet.nl/project/openPCIe2-RootComplex"><img width="30%" alt="NLnet logo" src="0.doc/artwork/NLnet-logo.png"></a>
   <a href="https://nlnet.nl/core"><img width="15%" alt="NGI Zero, Next Gen Internet" src="0.doc/artwork/NGI0-logo.png"></a>
</div>

This project was funded through the NGI0 Core Fund, a fund established by NLnet with financial support from the European Commission's Next Generation Internet programme, under the aegis of DG Communications Networks, Content and Technology under grant agreement No 101092990.


The **wyvernSemi**'s wisdom and contribution made a great deal of difference -- Thank you, we are honored to have you on the project.

<div align="center">
 <a href="https://github.com/wyvernSemi"><img width="15%" alt="wyvernSemi-Logo" src="0.doc/artwork/wyvernSemi-logo-rounded.png"></a>
</div>

The **Envox**, our next-door buddy, is responsible for the birth of our backplane, which we like to call BB (not to be mistaken for their gorgeous blue beauty [BB3](https://www.envox.eu/eez-bb3))

<div align="center">
  <a href="https://www.envox.eu"><img alt="EEZ / Envox logo" width="25%" src="0.doc/artwork/EEZ-web-logo.png"></a>
</div>

<div align="center">
  <a href="https://github.com/chili-chips/openCologne-PCIE"><img alt="openCologne-PCIE logo" width="15%" src="0.doc/artwork/openCologne-PCIE.hex.png"></a>
</div>

**KiCad** turns electrical idea into a manufacturable board. **openXC7**, with **Yosys** at its core, turns RTL into a loadable FPGA bitfile. **PeakRDL** turns our SystemRDL file into CSR RTL+headers+RegMap docs. **WaveCrux** greatly facilitates waveform decoding and viewing. **fpgacapZero** is our open on-chip logic analyzer, in place of the closed-source ChipScope ILA. But, that's not everything that made this project possible -- Thank you all for these wonderful opensource tools :sparkles:.

<div align="center">
  <a href="https://www.kicad.org"><img alt="KiCad logo" width="25%" src="0.doc/artwork/kicad_logo.png"></a>
  <a href="https://www.openems.de"><img alt="openEMS logo" width="15%" src="0.doc/artwork/openEMS.logo.short.noBG.png"></a>
</div>

<div align="center">
  <a href="https://github.com/openXC7"><img alt="openXC7 logo" width="30%" src="0.doc/artwork/openXC7.logo.png"></a>
  <a href="https://www.symbioticeda.com"><img alt="Symbiotic EDA logo" width="25%" src="0.doc/artwork/symbioticeda.logo.png"></a>
</div>

<div align="center">
  <a href="https://peakrdl.readthedocs.io"><img alt="PeakRDL logo" width="14%" src="0.doc/artwork/PeakRDL.logo.png"></a>
  <a href="https://www.yosyshq.com"><img alt="YosysHQ logo" width="25%" src="0.doc/artwork/YosysHQ.logo.png"></a>
</div>

<div align="center">
  <a href="https://wavecrux.app"><img alt="WaveCrux logo" width="35%" src="0.doc/artwork/WaveCrux.logo.png"></a>
  <a href="https://verilator.org"><img alt="Verilator logo" width="25%" src="0.doc/artwork/Verilator.logo.png"></a>
  <a href="https://github.com/steveicarus/iverilog"><img alt="Icarus Verilog logo" width="15%" src="0.doc/artwork/Icarus-Verilog.logo.png"></a>
  <a href="https://que.no/janushdl/"><img alt="JanusHDL logo" width="25%" src="0.doc/artwork/JanusHDL.logo.png"></a>
  <a href="https://github.com/lcapossio/fpgacapZero"><img alt="fpgacapZero logo" width="12%" src="0.doc/artwork/fcapz.logo.png"></a>
</div>

<div align="center">
  <a href="https://github.com/MikePopoloski/slang"><img alt="MikePopoloski slang logo" width="25%" src="0.doc/artwork/slang.logo.png"></a>
  <a href="https://www.drawio.com"><img alt="draw.io logo" width="25%" src="0.doc/artwork/drawio.logo.png"></a>
  <a href="https://www.chipsalliance.org/projects"><img alt="Chips Alliance SV Tools logo" width="15%" src="0.doc/artwork/ChipsAlliance-SV-Tools.logo.png"></a>
  <a href="https://github.com/chipsalliance/verible"><img alt="Verible logo" width="25%" src="0.doc/artwork/Verible.logo.png"></a>
  <a href="https://github.com/trabucayre/openFPGALoader"><img alt="openFPGALoader logo" width="20%" src="0.doc/artwork/openFPGAloader.logo.png"></a>
  <a href="https://github.com/chili-chips/eduBOS5"><img alt="eduBOS5 logo" width="17%" src="0.doc/artwork/eduBOS5.logo.png"></a>
  <a href="https://github.com/YosysHQ/picorv32"><img alt="PicoRV32 logo" width="20%" src="0.doc/artwork/picoRV32.logo.png"></a>
  <a href="https://riscv.org"><img alt="RISC-V logo" width="12%" src="0.doc/artwork/RISC-V-logo.svg"></a>
  <a href="https://www.cprover.org/ebmc/"><img alt="EBMC logo" width="20%" src="0.doc/artwork/EBMC.logo.png"></a>
  <a href="https://www.ngscopeclient.org"><img alt="ngscopeclient logo" width="20%" src="0.doc/artwork/ngscopeclient.logo.png"></a>
  <a href="https://github.com/enjoy-digital/litex"><img alt="LiteX logo" width="10%" src="0.doc/artwork/LiteX.logo.png"></a>
</div>


### Crowd Supply Campaign
 - [Info Page](https://www.chili-chips.xyz/openpcie-backplane-put-your-fpga-in-control), [Intro Video](https://www.canva.com/design/DAHXSTcjxEc/odZj_VbgU20EEeZ1zuJlJA/watch?utm_content=DAHXSTcjxEc&utm_campaign=designshare&utm_medium=link2&utm_source=uniquelinks&utlId=h8306e0024f)
 - [Hackster](https://www.hackster.io/chili-chips-ba/openpcie-backplane-76fdb0)
 - [Elecrow](https://www.hackster.io/ElecrowOfficial/projects)

<div align="center">
  <a href="https://www.crowdsupply.com"><img alt="Crowd Supply logo" width="50%" src="0.doc/artwork/CrowdSupply.logo.png"></a>
  <a href="https://www.oshwa.org"><img alt="Open Source Hardware logo" width="20%" src="0.doc/artwork/oshw-logo-filled-black.png"></a>
</div>

<div align="center">
  <a href="https://www.hackster.io/chili-chips-ba/openpcie-backplane-76fdb0"><img alt="Hackster logo" width="25%" src="0.doc/artwork/Hackster-logo.png"></a>
  <a href="https://www.elecrow.com"><img alt="Elecrow logo" width="25%" src="0.doc/artwork/Elecrow-logo.png"></a>
  <a href="https://www.kickstarter.com"><img alt="Kickstarter logo" width="25%" src="0.doc/artwork/kickstarter.logo.png"></a>
</div>


### Community Outreach

**Spotlight:** all four FPGA vendors on one PCIe Gen2 bridge: AMD, Altera, Lattice and Microchip. Andrew E Wilson, [on LinkedIn, 2026-06-23](https://lnkd.in/p/gVvjjPip): *"It's fun bringing all the FPGA vendors together for PCIe. [...] How do we get one DMA transaction to talk to them all?"*

<div align="center">
  <a href="https://lnkd.in/p/gVvjjPip"><img width="60%" alt="Andrew E Wilson's LinkedIn post: AMD, Altera, Lattice and Microchip FPGA boards on one PCIe Gen2 bridge" src="0.doc/pictures/linkedin-all-fpga-vendors-pcie.png"></a>
</div>

- [2026-11-01, LinkedIn](https://lnkd.in/p/g3Qi_uvv)
- [2026-10-25, LinkedIn](https://lnkd.in/p/gNncVdNv)
- [2026-10-20, LinkedIn (Ferrite)](https://lnkd.in/p/g-yGBEU8)
- [2026-10-20, Hacker News](https://news.ycombinator.com/item?id=50162122)
- [2026-10-20, Mastodon](https://mastodon.social/@chili_chips/117472074410775767)
- [2026-10-19, daily.dev](https://daily.dev/posts/openpcie-fpga-root-complex-openbackplane-edubos5-risc-v-co-sim-cxzgaujjr)
- [2026-10-10](https://www.linkedin.com/feed/update/urn:li:activity:7509048253993242624?commentUrn=urn%3Ali%3Acomment%3A%28activity%3A7509048253993242624%2C7514858764861104128%29&dashCommentUrn=urn%3Ali%3Afsd_comment%3A%287514858764861104128%2Curn%3Ali%3Aactivity%3A7509048253993242624%29)
- [2026-10-05](https://lnkd.in/p/gVDkcKni)
- [2026-09-15](https://www.linkedin.com/posts/chili-chips_opensource-pcie-activity-7505034443674251264-eed-?utm_source=share&utm_medium=member_desktop&rcm=ACoAAAJv-TcBSi_5ff0VNMrInrT-xg44YF3jnyU)
- [2026-01-26](https://www.linkedin.com/posts/chili-chips_fpga-pcie-riscv-activity-7421756737285734400-Lzlv?utm_source=share&utm_medium=member_desktop&rcm=ACoAAAJv-TcBSi_5ff0VNMrInrT-xg44YF3jnyU)
- [2025-12-19](https://www.linkedin.com/posts/chili-chips_opensource-fpga-gatemate-activity-7407180369269223424-laCE?utm_source=share&utm_medium=member_desktop&rcm=ACoAAAJv-TcBSi_5ff0VNMrInrT-xg44YF3jnyU)
- [2025-08-17](https://www.linkedin.com/pulse/pcie-model-c-simon-southwell-m2fve/?trackingId=CA4nW3if5DVRR%2BXN%2FIkQoQ%3D%3D)
- [2025-07-22](https://www.linkedin.com/posts/simon-southwell-7684482_pcie-vhdl-nvc-activity-7354160318052220929-K0Ku?utm_source=share&utm_medium=member_desktop&rcm=ACoAAAJv-TcBSi_5ff0VNMrInrT-xg44YF3jnyU)
- [2025-04-03](https://www.linkedin.com/feed/update/urn:li:activity:7313386031125303296?commentUrn=urn%3Ali%3Acomment%3A%28activity%3A7313386031125303296%2C7313594045216223236%29&dashCommentUrn=urn%3Ali%3Afsd_comment%3A%287313594045216223236%2Curn%3Ali%3Aactivity%3A7313386031125303296%29)

**Contributions upstream** from this project: issues, ideas, offers and test cases, open and closed. Thanks to the maintainers who attended to them. Details of the open ones: [openXC7 findings](4.build/hw_build.openXC7/README.md#openxc7-findings).

<table>
<tr><th><sub>Tool</sub></th><th><sub>Contribution</sub></th><th><sub>What</sub></th><th><sub>State</sub></th></tr>
<tr><td><sub>openXC7 nextpnr</sub></td><td><sub><a href="https://github.com/openXC7/nextpnr/issues/21">nextpnr#21</a></sub></td><td><sub>GT attribute defaults differ from Xilinx's</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>openXC7 nextpnr</sub></td><td><sub><a href="https://github.com/openXC7/nextpnr/issues/182">nextpnr#182</a></sub></td><td><sub><code>set_multicycle_path</code>: <code>-from</code> drops the constraint; inferred registers cannot be selected</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>fpga-assembler</sub></td><td><sub><a href="https://github.com/lromor/fpga-assembler/commit/282ef7c2"><code>282ef7c2</code></a></sub></td><td><sub><code>fpga-as</code> writes <code>RXCDR_CFG</code> wrong on every GTP lane</sub></td><td><sub>fixed upstream, not yet in the toolchain</sub></td></tr>
<tr><td><sub>Yosys</sub></td><td><sub><a href="https://github.com/YosysHQ/yosys/issues/6498">yosys#6498</a></sub></td><td><sub>wrong <code>IBUFDS_GTE2.CLKSWING_CFG</code> default</sub></td><td><sub>closed (fixed on Yosys main by <a href="https://github.com/YosysHQ/yosys/pull/6562">yosys#6562</a>, in the OSS CAD Suite 2026-12-09; our workaround removed, <a href="https://github.com/chili-chips/openPCIE/issues/5">#5</a>)</sub></td></tr>
<tr><td><sub>Yosys</sub></td><td><sub><a href="https://github.com/YosysHQ/yosys/issues/6573">yosys#6573</a></sub></td><td><sub><code>abc9</code> drops alias names of a net, so XDC <code>get_nets</code> misses them</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>openXC7 nextpnr</sub></td><td><sub><a href="https://github.com/openXC7/nextpnr/issues/251">nextpnr#251</a></sub></td><td><sub><code>-o timing-opt</code> measured at x4 Gen2 (+8%/+9%, -12% by seed); a post-route setup pass, the step Vivado closes 250 MHz with</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>nextpnr</sub></td><td><sub><a href="https://github.com/YosysHQ/nextpnr/issues/1954">YosysHQ/nextpnr#1954</a></sub></td><td><sub>the same post-route critical-path pass for upstream himbaechel</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>fpga-assembler</sub></td><td><sub><a href="https://github.com/lromor/fpga-assembler/issues/66">lromor/fpga-assembler#66</a></sub></td><td><sub>compressed bitstreams (Multiple Frame Write), as Vivado makes</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>sv-elab</sub></td><td><sub><a href="https://github.com/povik/sv-elab/issues/282">sv-elab#282</a></sub></td><td><sub>no <code>real</code> parameters on primitives (<code>MMCME2_ADV</code>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/openPCIE/issues/1">#1</a></sub></td><td><sub>0.17.0: what simulates and what does not</sub></td><td><sub>closed (all of it simulates since 0.21.0)</sub></td></tr>
<tr><td><sub>Yosys, sv-elab</sub></td><td><sub><a href="https://github.com/YosysHQ/yosys/issues/6499">yosys#6499</a>, <a href="https://github.com/povik/sv-elab/issues/72">sv-elab#72</a></sub></td><td><sub><code>read_slang</code> rejects the <code>specify</code> blocks of <code>xilinx/cells_sim.v</code></sub></td><td><sub>closed (fixed by <a href="https://github.com/YosysHQ/yosys/pull/6512">yosys#6512</a>, in the OSS CAD Suite 2026-12-17)</sub></td></tr>
<tr><td><sub>EBMC</sub></td><td><sub><a href="https://github.com/diffblue/hw-cbmc/issues/2662">hw-cbmc#2662</a></sub></td><td><sub>6.3: a package function brought in with <code>import p::*;</code> is unknown (eduBOS5 proofs, <a href="https://github.com/chili-chips/openPCIE/issues/10">#10</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>checkrtl</sub></td><td><sub><a href="https://github.com/chipsalliance/uhdm2rtlil/issues/2001">uhdm2rtlil#2001</a></sub></td><td><sub>rules <code>cdcdup</code> and <code>reconv</code> take the mux of two PLL outputs (our <code>pipe_clk</code>) as asynchronous to them</sub></td><td><sub>closed (fixed in <code>e5d9d06f</code>, our CI pin; waivers removed)</sub></td></tr>
<tr><td><sub>checkrtl</sub></td><td><sub><a href="https://github.com/chipsalliance/uhdm2rtlil/issues/2236">uhdm2rtlil#2236</a></sub></td><td><sub>the same for rule <code>rstsync</code> (<code>init_ctrl</code> <code>drp_clk_rst_r1</code>)</sub></td><td><sub>fixed in <code>eb697cc5</code> (waiver removed)</sub></td></tr>
<tr><td><sub>checkrtl</sub></td><td><sub><a href="https://github.com/chipsalliance/uhdm2rtlil/issues/1964">uhdm2rtlil#1964</a></sub></td><td><sub>the same for rule <code>cdc</code></sub></td><td><sub>closed (fixed in <code>e5d9d06f</code>, our CI pin)</sub></td></tr>
<tr><td><sub>EBMC</sub></td><td><sub><a href="https://github.com/diffblue/hw-cbmc/issues/2341">hw-cbmc#2341</a></sub></td><td><sub>6.2 rejects a 1-bit enum (eduBOS5 proofs)</sub></td><td><sub>closed (fixed in 6.3)</sub></td></tr>
<tr><td><sub>openXC7 nextpnr</sub></td><td><sub>nextpnr#84, #88, #90, #92, #93, #94, #146</sub></td><td><sub>GT PLL settings; <code>TXPI_SYNFREQ_PPM</code>; unconstrained clock timed at 12 MHz; <code>--placer sa</code>; truncated FASM assembled; contradicting GT <code>LOC</code>; falling-edge FFs</sub></td><td><sub>fixed on main, not yet released</sub></td></tr>
<tr><td><sub>openXC7 nextpnr</sub></td><td><sub>PRs nextpnr#145, #149, #150, #152, #153, #154</sub></td><td><sub><code>set_multicycle_path</code>: setup sign, Fmax, skew, tag check, XDC selectors, LUT-RAM tags</sub></td><td><sub>merged on main, not yet released</sub></td></tr>
<tr><td><sub>openXC7 nextpnr</sub></td><td><sub><a href="https://github.com/openXC7/nextpnr/issues/183">nextpnr#183</a></sub></td><td><sub><code>BEL</code> attribute: the reported name is rejected, an accepted one ignored</sub></td><td><sub>closed (fixed on main by <a href="https://github.com/openXC7/nextpnr/pull/192">nextpnr#192</a>, not yet released)</sub></td></tr>
<tr><td><sub>openXC7 nextpnr-xilinx</sub></td><td><sub><a href="https://github.com/openXC7/nextpnr-xilinx/issues/100">nextpnr-xilinx#100</a></sub></td><td><sub><code>IBUFDS_GTE2.O</code> driving a GT and a <code>BUFG</code>: dead fabric clock</sub></td><td><sub>closed (fixed on main)</sub></td></tr>
<tr><td><sub>EBMC</sub></td><td><sub>hw-cbmc#2274</sub></td><td><sub>6.1: a typed parameter passed to a child parameter</sub></td><td><sub>closed (fixed in 6.2)</sub></td></tr>
<tr><td><sub>WaveCrux</sub></td><td><sub>wavecrux#22</sub></td><td><sub>decoder transactions drawn at the wrong time (time units)</sub></td><td><sub>closed (fixed in 1.0.1)</sub></td></tr>
</table>

Numbers without a link were filed from an account that is no longer available. JanusHDL has no public tracker (closed source, so it can read encrypted IP): its issues are in our repos, under the [`JanusHDL` label](https://github.com/issues?q=org%3Achili-chips+label%3AJanusHDL).

### Community Involvement

Want to help the open PCIE community grow? See [Contributions](CONTRIBUTING.md).

**Independent verification.** [openpcie-uvm](https://github.com/Sandeep-bhardwaj/openpcie-uvm) by Sandeep-bhardwaj (MIT, Oct 2026) is a UVM environment for our `riscv_pcie_soc` (now `soc_top`) on Vivado xsim: the AXI4-Stream TLP port under backpressure, the bridge registers, completion capture, reset in mid-traffic. It tests openPCIE at `6e48e11` (July 2026), above the hard block; PCIE protocol is out of its scope. Its three findings, and where they stand on `main`:

| Finding | On `main` |
|---|---|
| RTL-SIM-001: `ram` written by both `$readmemh` and an `always_ff` (VCS refuses it) | fixed: a plain `always` |
| TX-PROTO-004: the TX state machine tests `tready` a cycle early; a stalling sink loses the TLP header | TX state machine rewritten in `2d810aa` to hold each beat until `tvalid && tready`, and again on 2026-11-27 (payload windows); not re-run with its tests |
| REG-004: register writes ignore address bit 5 | the registers are now generated from SystemRDL (`csr.sv`, bridged by `soc_csr.sv`); not re-checked |

Its tests drive the register map before 2026-11-27 (header and data registers), which the payload windows replaced.

Questions are welcome ===> [![issues](https://badgen.net/github/open-issues/chili-chips/openPCIE?label=issues)](https://github.com/chili-chips/openPCIE/issues).

--------------------

### Future outlook

Next: **openPCIE3**, a 24-lane Gen3 backplane with Optical Copper Link (OCuLink), around the Diodes PI7C9X3G1224GP switch (PCIE 3.1, 24 lanes, 12 ports). It links one or two PCs, each over an x4 OCuLink cable, to four x4 EP connectors (two slots, two M.2).

Main use: a PC I/O extender for compute, storage or I/O cards, e.g. for open-source AI servers. The PC drives REFCLK and reset over the cable, so the board needs no local clock or reset generator. Design input is welcome in [#2](https://github.com/chili-chips/openPCIE/issues/2).

--------------------

### GenAI

Our repo may contain elements of work facilitated by the modern GenAI tools <img alt="Claude" height="16" src="https://cdn.simpleicons.org/claude/D97757">, used under strict guidance and tight supervision of the blood-and-flesh developers, and solely as suggestions.

In the end, it is us, the human devs, who are fully responsible for any shortfalls you may uncover while tapping into repo resources.

--------------------

### Star and cite

If this project helps your work, give it a ⭐ and cite it 📚:

> Chili.CHIPS (2027). *openPCIE: an open-source PCIe backplane and RTL*. https://github.com/chili-chips/openPCIE

```bibtex
@software{openpcie,
  author = {{Chili.CHIPS}},
  title  = {openPCIE: an open-source PCIe backplane and RTL},
  year   = {2027},
  url    = {https://github.com/chili-chips/openPCIE}
}
```

--------------------
#### End-of-Document
