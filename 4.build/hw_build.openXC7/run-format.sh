#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Format the opensource RTL (2.rtl/0.common.opensource/src) in the project
# style. The steps and rules are qa-kit's (qa-kit/format/format-lib.sh, the
# same in every repo): begin/end bodies, struct bit slices, Verible format
# with every alignment, wrapped assignments, connection spacing, aligned
# declarations and ports, blank lines between typedefs; reported: expressions
# in port connections, && || outside conditions, package imports, code
# macros. This file is openPCIE's configuration of it.
#
# usage:  bash run-format.sh            format every RTL file in place
#         bash run-format.sh --check    only report the files that are not
#                                       formatted; exit 1 if there are any
#
# Generated code (the PeakRDL csr.sv / csr_pkg.sv in 4.build/csr_build) is
# left as the generator writes it.

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
# ---- this repository: paths are shown relative to ROOT -----------------------
ROOT=$(cd "$HERE/../../2.rtl" && pwd)
. "$HERE/sources.sh"
FILES=($(own_rtl "$ROOT"))
[ ${#FILES[@]} -gt 0 ] || { echo "run-format: the design list does not render" >&2; exit 2; }
# CR and TABs: every HDL file under 2.rtl
HDL=($(find "$ROOT" \( -name '*.sv' -o -name '*.v' -o -name '*.svh' -o -name '*.vh' \) -not -path '*/obj/*'))
# eduBOS5's instruction formats keep the RISC-V instruction bit positions
SLICE_OK_FILES=${SLICE_OK_FILES:-/edubos5_pkg\.sv$}
# eduBOS5 keeps its own code macros
MACRO_OK_FILES=${MACRO_OK_FILES:-/cpu\.EDUBOS5/|/CPU\.eduBOS5/}
# ------------------------------------------------------------------------------
. "${QA_KIT:-$HERE/../../qa-kit}/format/format-lib.sh" "$@"

# -----------------------------------------------------------------------------
# Project:     openPCIE
# Description: NLnet-sponsored open-source implementation
# -----------------------------------------------------------------------------
