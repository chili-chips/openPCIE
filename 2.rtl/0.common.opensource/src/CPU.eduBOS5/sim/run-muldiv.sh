#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# RV32M test of eduBOS5 (PLUS_HW_MUL=1, tb_muldiv.sv): all 8 M instructions on
# corner and random operands against a reference, and a fixed count of clocks
# per instruction (a clock that waits for a fetched word not counted: the
# 3-state core's IMEM answers late at random, IMEM_WAIT). Both cores, and
# the 3-state core with USE_BRAMRF, each with stores answered at once or held
# at random (STORE_WAIT 0 and 1) and with both multipliers (USE_MUL17 0 and
# 1), in Verilator. Icarus (after sv2v) runs fewer random vectors, with both
# multipliers.
#
# usage: [N_RAND=<n>] [IVL_RAND=<n>] [SEED=<n>|off] [SIM_TIMEOUT=<s>]
#        bash run-muldiv.sh
#   SEED         Verilator: the random start values of the registers (a missing
#                reset shows) and the random operands (default: a random seed,
#                printed); off: the registers start at 0
#   SIM_TIMEOUT  seconds a simulation may take (1200)
# Exits 1 if any configuration does not build, crashes, hangs, reports a
# failure or does not end in its PASS line.
# Needs verilator, and iverilog/vvp with sv2v for the Icarus runs. main() is
# vmain.cpp: the assertions go on after the reset (tb_muldiv.sv).
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
C=$HERE/..
# the core (edubos5.filelist, rendered by 4.build/hw_build.openXC7/filelist.sh), the bench
CORE=$(bash "$C"/../../../../4.build/hw_build.openXC7/filelist.sh "$C"/edubos5.filelist)
SRC=($CORE "$HERE"/tb_muldiv.sv)
N_RAND=${N_RAND:-20000}
SEED=${SEED:-$((RANDOM + 1))}
VSEED=(+verilator+rand+reset+2 "+verilator+seed+$SEED")
[ "$SEED" = off ] && VSEED=()
echo "SEED=$SEED"
IVL_RAND=${IVL_RAND:-500}
SIM_TIMEOUT=${SIM_TIMEOUT:-1200}
W=$(mktemp -d "${TMPDIR:-/tmp}/muldiv_edubos5.XXXX")
# the work folder goes when the run passes; when it fails or is stopped, it
# stays and its path is printed
PASSED=0
trap '[ $PASSED = 1 ] && rm -rf "$W" || echo "work folder kept: $W"' EXIT
trap 'echo; echo "run-muldiv: stopped"; exit 130' INT TERM
cd "$W"
fails=0

build_failed() {  # log
  echo "FAIL: the build, see $W/$1"
  fails=$((fails + 1))
}

sim() {  # log, command: a pass is exit 0, the bench's PASS line and no FAIL
  local out=$1 rc=0
  shift
  timeout "$SIM_TIMEOUT" "$@" > $out 2>&1 || rc=$?
  grep -E '^(funct3|reuse|PASS|FAIL)' $out || true
  if [ $rc != 0 ] || ! grep -q -E '^PASS: .* 0 errors, ' $out || grep -q -E '^FAIL|%(Error|Fatal)' $out; then
    echo "FAIL: this configuration (exit $rc, 124 = timeout), see $W/$out"
    fails=$((fails + 1))
  fi
}

for m17 in 0 1; do
  for cfg in 0:0 1:0 1:1; do  # PLUS_3STG:USE_BRAMRF
    en=${cfg%:*}
    rs=${cfg#*:}
    for sw in 0 1; do
      echo "== Verilator, PLUS_3STG=$en USE_BRAMRF=$rs STORE_WAIT=$sw USE_MUL17=$m17"
      t=vl_$en${rs}_${sw}_$m17
      if verilator --cc --exe --build --prefix Vtb --timing --timescale 1ns/10ps -Wno-fatal \
        -Wno-lint -Wno-style -DRISCV_FORMAL -GPLUS_3STG=$en -GUSE_BRAMRF=$rs -GSTORE_WAIT=$sw -GUSE_MUL17=$m17 -GN_RAND="$N_RAND" \
        --top-module tb_muldiv -Mdir $t "${SRC[@]}" "$HERE"/vmain.cpp > $t.log 2>&1; then
        sim $t.out ./$t/Vtb "${VSEED[@]}"
      else
        build_failed $t.log
      fi
    done
  done
done

if command -v iverilog > /dev/null && command -v sv2v > /dev/null; then
  sv2v -DRISCV_FORMAL "${SRC[@]}" > all.v
  echo "+timescale+1ns/1ps" > timescale.cf
  for m17 in 0 1; do
    for cfg in 0:0 1:0 1:1; do  # PLUS_3STG:USE_BRAMRF
      en=${cfg%:*}
      rs=${cfg#*:}
      echo "== Icarus, PLUS_3STG=$en USE_BRAMRF=$rs USE_MUL17=$m17"
      t=ivl_$en${rs}_$m17
      if iverilog -g2012 -c timescale.cf -P tb_muldiv.PLUS_3STG=$en -P tb_muldiv.USE_BRAMRF=$rs \
        -P tb_muldiv.N_RAND="$IVL_RAND" -P tb_muldiv.USE_MUL17=$m17 \
        -s tb_muldiv -o $t.vvp all.v > $t.log 2>&1; then
        sim $t.out vvp -n $t.vvp
      else
        build_failed $t.log
      fi
    done
  done
fi
echo "run-muldiv: $fails configurations failed"
[ $fails = 0 ]
PASSED=1
