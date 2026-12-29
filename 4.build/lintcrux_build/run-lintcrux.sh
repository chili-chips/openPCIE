#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# LintCrux (https://lintcrux.app) over our RTL: four engines in one run, their
# findings in one table, gated by a committed baseline.
#
#   verilator  Verilator --lint-only -Wall, with the waivers of run-lint.sh
#              (lintcrux.vlt)
#   verible    Verible with our rules (run-lint.verible, copied to
#              2.rtl/0.common.opensource/.rules.verible_lint, which Verible finds)
#   slang      slang elaboration: strict IEEE 1800
#   svlint     the functional rules in .svlint.toml, no style rules
#
# What is linted: the project openpcie.lintcrux at the repository root, the
# default build of run-lint.sh: RC_opensource at x4 with eduBOS5
# (SYN_YOSYS_BUG, PCIE_LANES=4), the UNIMACRO shims and the Xilinx primitives
# as black boxes. The baseline, .lintcrux-baseline.json (the root too), is
# empty: the design has no findings, so with --fail-on-new-violations any
# finding fails the run (exit 2). Fix it, or waive it with its reason in
# lintcrux.vlt or .svlint.toml; do not baseline it. (Writing a baseline takes
# LintCrux Pro, which CI cannot run; the free lintcrux only reads one.)
#
# usage:  bash run-lintcrux.sh [lintcrux options]
#           (no options)                      the table, exit 0
#           --fail-on-new-violations          the CI gate
#           --sarif lint.sarif                SARIF 2.1.0 for code scanning
#           --engine slang                    one engine only (repeatable)
#
# Exit status is lintcrux's: 0 clean or no gate failed, 1 findings with
# --exit-code, 2 new findings with --fail-on-new-violations, 3 the run failed
# (an engine missing or broken, or the sourceFiles of openpcie.lintcrux not
# those of run-lint.sh: never a clean result), 64 a usage error.
#
# Tools: LINTCRUX (default lintcrux, the free open-core CLI), VERILATOR,
# VERIBLE (verible-verilog-lint), SLANG, SVLINT, YOSYS_CONFIG (for the Xilinx
# primitive stubs), PYTHON. CI pins the versions
# (.github/workflows/lintcrux.yml): the baseline matches messages, so a
# different engine release can word a finding differently and make it new.
# Run with the same versions.
#
# Generated inputs go to 4.build/lintcrux_build/generated (not tracked).

set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
GEN=$HERE/generated
PROJECT=$REPO/openpcie.lintcrux

LINTCRUX=${LINTCRUX:-lintcrux}
VERILATOR=${VERILATOR:-verilator}
VERIBLE=${VERIBLE:-verible-verilog-lint}
SLANG=${SLANG:-slang}
SVLINT=${SVLINT:-svlint}
YOSYS_CONFIG=${YOSYS_CONFIG:-yosys-config}
PYTHON=${PYTHON:-python3}
# the primitives of run-lint.sh's PRIMS
PRIMS="PCIE_2_1 GTPE2_CHANNEL GTPE2_COMMON MMCME2_ADV IBUFDS_GTE2 BUFG BUFGCTRL FDCE RAMB36E1 DSP48E1"

# LintCrux starts an engine by path: resolve each tool to an absolute one
abs() {
  local p
  p=$(command -v "$1" 2>/dev/null) || { echo "run-lintcrux.sh: $1 not found (set $2)" >&2; exit 3; }
  (cd "$(dirname "$p")" && echo "$(pwd -P)/$(basename "$p")")
}
LINTCRUX=$(abs "$LINTCRUX" LINTCRUX)
VERILATOR=$(abs "$VERILATOR" VERILATOR)
VERIBLE=$(abs "$VERIBLE" VERIBLE)
SLANG=$(abs "$SLANG" SLANG)
SVLINT=$(abs "$SVLINT" SVLINT)

