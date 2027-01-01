#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# halt / halted test of eduBOS5 (tb_halt.sv): random programs, the core halted
# at random, against a core that never is. Both cores, and the 3-state core
# with USE_BRAMRF, each with a bus that answers stores at once or holds
# them at random (STORE_WAIT 0 and 1), and USE_MUL17 0 and 1; the 3-state
# core's IMEM answers late at random (IMEM_WAIT), as a cache miss. In
# Verilator; the 3-state core with the SVA checks (EDUBOS5_CHECK).
#
# usage: [N_PROG=<n>] [SEED=<n>|off] [SIM_TIMEOUT=<s>] bash run-halt.sh
#   N_PROG       programs per configuration (400); fewer miss the rarest fault
#                the bench is known to catch (exec_q dropped)
#   SEED         1 to 2147483647, or off (default: a random one, printed): the
#                programs, and the random start values of the registers (a
#                missing reset shows); the same seed, the same run. off: the
#                registers start at 0, the programs of seed 1
#   SIM_TIMEOUT  seconds a simulation may take (600)
# Exits 1 if any configuration does not build, crashes, hangs, reports a
# failure or does not end in its PASS line. Needs verilator. main() is
# vmain.cpp: the assertions go on after the reset (tb_halt.sv).
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
C=$HERE/..
# the core (edubos5.filelist, rendered by 4.build/hw_build.openXC7/filelist.sh), the bench
CORE=$(bash "$C"/../../../../4.build/hw_build.openXC7/filelist.sh "$C"/edubos5.filelist)
SRC=($CORE "$HERE"/tb_halt.sv)
N_PROG=${N_PROG:-400}
SEED=${SEED:-$((RANDOM + 1))}
VSEED=(+verilator+rand+reset+2 "+verilator+seed+$SEED")
[ "$SEED" = off ] && VSEED=(+verilator+seed+1)
echo "SEED=$SEED"
SIM_TIMEOUT=${SIM_TIMEOUT:-600}
W=$(mktemp -d "${TMPDIR:-/tmp}/halt_edubos5.XXXX")
# the work folder goes when the run passes; when it fails or is stopped, it
# stays and its path is printed
PASSED=0
trap '[ $PASSED = 1 ] && rm -rf "$W" || echo "work folder kept: $W"' EXIT
trap 'echo; echo "run-halt: stopped"; exit 130' INT TERM
cd "$W"
fails=0

for cfg in 0:0 1:0 1:1; do  # PLUS_3STG:USE_BRAMRF
  en=${cfg%:*}
  rs=${cfg#*:}
  sva=""
  [ "$en" = 1 ] && sva="--assert -DEDUBOS5_CHECK"
  for sw in 0 1; do
    for m17 in 0 1; do
      echo "== PLUS_3STG=$en USE_BRAMRF=$rs STORE_WAIT=$sw USE_MUL17=$m17 SEED=$SEED"
      t=vl_$en$rs$sw$m17
      if ! verilator --cc --exe --build --prefix Vtb --timing $sva --timescale 1ns/10ps \
        -Wno-fatal -Wno-lint -Wno-style -DRISCV_FORMAL -GPLUS_3STG=$en -GUSE_BRAMRF=$rs \
        -GSTORE_WAIT=$sw -GUSE_MUL17=$m17 -GN_PROG="$N_PROG" --top-module tb_halt -Mdir $t \
        "${SRC[@]}" "$HERE"/vmain.cpp > $t.log 2>&1; then
        echo "FAIL: the build, see $W/$t.log"
        fails=$((fails + 1))
        continue
      fi
      rc=0
      timeout "$SIM_TIMEOUT" ./$t/Vtb "${VSEED[@]}" > $t.out 2>&1 || rc=$?
      grep -E '^(PASS|FAIL)|^\[[0-9]+\] %|^%' $t.out | head -20 || true
      # a pass: exit 0, the bench's last line, and no failure before it
      if [ $rc != 0 ] || ! grep -q -E '^PASS: .* 0 errors$' $t.out || grep -q -E '^FAIL|%(Error|Fatal)' $t.out; then
        echo "FAIL: this configuration (exit $rc, 124 = timeout), see $W/$t.out"
        fails=$((fails + 1))
      fi
    done
  done
done
echo "run-halt: $fails of 12 configurations failed"
[ $fails = 0 ]
PASSED=1

# -----------------------------------------------------------------------------
# Project:     openPCIE
# Description: NLnet-sponsored open-source implementation
# Version:     1.0
# Date:        Dec 2, 2026
# -----------------------------------------------------------------------------
