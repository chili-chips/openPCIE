#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# riscv-formal on eduBOS5: SymbiYosys with the Yosys (read_slang) and ABC of
# openXC7 v1.0.0 (source 4.build/set-env.sh first).
#
# usage: RISCV_FORMAL=<riscv-formal clone> [LEGAL=1] [ALIGNED=1] [LEGAL_STORES=1]
#        [NO_SYSTEM=1] [STORE_WAIT=1] [COUNTERS=1] [MUL=1] [MUL33=1] [RF_SYNC=1]
#        [HALT=1] [EXTRA=1] [DEPTH=<n>] [MODE=cover]
#        bash run-riscv-formal.sh [EN_WAIT4REGS] [jobs] [checks]
#   LEGAL=1         assume legal, aligned code (rvfi_wrapper.sv): eduBOS5 has no traps
#   ALIGNED=1       only the alignment half of LEGAL (natural alignment, word-aligned targets)
#   LEGAL_STORES=1  only the store half of LEGAL (stores have a legal funct3)
#   NO_SYSTEM=1     IMEM holds no SYSTEM or unknown opcode (both halt eduBOS5 without rvfi_halt)
#   STORE_WAIT=1    STORE_WAITS_RDY=1: the bus may hold a store for any number of clocks
#   COUNTERS=1      EN_COUNTERS=1: counter reads retire (the other checks see them)
#   MUL=1           USE_HW_MUL=1: RV32IM, with RISCV_FORMAL_ALTOPS (riscv-formal's
#                   stand-in results for M: decode, timing, write-back, not the
#                   arithmetic). A divide retires 36 (3-stage 37) clocks after it
#                   starts: its insn checks need DEPTH=44 or more
#   MUL33=1         with MUL=1: MUL_33X33=1, a multiply in 3 clocks fewer
#   RF_SYNC=1       RF_SYNC_READ=1: the register file reads on a clock (3-stage only)
#   HALT=1          the halt input is free: the core stops between any two
#                   instructions, for any number of clocks
#   EXTRA=1         also run liveness, hang, causal_mem and causal_io
#   DEPTH=<n>       bound of the standard checks (default 16 clocks, checks.cfg)
#   MODE=cover      check that each check's cover statement is reachable, instead
#                   of proving its asserts; FAIL = never exercised within the bound
#   EN_WAIT4REGS  0 (default): the 2-stage core; 1: the 3-stage core
#   jobs          parallel checks (default: all CPUs)
#   checks        make targets, e.g. "insn_add_ch0 reg_ch0" (default: all)
# Results: the work folder, one folder per check, kept and printed at the end
# when a check fails (removed when all pass). Exits 1 unless every check
# passes; without LEGAL=1 (no traps in eduBOS5) some do not.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
C=$HERE/..
RVF=${RISCV_FORMAL:?set RISCV_FORMAL to a riscv-formal clone}
EN=${1:-0}
JOBS=${2:-$(nproc)}
CHECKS=${3:-}
W=$(mktemp -d "${TMPDIR:-/tmp}/rvf_edubos5_$EN.XXXX")
# the work folder goes when every check passes; when one fails or the run is
# stopped, it stays and its path is printed
PASSED=0
trap '[ $PASSED = 1 ] && rm -rf "$W" || echo "work folder kept: $W/cores/edubos5"' EXIT
trap 'echo; echo "run-riscv-formal: stopped"; exit 130' INT TERM
ln -s "$RVF/checks" "$RVF/insns" "$W/"
mkdir -p "$W/cores/edubos5"
# the core (edubos5.filelist, rendered by 4.build/hw_build.openXC7/filelist.sh)
# and the wrapper; checks.cfg reads the core's files in that order (@core_files@)
CORE=$(bash "$C"/../../../../4.build/hw_build.openXC7/filelist.sh "$C"/edubos5.filelist)
cp $CORE "$HERE/rvfi_wrapper.sv" "$W/cores/edubos5/"
CORE_FILES=$(for f in $CORE; do printf '@basedir@/cores/@core@/%s ' "$(basename "$f")"; done)
SW=0; [ "${STORE_WAIT:-0}" = 1 ] && SW=1
CN=0; [ "${COUNTERS:-0}" = 1 ] && CN=1
MU=0; MUD=""; [ "${MUL:-0}" = 1 ] && MU=1 && MUD="-D RISCV_FORMAL_ALTOPS"
M3=0; [ "${MUL33:-0}" = 1 ] && M3=1
RS=0; [ "${RF_SYNC:-0}" = 1 ] && RS=1
sed -e "s/@slang_defs@/-G EN_WAIT4REGS=$EN -G STORE_WAITS_RDY=$SW -G EN_COUNTERS=$CN -G USE_HW_MUL=$MU -G MUL_33X33=$M3 -G RF_SYNC_READ=$RS $MUD/" \
  -e "s#@core_files@#${CORE_FILES% }#" "$HERE/checks.cfg" > "$W/cores/edubos5/checks.cfg"