# ---- the project's sources are the design's -----------------------------------
# openpcie.lintcrux lists the RTL files by hand: they must be those run-lint.sh
# lints (sources.sh design_rtl, CPU=edubos5, from 2.rtl/top.filelist, and
# its SHIMS), or a new file would go unlinted
. "$REPO/4.build/hw_build.openXC7/sources.sh"
want=$(cd "$REPO" && { design_rtl 2.rtl edubos5 && echo 4.build/hw_build.openXC7/unimacro_shim.v; } | grep . | sort -u)
[ -n "$want" ] || { echo "run-lintcrux.sh: the file lists do not render (see above)" >&2; exit 3; }
have=$("$PYTHON" -c 'import json, sys
for f in json.load(open(sys.argv[1]))["sourceFiles"]:
    if not f.startswith("4.build/lintcrux_build/generated/"):
        print(f)' "$PROJECT" | sort -u)
if [ "$want" != "$have" ]; then
  echo "run-lintcrux.sh: the sourceFiles of openpcie.lintcrux differ from run-lint.sh's" \
    "(< missing, > extra):" >&2
  diff <(echo "$want") <(echo "$have") | grep '^[<>]' >&2
  exit 3
fi

rm -rf "$GEN"
mkdir -p "$GEN/bin"
# Verible finds the .rules.verible_lint nearest to each file: our rules for
# the RTL, copied rather than linked (a Windows checkout turns a link into a
# text file); not tracked
cp "$REPO/4.build/hw_build.openXC7/run-lint.verible" "$REPO/2.rtl/0.common.opensource/.rules.verible_lint"

# ---- black boxes: the Xilinx primitives ---------------------------------------
"$PYTHON" "$REPO/4.build/hw_build.openXC7/gen_xilinx_bb.py" \
  "$("$YOSYS_CONFIG" --datdir)/xilinx" "$GEN/bb.sv" $PRIMS >/dev/null
# generated stubs: Verible's style rules do not apply (it reads the
# .rules.verible_lint nearest to each file)
printf '%s\n' -explicit-parameter-storage-type -line-length -module-filename \
  -no-trailing-spaces -no-tabs -undersized-binary-literal -positive-meaning-parameter-name \
  > "$GEN/.rules.verible_lint"

# ---- engine options through wrappers, as LintCrux 1.2 needed them -----------
# (https://github.com/Ferrite-Engineering/lintcrux/issues/55 and
# https://github.com/Ferrite-Engineering/lintcrux/issues/56, both fixed in 2.0;
# the wrappers still work with it)
# slang: absolute paths in its findings: slang runs in the folder of the first
# source, and a finding it reports as ../<file> would be dropped. No warnings
# from the PeakRDL csr.sv (generated; run-lint.sh waives its one,
# shift-count-overflow); its errors still count
cat > "$GEN/bin/slang" <<EOF
#!/bin/sh
[ "\$1" = --version ] && exec "$SLANG" "\$@"
exec "$SLANG" --diag-abs-paths --suppress-warnings "$REPO/4.build/csr_build/generated-files/csr.sv" "\$@"
EOF
# verible: the style findings run-lint.sh waives (run-lint-waivers.txt, with
# the reasons) are dropped here: the PeakRDL CSRs (generated), the PCIE_2_1
# attribute names that pcie_core.sv passes through, and the UNIMACRO shims
# (named as Xilinx's library; run-lint.sh's verible phase leaves them out).
# (Verible's own --waiver_files rejects a rule that another file's rules
# config turns off.)
# Exit 1 with nothing left is a clean run
cat > "$GEN/bin/verible-verilog-lint" <<EOF
#!/bin/bash
[ "\$1" = --version ] && exec "$VERIBLE" "\$@"
out=\$("$VERIBLE" "\$@" 2>&1); rc=\$?
out=\$(printf '%s\n' "\$out" | grep -v -E \\
  -e '/csr_build/generated-files/csr\.sv:.*\[(line-length|typedef-structs-unions)\]\$' \\
  -e '/csr_build/generated-files/csr_pkg\.sv:.*\((CSR_DATA_WIDTH|CSR_MIN_ADDR_WIDTH|CSR_SIZE)\)\. .*\[explicit-parameter-storage-type\]\$' \\
  -e '/hw_build\.openXC7/unimacro_shim\.v:' \\
  -e '/pcie/pcie_core\.sv:.*\(got: DISABLE_[A-Z0-9_]+\) .*\[positive-meaning-parameter-name\]\$')
[ -n "\$out" ] && printf '%s\n' "\$out"
[ \$rc -eq 1 ] && ! printf '%s\n' "\$out" | grep -q -E '\[[a-z-]+\]\$' && rc=0
exit \$rc
EOF
chmod +x "$GEN/bin/slang" "$GEN/bin/verible-verilog-lint"
# Verilator's waiver file by its absolute path: a relative one is looked up
# from the folder of the first source, not from the project's
"$PYTHON" - "$PROJECT" "$GEN/paths.lintcrux" <<'EOF'
import json, os, sys
project, dest = sys.argv[1:3]
opts = json.load(open(project))['perEngineOptions']
root = os.path.dirname(os.path.abspath(project))
vl = opts['verilator']
vl['waiverFiles'] = [os.path.join(root, f) for f in vl.get('waiverFiles', [])]
json.dump({'perEngineOptions': opts}, open(dest, 'w'), indent=2)
EOF

ENGINES="--verilator-path=$VERILATOR --verible-path=$GEN/bin/verible-verilog-lint --slang-path=$GEN/bin/slang
  --svlint-path=$SVLINT --config=$GEN/paths.lintcrux"

cd "$REPO"
exec "$LINTCRUX" $ENGINES "$@" "$PROJECT"

# -----------------------------------------------------------------------------
# Project:     openPCIE
# Description: NLnet-sponsored open-source implementation
# -----------------------------------------------------------------------------
