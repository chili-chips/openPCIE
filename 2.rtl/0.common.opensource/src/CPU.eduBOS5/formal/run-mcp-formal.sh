#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Static proof of edubos5.3STG-ONLY.mcp.tcl with Yosys (read_slang) and ABC,
# both in openXC7 v1.0.0 (source 4.build/set-env.sh first).
#
# usage: [RF_SYNC=1] bash run-mcp-formal.sh [source|miter] [EN_WAIT4REGS] [engine]
#   RF_SYNC=1  RF_SYNC_READ=1 (source only): the register file reads on a clock,
#              at the edge that ends WAIT4REGS, and is not a source
#   source  edubos5_mcp_formal.sv: the sources change only at launch, hold 2 clocks,
#           and nothing loads at the 1st edge after it (go2exec)
#   miter   edubos5_mcp_miter.sv:  what is captured at the 1st edge is never used
#           (two cores: slow; use a bounded engine, e.g. "bmc3 -F 12")
#   EN_WAIT4REGS  1 (default): the 3-stage core, must pass
#                 0: the 2-stage core; both must fail (clock 6)
#   engine  ind (default for source): k-induction in Yosys (sat -tempinduct), an
#           unbounded proof in seconds; or an ABC engine: pdr (default for miter,
#           unbounded), "bmc3 -F 40" (40 clocks), or print_stats (model size:
#           inputs/asserts, flip-flops, AND gates)
# Exits 0 only on a proof ("bmc3": no assertion fails within the bound;
# print_stats: the model was built), else 1: also for the 2-stage core.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
C=$HERE/..
# the core: edubos5.filelist, rendered by 4.build/hw_build.openXC7/filelist.sh
CORE=$(bash "$C"/../../../../4.build/hw_build.openXC7/filelist.sh "$C"/edubos5.filelist)
CHECK=${1:-source}
RS=""; [ "${RF_SYNC:-0}" = 1 ] && RS="-G RF_SYNC_READ=1"  # source only
EN=${2:-1}
case $CHECK in
  source) TOP=edubos5_mcp_formal DEFS="-D EDUBOS5_MCP_FORMAL" ENGINE=${3:-ind} ;;
  miter) TOP=edubos5_mcp_miter DEFS="" ENGINE=${3:-pdr} ;;  # without the core's own checks: B sees junk on purpose
  *) echo "usage: $0 [source|miter] [EN_WAIT4REGS] [engine]" && exit 1 ;;
esac
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
cd "$W"
# Every flip-flop starts at 0, also the hidden $past ones; the harness then
# resets the core for 2 clocks.
PREP="read_slang $DEFS -G EN_WAIT4REGS=$EN $RS --top $TOP \
        $(echo $CORE) $HERE/$TOP.sv; \
      prep -flatten -top $TOP; memory_map; opt -fast; \
      async2sync; chformal -lower; chformal -assume -early; \
      formalff -clk2ff; setundef -init -zero; opt_clean"

# The verdict is a line in the log: Yosys and ABC also exit 0 on a
# counterexample. No such line (a crash, a limit) is a failure too
rc=0
case $ENGINE in
  ind)
    OK="Induction step proven: SUCCESS!"
    SHOW="Induction step proven|model found for base case|maximum number|^ERROR"
    yosys -l log -p "$PREP; sat -set-init-zero -set-assumes -prove-asserts \
                            -tempinduct -maxsteps 12" > /dev/null 2>&1 || rc=$?
    ;;
  *)
    case $ENGINE in
      print_stats*) OK="lat =" ;;
      bmc*) OK="No output asserted in" ;;
      *) OK="Property proved" ;;
    esac
    SHOW="lat =|Property proved|was asserted|No output asserted|Reached"
    yosys -q -p "$PREP; techmap; opt -fast; abc -g AND; opt_clean; \
                 write_aiger -I -B -zinit model.aig" > prep.log 2>&1 || rc=$?
    grep -v "^Warning: Treating .*undriven" prep.log || true  # the free inputs: intended
    if [ $rc = 0 ]; then
      yosys-abc -c "read_aiger model.aig; fold; strash; $ENGINE" > log 2>&1 || rc=$?
    fi
    ;;
esac
grep -a -E "$SHOW" log || true
if [ $rc != 0 ] || ! grep -a -q -F "$OK" log || grep -a -q -E "was asserted|model found for base case" log; then
  echo "run-mcp-formal: not proven ($CHECK, EN_WAIT4REGS=$EN, $ENGINE; tool exit $rc)"
  exit 1
fi

# -----------------------------------------------------------------------------
# Project:     openPCIE
# Description: NLnet-sponsored open-source implementation
# Version:     1.0
# Date:        May 24, 2024
# -----------------------------------------------------------------------------
