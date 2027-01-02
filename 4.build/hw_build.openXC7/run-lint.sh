#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lint of the opensource RTL (2.rtl/0.common.opensource/src). The phases and
# their rules are qa-kit's (qa-kit/lint/lint-lib.sh, the same in every repo):
# tags, verilator, yosys, reset, init, ram, iob, strobe, checkrtl, slang,
# verible; the kit module vivado adds cdc, check-timing and methodology (one
# Vivado synthesis, about 3 min; not in CI). This file is openPCIE's
# configuration of it, and its additions to the kit's phases:
#   verilator  also with LintCrux's waiver list (lintcrux_build/lintcrux.vlt),
#              in the default build: a warning accepted here and not there
#              would turn the LintCrux gate red, so it is a finding here
#   reset      also eduBOS5 alone with RV32M and the counters
#   init       also eduBOS5 alone
#   iob        the GTP and clock pins are skipped, the slow pins (LEDs,
#              PERST#) waived by name
#   checkrtl   the data registers (-data) and clock buffers (-clock-buffers)
#              below; the XDC files of the build are the reference of rule sdc
#
# usage:  bash run-lint.sh [phase ...]      default: all phases
#         LANES=1 bash run-lint.sh            lint the x1 link (default x4)
#         GEN=2 bash run-lint.sh              lint the Gen2 build (default: link_pkg.sv's,
#                                             Gen1 at x4, Gen2 at x1)
#         CPU=picorv32 bash run-lint.sh       lint the PicoRV32 build (default edubos5;
#                                             edubos5_3stg: 3-state core)
#         LANES=1 INTEROP=1 bash run-lint.sh  lint the interop build (Vivado's ::interop):
#                                             RC_HOST_MEM, fpgacapZero (FCAPZ=1), x1 Gen1
#                                             on the connector's lane 0
#
# Source ../set-env.sh first. A phase whose tool is not found is skipped, and
# a skipped phase fails the run (LINT_ALLOW_SKIP=1 accepts it outside CI), so
# CI names the phases it has tools for; cdc, check-timing and methodology need
# Vivado (VIVADO). Waivers: inline .PIN (/*LINT:OK*/), and run-lint-waivers.txt.
#
# TODO: Verilator lints the SYN_YOSYS_BUG variant of the RTL, as the stubs have
#       no real parameters.

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
RTL=$REPO/2.rtl
SRC=$RTL/0.common.opensource
CSR=$REPO/4.build/csr_build/generated-files
. "$HERE/sources.sh"   # the design's file lists (2.rtl/top.filelist)
. "${QA_KIT:-$REPO/qa-kit}/lint/lint-lib.sh"

TOP=RC_opensource
PART=xc7a200tfbg484-3
LANES=${LANES:-4}
GEN=${GEN:-}
CPU=${CPU:-edubos5}
case $CPU in
  picorv32) OTHER_CPU=edubos5; CPU_DEF=SOC_CPU_PICORV32 ;;
  edubos5)  OTHER_CPU=picorv32; CPU_DEF="" ;;
  edubos5_3stg) OTHER_CPU=picorv32; CPU_DEF=SOC_EDUBOS5_3STG ;;
  *) echo "CPU must be picorv32, edubos5 or edubos5_3stg, got \"$CPU\""; exit 1 ;;
esac
# INTEROP=1: RC_HOST_MEM (the host memory, the Root Port setup) and FCAPZ=1,
# whose JTAG window it uses; Gen1 unless GEN says otherwise
INTEROP=${INTEROP:-0}
case $INTEROP in
  0) ;;
  1) [ "$LANES" = 1 ] || { echo "INTEROP=1 needs LANES=1"; exit 1; }
     GEN=${GEN:-1}; CPU_DEF="$CPU_DEF RC_HOST_MEM" ;;
  *) echo "INTEROP must be 0 or 1, got \"$INTEROP\""; exit 1 ;;
esac

