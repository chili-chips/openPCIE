#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# RV32M test of eduBOS5 (USE_HW_MUL=1, tb_muldiv.sv): all 8 M instructions on
# corner and random operands against a reference, and a fixed count of clocks
# per instruction. Both pipelines, and the 3-stage with RF_SYNC_READ, each
# with STORE_WAITS_RDY 0 and 1 and with both multipliers (MUL_33X33 0 and 1),
# in Verilator, in RTL (USE_DSP48E1=0). Icarus (after sv2v) runs fewer random
# vectors, with both RTL multipliers and, given AMD's simulation model, with
# the DSP48E1 primitive (USE_DSP48E1=1).
#
# usage: [N_RAND=<n>] [IVL_RAND=<n>] [UNISIMS=<Vivado>/data/verilog/src]
#        [SEED=<n>|off] [SIM_TIMEOUT=<s>] bash run-muldiv.sh
#   SEED         Verilator: the random start values of the registers (a missing
#                reset shows) and the random operands (default: a random seed,
#                printed); off: the registers start at 0
#   UNISIMS      holds unisims/DSP48E1.v and glbl.v; default: from XILINX_VIVADO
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
UNISIMS=${UNISIMS:-${XILINX_VIVADO:+$XILINX_VIVADO/data/verilog/src}}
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

for m33 in 0 1; do
  for cfg in 0:0 1:0 1:1; do  # EN_WAIT4REGS:RF_SYNC_READ
    en=${cfg%:*}
    rs=${cfg#*:}
    for sw in 0 1; do
      echo "== Verilator, EN_WAIT4REGS=$en RF_SYNC_READ=$rs STORE_WAIT=$sw MUL_33X33=$m33"
      t=vl_$en${rs}_${sw}_$m33
      if verilator --cc --exe --build --prefix Vtb --timing --timescale 1ns/10ps -Wno-fatal \
        -Wno-lint -Wno-style -DRISCV_FORMAL -GEN_WAIT4REGS=$en -GRF_SYNC_READ=$rs -GSTORE_WAIT=$sw -GMUL_33X33=$m33 -GN_RAND="$N_RAND" \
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
  MULS="0:0 0:1"  # USE_DSP48E1:MUL_33X33
  [ -n "$UNISIMS" ] && [ -f "$UNISIMS/unisims/DSP48E1.v" ] && MULS="$MULS 1:0"
  for mul in $MULS; do
    dsp=${mul%:*}
    m33=${mul#*:}
    for cfg in 0:0 1:0 1:1; do  # EN_WAIT4REGS:RF_SYNC_READ
      en=${cfg%:*}
      rs=${cfg#*:}
      echo "== Icarus, EN_WAIT4REGS=$en RF_SYNC_READ=$rs USE_DSP48E1=$dsp MUL_33X33=$m33"
      t=ivl_$en${rs}_$dsp$m33
      lib=()
      [ "$dsp" = 1 ] && lib=(-s glbl "$UNISIMS/unisims/DSP48E1.v" "$UNISIMS/glbl.v")
      if iverilog -g2012 -c timescale.cf -P tb_muldiv.EN_WAIT4REGS=$en -P tb_muldiv.RF_SYNC_READ=$rs \
        -P tb_muldiv.N_RAND="$IVL_RAND" -P tb_muldiv.USE_DSP48E1=$dsp -P tb_muldiv.MUL_33X33=$m33 \
        -s tb_muldiv -o $t.vvp all.v "${lib[@]}" > $t.log 2>&1; then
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
