#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# halt / halted test of eduBOS5 (tb_halt.sv): random programs, the core halted
# at random, against a core that never is. Both pipelines, and the 3-stage
# with RF_SYNC_READ, each with STORE_WAITS_RDY 0 and 1 and MUL_33X33 0 and 1,
# in Verilator; the 3-stage with the SVA checks (EDUBOS5_MCP_CHECK).
#
# usage: [N_PROG=<n>] [SEED=<n>] [SIM_TIMEOUT=<s>] bash run-halt.sh
#   N_PROG       programs per configuration (400); fewer miss the rarest fault
#                the bench is known to catch (exec_q dropped)
#   SEED         1 to 2147483647 (1): the same seed, the same run
#   SIM_TIMEOUT  seconds a simulation may take (600)
# Exits 1 if any configuration does not build, crashes, hangs, reports a
# failure or does not end in its PASS line. Needs verilator.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
C=$HERE/..
SRC=("$C"/edubos5_pkg.sv "$C"/edubos5_rf.sv "$C"/edubos5_alu.sv "$C"/edubos5.sv "$HERE"/tb_halt.sv)
N_PROG=${N_PROG:-400}
SEED=${SEED:-1}
SIM_TIMEOUT=${SIM_TIMEOUT:-600}
W=$(mktemp -d /tmp/halt_edubos5.XXXX)
cd "$W"
fails=0

for cfg in 0:0 1:0 1:1; do  # EN_WAIT4REGS:RF_SYNC_READ
  en=${cfg%:*}
  rs=${cfg#*:}
  sva=""
  [ "$en" = 1 ] && sva="--assert -DEDUBOS5_MCP_CHECK"
  for sw in 0 1; do
    for m33 in 0 1; do
      echo "== EN_WAIT4REGS=$en RF_SYNC_READ=$rs STORE_WAIT=$sw MUL_33X33=$m33 SEED=$SEED"
      t=vl_$en$rs$sw$m33
      if ! verilator --binary --timing $sva --timescale 1ns/10ps -Wno-fatal -Wno-lint -Wno-style \
        -DRISCV_FORMAL -GEN_WAIT4REGS=$en -GRF_SYNC_READ=$rs -GSTORE_WAIT=$sw \
        -GMUL_33X33=$m33 -GN_PROG="$N_PROG" --top-module tb_halt -Mdir $t "${SRC[@]}" > $t.log 2>&1; then
        echo "FAIL: the build, see $W/$t.log"
        fails=$((fails + 1))
        continue
      fi
      rc=0
      timeout "$SIM_TIMEOUT" ./$t/Vtb_halt "+verilator+seed+$SEED" > $t.out 2>&1 || rc=$?
      grep -E '^(PASS|FAIL)|^\[[0-9]+\] %|^%' $t.out | head -20 || true
      # a pass: exit 0, the bench's last line, and no failure before it
      if [ $rc != 0 ] || ! grep -q -E '^PASS: .* 0 errors$' $t.out || grep -q -E '^FAIL|%(Error|Fatal)' $t.out; then
        echo "FAIL: this configuration (exit $rc, 124 = timeout), see $W/$t.out"
        fails=$((fails + 1))
      fi
    done
  done
done
echo "work folder: $W"
echo "run-halt: $fails of 12 configurations failed"
[ $fails = 0 ]

# -----------------------------------------------------------------------------
# Project:     openPCIE
# Description: NLnet-sponsored open-source implementation
# Version:     1.0
# Date:        Dec 2, 2026
# -----------------------------------------------------------------------------