# the rendered lists as paths in the work copy (src/..., the CSRs at its top)
rel() { sed -e "s#^$SRC/##" -e "s#^$CSR/##" | tr '\n' ' ' | sed 's/ $//'; }
SV=$(design_rtl "$RTL" $CPU | rel)
OWN_SV=$SV   # Verible: our RTL only, not the vendored fpgacapZero
[ $INTEROP = 0 ] || SV="$(fcapz_rtl "$RTL" | rel) $SV"
OTHER_CPU_SV=$(cpu_rtl "$RTL" $OTHER_CPU | rel)
EDUBOS5_SV=$(cpu_rtl "$RTL" edubos5 | rel)
[ -n "$SV" ] && [ -n "$OTHER_CPU_SV" ] && [ -n "$EDUBOS5_SV" ] ||
  { echo "run-lint.sh: the design's file lists do not render (see above)"; exit 2; }
SHIMS="unimacro_shim.v"

LINT_TOPS=$TOP
[ $INTEROP = 0 ] || LINT_TOPS="$TOP@FCAPZ=1"
LINT_VIEWS=chip
LINT_RTL=src
LINT_PATH_RE='src|xdc'
INC_DIRS="src src/pcie"
[ $INTEROP = 0 ] || INC_DIRS="$INC_DIRS src/fpgacapZero"
LINT_DEFINES_chip="SYN_YOSYS_BUG PCIE_LANES=$LANES ${GEN:+PCIE_GEN=$GEN} $CPU_DEF"
# fpgacapZero's files carry a `timescale, ours take it from the command line
[ $INTEROP = 0 ] || LINT_VL_ARGS="--timescale 1ns/10ps"
# the other CPU core: soc_top.sv instantiates both, behind `ifdef
LINT_PORTS_ONLY=$OTHER_CPU_SV
LINT_THIRD_PARTY='picorv32|^csr(_pkg)?\.sv$|\.v$|fpgacapZero/'
LINT_VLT='lint_off -file "*_shim.v"
lint_off -file "*fpgacapZero/*"'
LINT_MODULES=vivado
CHIP_TOPS=$LINT_TOPS   # the one top, with its interop parameter when set
RAM_FAMILIES=xilinx
XILINX_PRIMS="PCIE_2_1 GTPE2_CHANNEL GTPE2_COMMON MMCME2_ADV IBUFDS_GTE2 BUFG BUFGCTRL FDCE RAMB36E1 DSP48E1"
[ $INTEROP = 0 ] || XILINX_PRIMS="$XILINX_PRIMS BSCANE2"   # fpgacapZero's JTAG port
LINT_CHECKRTL_MIN_CLOCKS=2
# the data registers checkrtl takes for control, as design names; only BUFG
# and IBUFDS_GTE2 pass a clock on (BUFGCTRL has a model)
LINT_CHECKRTL_ARGS="-clock-buffers BUFG,IBUFDS_GTE2"
LINT_CHECKRTL_DATA="u_soc.cpu.dmem_wdat *.pcpi_div.dividend *.pcpi_div.divisor *.pcpi_mul.rs1"
# (eduBOS5's store data: soc_top reads the tx.send count in it only on a store;
# PicoRV32's divider and multiplier operands, CPU=picorv32)
top_sdc() { echo xdc/*.xdc; }
top_sdc_cat() { cat xdc/*.xdc; }   # the files the build reads

top_rtl() { echo "$SV $SHIMS"; }
own_rtl() { echo "$OWN_SV"; }

# the work copy: the files of sources.sh design_rtl, as the Makefile
lint_copy() {
  rm -rf src xdc || return 1
  cp -r "$SRC/src" "$SRC/xdc" . &&
    cp "$CSR/csr_pkg.sv" "$CSR/csr.sv" "$HERE/unimacro_shim.v" "$HERE/../sw_build/firmware.hex" . || return 1
  local lane_xdc
  lane_xdc=$([ "$LANES" = 4 ] && echo x4g1g2 || echo x1g2)   # one x4 file for Gen1 and Gen2
  cp "$SRC/../2.RC-direct.opensource/xdc/RC-direct.$lane_xdc.AcornCLE-215P.xdc" xdc/ || return 1
  # fcapz.xdc: the JTAG clock, there only with FCAPZ=1
  [ $INTEROP = 1 ] || rm -f xdc/fcapz.xdc
}

# LintCrux (CI, lintcrux_build/run-lintcrux.sh) runs the same Verilator with a
# waiver list of its own, lintcrux.vlt: lint once more with that list and
# report what it leaves of our accepted warnings. Only in the default
# configuration, the one LintCrux lints
lint_hook_verilator() {
  local vlt=$HERE/../lintcrux_build/lintcrux.vlt
  [ -f "$vlt" ] && [ "$LANES" = 4 ] && [ -z "$GEN" ] && [ -z "$CPU_DEF" ] && [ $CPU = edubos5 ] || return 0
  # the sources have relative paths here: src/x.sv is LintCrux's */src/x.sv, and
  # csr.sv its */csr_build/generated-files/csr.sv
  sed -E -e 's#-file "\*/csr_build/generated-files/#-file "#' -e 's#-file "\*/#-file "*#' \
    "$vlt" > lintcrux.vlt || return 1
  "$VERILATOR" --lint-only -Wall -Wno-fatal --top-module $TOP -DSYN_YOSYS_BUG -DPCIE_LANES=$LANES \
    -Isrc -Isrc/pcie waive.vlt lintcrux.vlt bb.sv $SV $SHIMS > lintcrux.log 2>&1
  if [ $? -ne 0 ] && ! grep -q '^%' lintcrux.log; then
    echo "lintcrux.vlt: Verilator does not run with it, see lintcrux.log" >> verilator.out
  fi
  { grep -E '^%Error' lintcrux.log | grep -F -x -v -f <(grep -E '^%Error' verilator.log; echo '#') |
      sed 's/^/lintcrux.vlt: /'
    grep -E '^%Warning' lintcrux.log | grep -E -f <(waivers verilator) |
      sed 's/^%Warning-/lintcrux.vlt does not accept what run-lint-waivers.txt does: /'
  } >> verilator.out
  return 0
}