if [ "$MU" = 1 ]; then
  sed -i -e "s/^isa rv32i$/isa rv32im/" -e "/^\[defines\]$/a \`define RISCV_FORMAL_ALTOPS" "$W/cores/edubos5/checks.cfg"
fi
for opt in LEGAL:EDUBOS5_LEGAL_CODE ALIGNED:EDUBOS5_ALIGNED \
           LEGAL_STORES:EDUBOS5_LEGAL_STORES NO_SYSTEM:EDUBOS5_NO_SYSTEM \
           STORE_WAIT:EDUBOS5_STORE_WAIT HALT:EDUBOS5_HALT; do
  var=${opt%%:*}
  if [ "${!var:-0}" = 1 ]; then
    sed -i "/^\[defines\]$/a \`define ${opt#*:}" "$W/cores/edubos5/checks.cfg"
  fi
done
if [ -n "${DEPTH:-}" ]; then
  sed -i -E "/^\[depth\]$/,/^\[/ s/ 16$/ $DEPTH/" "$W/cores/edubos5/checks.cfg"
fi
if [ "${MODE:-}" = cover ]; then
  sed -i "/^\[options\]$/a mode cover" "$W/cores/edubos5/checks.cfg"
fi
if [ "${EXTRA:-0}" = 1 ]; then
  # liveness and hang get RISCV_FORMAL_FAIRNESS from riscv-formal (rvfi_wrapper.sv)
  sed -i '/^cover /a liveness   1  8 24\nhang       1    16\ncausal_mem 6    16\ncausal_io  6    16' \
      "$W/cores/edubos5/checks.cfg"
fi
cd "$W/cores/edubos5"
python3 "$RVF/checks/genchecks.py" > /dev/null
# "skip" (start checking late) is for SMT engines only; z3 replays a failure
sed -i -e "/^skip /d" -e "/^mode bmc$/a aigsmt z3" checks/*.sby
sed -i "s/^abc bmc3$/smtbmc z3/" checks/cover.sby  # ABC has no cover mode
if [ "${MODE:-}" = cover ]; then
  sed -i "s/^abc bmc3$/smtbmc z3/" checks/*.sby
fi
make -C checks -k -j"$JOBS" $CHECKS > make.log 2>&1 || true
# the verdict: every check asked for has a status file that says PASS. A check
# that never started has no folder, so go by the .sby files, not by the folders
[ -n "$CHECKS" ] || CHECKS=$(cd checks && ls -- *.sby | sed 's/\.sby$//')
res=$(for c in $CHECKS; do
  s=$(cat "checks/$c/status" 2>/dev/null) || s=
  echo "$c ${s:-NONE}"
done)
echo "$res" | sort -k2 | awk '{print} {n[$2]++} END {for (s in n) printf "== %s: %d\n", s, n[s]}'
bad=$(echo "$res" | awk '$2 != "PASS"' | wc -l)
if [ "$bad" != 0 ]; then
  echo "FAILED: $bad of $(echo "$res" | wc -l) checks did not pass (NONE: no result, see make.log)"
  exit 1
fi
PASSED=1
echo "PASSED: $(echo "$res" | wc -l) checks"

# -----------------------------------------------------------------------------
# Project:     openPCIE
# Description: NLnet-sponsored open-source implementation
# Version:     1.0
# Date:        May 24, 2024
# -----------------------------------------------------------------------------
