#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Firmware QA of the SoC firmware (3.sw: common, RC-direct, RC-switched, the
# SoC tests), qa-kit's engine (qa-kit/fw/fw-qa-lib.sh). Lite: clang-format
# (a report: no .clang-format here, so the lines changed since BASE in
# clang-format's default style, never a gate), cppcheck, clang-tidy
# (.clang-tidy), the firmware built at -Os, -O1 and -O2 (4.build/sw_build:
# the board image and the INTEROP image, with -flto as the board build),
# size, reuse. No host suite: heavy has nothing to run (firmware.yml runs
# the benches at each -O level).
#
# usage:  bash run-fw-qa.sh [lite | heavy | step ...]    default: lite
# Tools: qa-kit/ci/pins.env. Output: OUT (default build/qa). Exit status:
# the number of failed steps.

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
. "${QA_KIT:-$REPO/qa-kit}/fw/fw-qa-lib.sh"
OUT=${OUT:-$REPO/build/qa}

FW_SRCS=$(cd "$REPO" && git ls-files '3.sw/*.c' | tr '\n' ' ')
# the INTEROP build (it needs PIO_BURST and the counters): every file compiles
FW_CFLAGS="-I3.sw/common -I4.build/csr_build/generated-files -I4.build/csr_build -DCPU_COUNTERS -DPIO_BURST -DINTEROP"
FW_TIDY_ARGS="-march=rv32im_zicsr -mabi=ilp32 -ffreestanding"
FW_SYSROOT_GCC_ARGS="-march=rv32im_zicsr -mabi=ilp32"
# set-env.sh's toolchain (RISCV_PREFIX, a full path) when set, else PATH's
FW_SYSROOT_GCC=${RISCV_PREFIX:-riscv-none-elf-}gcc
FW_SIZE=${RISCV_PREFIX:-riscv-none-elf-}size
FW_CPPCHECK_ARGS="--platform=unix32"
FW_FORMAT=report

# the board image and the INTEROP image at each -O level
S=4.build/sw_build
FW_BUILD='make -s -C '$S' FW_OPT="$FW_OPT -flto" OUT="$FW_BLD" &&
  make -s -C '$S' VARIANT=direct PIO_BURST=1 COUNTERS=1 INTEROP=1 FW_OPT="$FW_OPT -flto" OUT="$FW_BLD/interop"'
# the linker script's stack ASSERT (3.sw/common/sections.lds) is a level that
# does not fit, as a region overflow is
FW_NOFIT_RE='less than STACK_MIN bytes of stack'
FW_OLEVEL_ELF=firmware.elf
# report only: the linker script holds each image to the SoC memory
FW_SIZE_CHECKS="$OUT/build-Os/firmware.elf - -
$OUT/build-Os/interop/firmware.elf - -"

fw_main "$@"


# -----------------------------------------------------------------------------
# Project:     openPCIE
# Description: NLnet-sponsored open-source implementation
# -----------------------------------------------------------------------------