# eduBOS5 alone with the option no SoC build sets: RV32M with the 33x33
# multiply (USE_MUL17=0); and the counters
EDUBOS5_ALONE="read_slang --top edubos5 -G PLUS_HW_MUL=1 -G PLUS_COUNTERS=1 -I src $(echo $EDUBOS5_SV); \
  hierarchy -check -top edubos5; proc"
lint_hook_reset() {
  "$YOSYS" $YOSYS_ARGS -q -l reset.cpu.log -p "$EDUBOS5_ALONE; write_json init.cpu.json; flatten; opt_expr; \
      opt_clean; opt_dff; opt_clean; write_json reset.cpu.json" >/dev/null 2>&1 && [ -s reset.cpu.json ] ||
    { cat reset.cpu.log >> reset.log 2>/dev/null; return 1; }
  "$PYTHON" "$KIT_LINT/run-lint-reset.py" reset.cpu.json >> reset.out 2>> reset.log
}
lint_hook_init() {
  if [[ " $PHASES " != *" reset "* ]] || [ ! -s init.cpu.json ]; then
    "$YOSYS" $YOSYS_ARGS -q -l init.cpu.log -p "$EDUBOS5_ALONE; write_json init.cpu.json" >/dev/null 2>&1 &&
      [ -s init.cpu.json ] || return 1
  fi
  "$PYTHON" "$KIT_LINT/run-lint-init.py" init.cpu.json >> init.out 2>> init.log
}

# ---- Vivado (kit module vivado): its own XPM and UNIMACRO, so no shims ---------
vivado_synth() {
  local d viv_defs=""
  for d in $CPU_DEF; do viv_defs="$viv_defs -verilog_define $d"; done
  [ $INTEROP = 0 ] || viv_defs="$viv_defs -generic FCAPZ=1 -include_dirs src/fpgacapZero"
  echo "read_verilog -sv {$SV}"
  echo "read_xdc [glob xdc/*.xdc]"
  echo "synth_design -top $TOP -part $PART -flatten_hierarchy rebuilt -verilog_define PCIE_LANES=$LANES${GEN:+ -verilog_define PCIE_GEN=$GEN}$viv_defs"
}

lint_main "$@"

# -----------------------------------------------------------------------------
# Project:     openPCIE
# Description: NLnet-sponsored open-source implementation
# Version:     1.0
# Date:        May 24, 2024
# -----------------------------------------------------------------------------
