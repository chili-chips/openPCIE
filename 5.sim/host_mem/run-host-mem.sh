#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# tb_host_mem on Verilator: host_mem alone (the RC's memory for an
# endpoint's DMA, RC_HOST_MEM), against a byte model of its memory: MWr and
# MRd with every kind of BE, CplDs cut at 128 and 256 bytes, UR, the request
# queue full, the SOC's TLPs beside the CplDs, the CPU's loads and stores,
# the registers and the JTAG window (tb_host_mem.sv).
# usage:  bash run-host-mem.sh
# Prints the verdict line ("TEST PASSED"); exits 1 if it failed.
# HM_BUILD (default 5.sim/obj/host_mem in this checkout) is the build
# directory; the waveform is $HM_BUILD/tb_host_mem.fst. HM_JOBS: the build
# jobs (default 0, every core). SEED: as in run-soc.sh, the registers start
# at random values, the seed printed; SEED=<n> repeats a run, SEED=off
# starts them at 0. The bench's own random choices follow the same seed.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$HERE/../.." && pwd)
E=$R/2.rtl/0.common.opensource/src/CPU.eduBOS5
SRC=$(bash "$R/4.build/hw_build.openXC7/filelist.sh" "$HERE/tb_host_mem.filelist")
B=${HM_BUILD:-$HERE/../obj/host_mem}
SEED=${SEED:-$((RANDOM + 1))}
VSEED=(+verilator+rand+reset+2 "+verilator+seed+$SEED")
[ "$SEED" = off ] && VSEED=()
echo "SEED=$SEED"
mkdir -p "$B"

verilator --cc --exe --build --prefix Vtb -j "${HM_JOBS:-0}" --timing --trace-fst -Wno-fatal -Wno-lint -Wno-style --timescale 1ns/10ps \
  --assert --top-module tb_host_mem --Mdir "$B/obj" -o Vtb_host_mem \
  $SRC "$E/sim/vmain.cpp" > "$B/build.log" 2>&1 ||
  { tail -20 "$B/build.log"; exit 1; }

(cd "$B" && "$B/obj/Vtb_host_mem" ${VSEED[@]+"${VSEED[@]}"} > run.log 2>&1) || true
grep -a "^tb_host_mem: [A-Z0-9a-z]" "$B/run.log" | grep -a -v "ERROR" || true
grep -a "ERROR" "$B/run.log" | head -10 || true
grep -a -q "TEST PASSED" "$B/run.log"

# -----------------------------------------------------------------------------
# Project:     openPCIE
# Description: NLnet-sponsored open-source implementation
# Version:     1.0
# Date:        Dec 31, 2026
# -----------------------------------------------------------------------------
