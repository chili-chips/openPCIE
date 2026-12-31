#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lint of the opensource RTL (2.rtl/0.common.opensource/src): syntax and
# limited semantic checks with a set of opensource tools, run in this order:
#
#   tags       every /*LINT:OK*/ sits on an output port, and every unique and
#              priority case of our RTL has a default (no tool needed)
#   verilator  Verilator --lint-only -Wall: unused/undriven signals, widths,
#              implicit nets, multiple drivers, blocking vs non-blocking, case
#   yosys      Yosys check on the read_slang netlist: combinational loops,
#              conflicting drivers, used-but-undriven wires, latches
#   reset      Yosys netlist and run-lint-reset.py: a control flop or flag with
#              no reset (data and address flops need none: waived by name);
#              the top, then eduBOS5 alone with RV32M and the counters
#   init       the same netlists after proc, and run-lint-init.py: an initial
#              value on an output port or a signal (initializer or initial
#              block); start values come from the reset. Memory contents are
#              allowed
#   ram        Yosys memory_libmap (synth_xilinx's) and run-lint-ram.py: a
#              memory mapped to block or LUT RAM with read-first or
#              transparency logic built in fabric; a shallow memory in block
#              RAM or a deep one in LUT RAM (LUT RAM up to 256 words on
#              Xilinx, RAM_LUT_MAX_DEPTH_XILINX)
#   iob        the reset phase's netlist and run-lint-iob.py: every data pin of
#              the top reaches its flop directly (input: pin to D; output: Q to
#              pin and nothing else), so the flop can sit in the I/O tile; the
#              GTP and clock pins are skipped, the slow pins (LEDs, PERST#)
#              waived by name
#   strobe     the reset phase's netlist of the top and run-lint-strobe.py:
#              every tick, strobe and clock enable (by name: tick, *_tick,
#              strobe_*, *_stb, *_ce, clk_en, ...) must be flopped, not logic
#   checkrtl   Yosys plugin checkrtl (chipsalliance/uhdm2rtlil) on the netlist
#              of the top: clock and reset domain crossings with no
#              synchronizer, logic before one, a bus synchronized bit by bit
#              that is not Gray coded, reconvergence, async resets computed
#              from logic or with no reset synchronizer, gated clocks, a
#              register with no reset whose X steers a reset one, the clocks
#              against the XDC (run-lint-checkrtl.py). A black box that has a
#              model in checkrtl_models (BUFGCTRL, FDCE, ...) is that RTL here,
#              read by the plugin's checkrtl_models pass. Needs no Vivado, so
#              in CI
#   slang     read_slang -Wextra: strict IEEE parse and elaboration, second
#              opinion; every error is a finding (read_slang has no
#              --lint-only, that needs standalone slang)
#   verible    Verible style rules (run-lint.verible): our case rule -- signals
#              and ports lower case, constants UPPER case -- and Verible's defaults
#   cdc        Vivado report_cdc: clock-domain crossings and their
#              synchronizers on the synthesized netlist, a second opinion to checkrtl
#   check-timing
#              Vivado check_timing on the same synthesis: clocks and
#              constraints (a register with no clock, unconstrained
#              endpoints, ports with no I/O delay, loops); HIGH and MEDIUM
#   methodology
#              Vivado report_methodology on the same synthesis: the XDC and
#              timing rules (TIMING-*, XDC*, ...); Critical Warning and Warning;
#              plus every Vivado CRITICAL WARNING on an XDC line (a constraint
#              that matches nothing)
#
#              cdc, check-timing and methodology share one Vivado run
#              (about 3 min); skipped without Vivado, so not in CI. The ghdl
#              phases of wireguard-fpga lint VHDL: there is none here.
#
# usage:  bash run-lint.sh [phase ...]      default: all phases
#         LANES=1 bash run-lint.sh            lint the x1 link (default x4)
#         GEN=2 bash run-lint.sh              lint the Gen2 build (default: link_pkg.sv's,
#                                             Gen1 at x4, Gen2 at x1)
#         CPU=picorv32 bash run-lint.sh       lint the PicoRV32 build (default edubos5;
#                                             edubos5_3stg: 3-stage pipeline)
#         LANES=1 INTEROP=1 bash run-lint.sh  lint the interop build (Vivado's ::interop):
#                                             RC_HOST_MEM, fpgacapZero (FCAPZ=1), x1 Gen1
#                                             on the connector's lane 0
#
# A phase whose tool is not found is skipped. Source ../set-env.sh first; the
# cdc, check-timing and methodology phases need Vivado. The tool commands can be overridden: VERILATOR, YOSYS
# (+ YOSYS_ARGS), YOSYS_CONFIG, PYTHON, VERIBLE, VIVADO. CHECKRTL is the
# checkrtl plugin: a .so built for this Yosys (a Yosys plugin must be rebuilt
# with every Yosys), or a name in Yosys' plugins directory (default checkrtl).
# Not there: the phase is skipped; there but does not load, or CHECKRTL set
# and not there: it fails. The tags and Verilator phases
# need the Xilinx primitive stubs that gen_xilinx_bb.py builds from the Yosys
# library: from yosys-config, or pass XILINX_BB=<stubs.sv> from a run that had
# Yosys. read_slang is built into the openXC7 Yosys, a plugin in the OSS CAD
# Suite: when YOSYS_ARGS is not set, it is "" if the Yosys has read_slang,
# else "-m slang".
#
# Sources are copied into a work directory (LINT_WORK, default mktemp -d) and
# every tool gets relative paths, since Windows tools cannot read UNC or WSL
# paths. Logs stay there: <phase>.log is the tool output, <phase>.findings the
# findings left after the waivers. A mktemp directory is removed when the run
# passes, and kept, its path printed, when the run fails or is stopped; a
# LINT_WORK one is always kept.
#
# Accepted findings are waived in two ways, each one reviewed:
#   - inline, on an unused output of an instance:  .PIN (/*LINT:OK*/)
#     waives the findings about that pin, from any phase; the tags phase flags
#     a /*LINT:OK*/ on an input, so it cannot hide a floating input
#   - run-lint-waivers.txt (or LINT_WAIVERS=<file>), for findings without a
#     source line of ours (generated code, Vivado reports, ...)
# Exit status is non-zero when any phase has findings that are not waived, or
# when its tool fails or stops before the step it reports on (FAILED in the
# summary): "0 finding(s)" always means the phase really ran.
#
# TODO: Verilator lints the SYN_YOSYS_BUG variant of the RTL, as the stubs have
#       no real parameters.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
RTL=$(cd "$HERE/../../2.rtl" && pwd)
SRC=$RTL/0.common.opensource
CSR=$(cd "$HERE/../csr_build/generated-files" && pwd)
. "$HERE/sources.sh"   # the design's file lists (2.rtl/top.filelist)
TOP=RC_opensource
PART=xc7a200tfbg484-3

VERILATOR=${VERILATOR:-verilator}
YOSYS=${YOSYS:-yosys}
YOSYS_CONFIG=${YOSYS_CONFIG:-yosys-config}
PYTHON=${PYTHON:-python3}
if [ -z "${YOSYS_ARGS+set}" ]; then   # "-m slang" where read_slang is a plugin
  if "$YOSYS" -p 'help read_slang' 2>/dev/null | grep -q 'read_slang \['; then
    YOSYS_ARGS=""
  else
    YOSYS_ARGS="-m slang"
  fi
fi
# a phase fails on a plugin that was asked for (CHECKRTL set) and is not there
CHECKRTL_SET=${CHECKRTL:+1}
CHECKRTL=${CHECKRTL:-checkrtl}
case $CHECKRTL in */*) CHECKRTL=$(realpath -m "$CHECKRTL") ;; esac
VERIBLE=${VERIBLE:-verible-verilog-lint}
VIVADO=${VIVADO:-vivado}
LANES=${LANES:-4}
GEN=${GEN:-}
CPU=${CPU:-edubos5}
case $CPU in
  picorv32) OTHER_CPU=edubos5; CPU_DEF=SOC_CPU_PICORV32 ;;
  edubos5)  OTHER_CPU=picorv32; CPU_DEF="" ;;
  edubos5_3stg) OTHER_CPU=picorv32; CPU_DEF=SOC_EDUBOS5_3STG ;;
  *) echo "CPU must be picorv32, edubos5 or edubos5_3stg, got \"$CPU\""; exit 1 ;;
esac
# INTEROP=1: RC_HOST_MEM (the host memory, the Root Port setup) and FCAPZ=1,
# whose JTAG window it uses; Gen1 unless GEN says otherwise
INTEROP=${INTEROP:-0}
case $INTEROP in
  0) ;;
  1) [ "$LANES" = 1 ] || { echo "INTEROP=1 needs LANES=1"; exit 1; }
     GEN=${GEN:-1}; CPU_DEF="$CPU_DEF RC_HOST_MEM" ;;
  *) echo "INTEROP must be 0 or 1, got \"$INTEROP\""; exit 1 ;;
esac
VL_DEFS=""; SL_DEFS=""; VIV_DEFS=""
for d in $CPU_DEF; do
  VL_DEFS="$VL_DEFS -D$d"; SL_DEFS="$SL_DEFS -D $d"; VIV_DEFS="$VIV_DEFS -verilog_define $d"
done
if [ $INTEROP = 1 ]; then
  # fpgacapZero's files carry a `timescale, ours take it from the command line
  VL_DEFS="$VL_DEFS -GFCAPZ=1 -Isrc/fpgacapZero --timescale 1ns/10ps"
  SL_DEFS="$SL_DEFS -G FCAPZ=1 -I src/fpgacapZero"
  VIV_DEFS="$VIV_DEFS -generic FCAPZ=1 -include_dirs src/fpgacapZero"
fi
WAIVERS=${LINT_WAIVERS:-$HERE/run-lint-waivers.txt}

PHASES=${*:-tags verilator yosys reset init ram iob strobe checkrtl slang verible cdc check-timing methodology}
PHASE_NAMES="tags verilator yosys reset init ram iob strobe checkrtl slang verible cdc check-timing methodology"
for ph in $PHASES; do  # every name first, before minutes of Vivado
  case " $PHASE_NAMES " in *" $ph "*) ;; *) echo "unknown phase: $ph ($PHASE_NAMES)"; exit 2 ;; esac
done
W=${LINT_WORK:-$(mktemp -d)}
# a mktemp work directory goes when the run passes; when it fails or is
# stopped, the work directory stays and its path is printed
LINT_PASSED=0
lint_leave() {
  if [ $LINT_PASSED = 0 ]; then echo "run-lint: work directory kept: $W"
  elif [ -z "${LINT_WORK:-}" ]; then rm -rf "$W"; fi
}
trap lint_leave EXIT
trap 'echo; echo "run-lint: stopped"; exit 130' INT TERM
mkdir -p "$W"
# a reused LINT_WORK keeps no stale sources, stubs or netlists (iob reads
# reset's netlist when both run)
rm -rf "$W/src" "$W/xdc" "$W/bb.sv" "$W"/reset*.json "$W"/init*.json "$W"/ram*.json "$W"/ram.mem

# ---- work copy; the files of sources.sh design_rtl, as the Makefile ------------
cp -r "$SRC/src" "$SRC/xdc" "$W/"
cp "$CSR/csr_pkg.sv" "$CSR/csr.sv" "$HERE/unimacro_shim.v" "$W/"
cp "$HERE/../sw_build/firmware.hex" "$W/"
LANE_XDC=$([ "$LANES" = 4 ] && echo x4g1g2 || echo x1g2)   # one x4 file for Gen1 and Gen2
[ $INTEROP = 1 ] && LANE_XDC=x1.lane0   # the interop build's lane
cp "$SRC/../2.RC-direct.opensource/xdc/RC-direct.$LANE_XDC.AcornCLE-215P.xdc" "$W/xdc/"
# fcapz.xdc: the JTAG clock, there only with FCAPZ=1
[ $INTEROP = 1 ] || rm -f "$W/xdc/fcapz.xdc"
cd "$W"

P=src/pcie
# the rendered lists as paths in the work copy (src/..., the CSRs at its
# top), on one line: Yosys scripts take them
rel() { sed -e "s#^$SRC/##" -e "s#^$CSR/##" | tr '\n' ' ' | sed 's/ $//'; }
SV=$(design_rtl "$RTL" $CPU | rel)
OWN_SV=$SV   # Verible: our RTL only, not the vendored fpgacapZero
[ $INTEROP = 0 ] || SV="$(fcapz_rtl "$RTL" | rel) $SV"
OTHER_CPU_SV=$(cpu_rtl "$RTL" $OTHER_CPU | rel)
EDUBOS5_SV=$(cpu_rtl "$RTL" edubos5 | rel)
[ -n "$SV" ] && [ -n "$OTHER_CPU_SV" ] && [ -n "$EDUBOS5_SV" ] ||
  { echo "run-lint.sh: the design's file lists do not render (see above)"; exit 2; }
SHIMS="unimacro_shim.v"
PRIMS="PCIE_2_1 GTPE2_CHANNEL GTPE2_COMMON MMCME2_ADV IBUFDS_GTE2 BUFG BUFGCTRL FDCE RAMB36E1 DSP48E1"
[ $INTEROP = 0 ] || PRIMS="$PRIMS BSCANE2"   # fpgacapZero's JTAG port

have() { command -v "$1" >/dev/null 2>&1; }
declare -A RESULT
skip() { RESULT[$1]="skipped ($2)"; echo "-- $1: skipped, $2"; }

# waiver regexes of one phase: the lines "<phase> <regex>" of the waivers file;
# a regex that never matches keeps grep -v -f from dropping every line when
# the phase has no waiver
waivers() {
  echo '^$'
  [ -f "$WAIVERS" ] || return 0
  awk -v ph="$1" '{ sub(/\r$/, "") } $1 == ph { sub(/^[ \t]*[^ \t]+[ \t]+/, ""); print }' "$WAIVERS"
}

# inline waivers .PIN (/*LINT:OK*/), as file:line:PIN (the first line keeps
# awk's NR==FNR test working when there is none)
{ echo "#"
  grep -n -o -E '\.[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\([[:space:]]*/\*LINT:OK\*/[[:space:]]*\)' $SV |
    sed -E 's/^([^:]*:[0-9]+):\.([A-Za-z0-9_]*).*/\1:\2/'
} > lint_ok.txt

found() {  # $1 phase; one finding per line on stdin (not a pipe: RESULT must stay in this shell)
  awk '!seen[$0]++' > $1.all  # a finding that several tops or runs share, once
  # drop findings about a pin waived inline: file:line plus the 'PIN' the tools
  # quote (Windows tools print \ in paths)
  awk 'NR == FNR { ok[$0] = 1; next }
       { l = $0; gsub(/\\/, "/", l)
         if (match(l, /[A-Za-z0-9_.\/-]+\.s?v:[0-9]+/)) {
           k = substr(l, RSTART, RLENGTH)
           if (match(l, /\047[A-Za-z_][A-Za-z0-9_]*\047/) && (k ":" substr(l, RSTART + 1, RLENGTH - 2)) in ok) next
         }
         print }' lint_ok.txt $1.all > $1.inline
  grep -E -v -f <(waivers $1) $1.inline > $1.findings
  local n=$(wc -l < $1.findings) t=$(wc -l < $1.all) i=$(wc -l < $1.inline)
  RESULT[$1]="$n finding(s), $((t - n)) waived ($((t - i)) inline)"
  [ "$n" -eq 0 ] || RESULT[$1]+=", see $W/$1.findings"
  echo "-- $1: $n finding(s), $((t - n)) waived ($((t - i)) inline)"
}

# A tool that fails, or stops before the step its findings come from, fails its
# phase: "0 finding(s)" must not stand for "not checked"
failed() {  # $1 phase, $2 reason, $3 its log (default $W/<phase>.log)
  RESULT[$1]="FAILED ($2), see ${3:-$W/$1.log}"
  echo "-- $1: FAILED, $2"
}

# after found: a tool that exits non-zero must show why. By default the
# findings left after the waivers must hold an error (Verilator's %Error or a
# "file:line[:col]: error:"): a waived warning never stands for a failed run.
# "any" (Verible, which exits 1 on any rule violation, waived or not):
# something must have been reported
exit_check() {  # $1 phase, $2 exit status, $3 "any" (optional)
  [ "$2" -eq 0 ] && return 0
  if [ "${3:-}" = any ]; then
    [ -s "$1.all" ] || failed "$1" "exit $2, nothing reported"
  elif ! grep -q -E '^%Error|^error:|: ?error:' "$1.findings"; then
    failed "$1" "exit $2, no unwaived error reported"
  fi
}

# Xilinx primitive stubs, for the tags, Verilator, Yosys and slang phases
bb() {
  [ -s bb.sv ] && return 0
  if [ -n "${XILINX_BB:-}" ]; then cp "$XILINX_BB" bb.sv
  elif have "$YOSYS_CONFIG"; then
    "$PYTHON" "$HERE/gen_xilinx_bb.py" "$("$YOSYS_CONFIG" --datdir)/xilinx" bb.sv $PRIMS >/dev/null
  else return 1; fi
}

# /*LINT:OK*/ on anything but an output port; the port directions come from the
# module headers of the design, the shims and the primitive stubs, plus the
# other CPU core: soc_top.sv instantiates both, behind `ifdef
run_tags() {
  bb || { skip tags "no Xilinx stubs (yosys-config or XILINX_BB)"; return; }
  "$PYTHON" - $OTHER_CPU_SV -- bb.sv $SHIMS $SV > tags.log <<'EOF'
import re, sys
ports_only = sys.argv[1:sys.argv.index('--')]
files = sys.argv[sys.argv.index('--') + 1:]
text = {f: open(f).read() for f in ports_only + files}
types = {'logic', 'wire', 'reg', 'signed', 'unsigned', 'var', 'bit', 'integer', 'tri'}
dirs = {}
for t in text.values():
    t = re.sub(r'//[^\n]*|/\*.*?\*/', '', t, flags=re.S)
    for m in re.finditer(r'\bmodule\s+(\w+)(.*?)\bendmodule', t, flags=re.S):
        d = dirs.setdefault(m.group(1), {})
        for p in re.finditer(r'\b(input|output|inout)\b(.*?)(?=\b(?:input|output|inout)\b|[;()]|$)',
                             re.sub(r'\[[^\]]*\]', ' ', m.group(2)), flags=re.S):
            for part in re.sub(r'\[[^\]]*\]', ' ', p.group(2)).split(','):
                w = [x for x in re.findall(r'[A-Za-z_]\w*', part) if x not in types]
                if w:
                    d.setdefault(w[-1], p.group(1))
tag  = re.compile(r'\.(\w+)\s*\(\s*/\*LINT:OK\*/\s*\)')
inst = re.compile(r'\s*([A-Za-z_]\w*)\s*(#|\s\w+\s*\()')
kw   = {'if', 'else', 'for', 'begin', 'end', 'case', 'assign', 'module', 'always', 'always_ff',
        'always_comb', 'initial', 'function', 'task', 'return', 'generate'}
for f in files:
    lines = text[f].split('\n')
    for n, line in enumerate(lines, 1):
        for m in tag.finditer(line):
            typ = next((t.group(1) for i in range(n - 1, -1, -1)
                        for t in [inst.match(lines[i])] if t and t.group(1) not in kw), None)
            d = dirs.get(typ, {}).get(m.group(1))
            if d != 'output':
                print(f'{f}:{n}: LINT:OK on {d or "unknown"} port {typ}.{m.group(1)}')
# our RTL rule: every unique and priority case has a default, also a full one
# (no tool checks it: Verible's case-missing-default skips unique, Verilator
# and slang only flag values no item covers); unique0 has none
tok = re.compile(r'\b(?:(unique0|unique|priority)\s+)?(case[zx]?|endcase|default)\b|([{}])')
blank = re.compile(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/', re.S)
for f in files:
    if re.search(r'picorv32|^csr(_pkg)?\.sv$|\.v$', f):  # PicoRV32, the PeakRDL CSR, stubs
        continue
    # strings and comments blanked, newlines kept, so line numbers stay
    t = blank.sub(lambda m: re.sub(r'[^\n]', ' ', m.group(0)), text[f])
    stack, braces = [], 0  # one [qualifier, line, brace depth, has default] per open case
    for m in tok.finditer(t):
        if m.group(3):
            braces += 1 if m.group(3) == '{' else -1
        elif m.group(2).startswith('case'):
            stack.append([m.group(1), t.count('\n', 0, m.start()) + 1, braces, False])
        elif m.group(2) == 'default':
            # a case label, not '{default: ...} in an assignment pattern
            if stack and stack[-1][2] == braces:
                stack[-1][3] = True
        elif stack:
            q, n, _, has = stack.pop()
            if q in ('unique', 'priority') and not has:
                print(f'{f}:{n}: {q} case without default')
    for q, n, _, _ in stack:
        print(f'{f}:{n}: case without endcase (an `ifdef around case or endcase?)')
EOF
  local rc=$?
  [ $rc -eq 0 ] || { failed tags "exit $rc"; return; }
  found tags < tags.log
}

# LintCrux (CI, lintcrux_build/run-lintcrux.sh) runs the same Verilator with a
# waiver list of its own, lintcrux.vlt. A warning accepted here and not there
# turns CI red, and this lint would not show it: so lint once more with that
# list, and report what it leaves of our accepted warnings. Only in the default
# configuration, the one LintCrux lints
lintcrux_step() {
  local vlt=$HERE/../lintcrux_build/lintcrux.vlt
  [ -f "$vlt" ] && [ "$LANES" = 4 ] && [ -z "$GEN" ] && [ -z "$VL_DEFS" ] && [ $CPU = edubos5 ] || return 0
  # the sources have relative paths here: src/x.sv is LintCrux's */src/x.sv, and
  # csr.sv its */csr_build/generated-files/csr.sv
  sed -E -e 's#-file "\*/csr_build/generated-files/#-file "#' -e 's#-file "\*/#-file "*#' \
    "$vlt" > lintcrux.vlt
  "$VERILATOR" --lint-only -Wall -Wno-fatal --top-module $TOP -DSYN_YOSYS_BUG -DPCIE_LANES=$LANES \
    -Isrc -I$P waive.vlt lintcrux.vlt bb.sv $SV $SHIMS > lintcrux.log 2>&1
  if [ $? -ne 0 ] && ! grep -q '^%' lintcrux.log; then
    echo "lintcrux.vlt: Verilator does not run with it, see lintcrux.log"
  fi
  grep -E '^%Error' lintcrux.log | grep -F -x -v -f <(grep -E '^%Error' verilator.log; echo '#') |
    sed 's/^/lintcrux.vlt: /'
  grep -E '^%Warning' lintcrux.log | grep -E -f <(waivers verilator) |
    sed 's/^%Warning-/lintcrux.vlt does not accept what run-lint-waivers.txt does: /'
}

run_verilator() {
  have "$VERILATOR" || { skip verilator "$VERILATOR not found"; return; }
  bb || { skip verilator "no Xilinx stubs (yosys-config or XILINX_BB)"; return; }
  cat > waive.vlt <<'EOF'
`verilator_config
lint_off -file "*bb.sv"
lint_off -file "*_shim.v"
lint_off -file "*fpgacapZero/*"
EOF
  "$VERILATOR" --lint-only -Wall -Wno-fatal --top-module $TOP -DSYN_YOSYS_BUG -DPCIE_LANES=$LANES ${GEN:+-DPCIE_GEN=$GEN} $VL_DEFS \
    -Isrc -I$P waive.vlt bb.sv $SV $SHIMS > verilator.log 2>&1
  local rc=$?
  lintcrux_step > lintcrux.step
  found verilator < <(grep -E '^%(Warning|Error)' verilator.log; cat lintcrux.step)
  exit_check verilator $rc
}

run_yosys() {
  have "$YOSYS" || { skip yosys "$YOSYS not found"; return; }
  bb || { skip yosys "no Xilinx stubs"; return; }
  "$YOSYS" $YOSYS_ARGS -q -l yosys.log -p "read_slang -D SYN_YOSYS_BUG -D PCIE_LANES=$LANES ${GEN:+-D PCIE_GEN=$GEN} $SL_DEFS --top $TOP -I $P -I src \
      bb.sv $SV $SHIMS; hierarchy -check -top $TOP; proc; check -nolatches -initdrv" \
      >/dev/null 2>&1
  local rc=$?
  if [ $rc -ne 0 ] || ! grep -q 'Executing CHECK pass' yosys.log; then
    failed yosys "exit $rc, CHECK pass not reached"; return
  fi
  # read_slang's own warnings are the slang phase's business; take check's
  found yosys < <(awk '/Executing CHECK pass/ { c = 1 } c && /^Warning:/' yosys.log)
}

# Our rule: every control flop and flag has a reset; data and address flops
# need none. A flop with no reset that reaches an enable, a select or a reset
# starts at X in a 4-state simulator and can lock the design up (eduBOS5
# dmem_vld). One finding per flop, at its source line; the rules are in
# run-lint-reset.py.
run_reset() {
  have "$YOSYS" || { skip reset "$YOSYS not found"; return; }
  bb || { skip reset "no Xilinx stubs"; return; }
  "$YOSYS" $YOSYS_ARGS -q -l reset.log -p "read_slang -D SYN_YOSYS_BUG -D PCIE_LANES=$LANES ${GEN:+-D PCIE_GEN=$GEN} $SL_DEFS --top $TOP -I $P -I src \
      bb.sv $SV $SHIMS; hierarchy -check -top $TOP; proc; write_json init.json; flatten; opt_expr; opt_clean; opt_dff; opt_clean; \
      write_json reset.json" >/dev/null 2>&1
  local rc=$?
  [ $rc -eq 0 ] && [ -s reset.json ] || { failed reset "exit $rc, no netlist"; return; }
  "$PYTHON" "$HERE/run-lint-reset.py" reset.json > reset.out 2>> reset.log
  local rc2=$?
  [ $rc2 -eq 0 ] || { failed reset "netlist check exit $rc2"; return; }
  # eduBOS5 alone with the options no SoC build sets: RV32M (in RTL, the
  # DSP48E1 is a primitive) and the counters
  "$YOSYS" $YOSYS_ARGS -q -l reset.cpu.log -p "read_slang --top edubos5 -G USE_HW_MUL=1 -G EN_COUNTERS=1 \
      -I src $(echo $EDUBOS5_SV); hierarchy -check -top edubos5; proc; write_json init.cpu.json; flatten; opt_expr; \
      opt_clean; opt_dff; opt_clean; write_json reset.cpu.json" >/dev/null 2>&1
  rc=$?
  [ $rc -eq 0 ] && [ -s reset.cpu.json ] || { failed reset "eduBOS5 RV32M: exit $rc, no netlist"; return; }
  "$PYTHON" "$HERE/run-lint-reset.py" reset.cpu.json >> reset.out 2>> reset.log ||
    { failed reset "eduBOS5 RV32M: netlist check failed"; return; }
  found reset < <(sort -u reset.out)
}

# Our rule: no initial value on an output port or a signal; a flop starts from
# its reset. Uses the netlists after proc that the reset phase writes when
# this run made them: the top, and eduBOS5 alone. The rules are in
# run-lint-init.py
run_init() {
  have "$YOSYS" || { skip init "$YOSYS not found"; return; }
  bb || { skip init "no Xilinx stubs"; return; }
  local rc
  if [[ " $PHASES " != *" reset "* ]] || [ ! -s init.json ] || [ ! -s init.cpu.json ]; then
    "$YOSYS" $YOSYS_ARGS -q -l init.log -p "read_slang -D SYN_YOSYS_BUG -D PCIE_LANES=$LANES ${GEN:+-D PCIE_GEN=$GEN} $SL_DEFS --top $TOP -I $P -I src \
        bb.sv $SV $SHIMS; hierarchy -check -top $TOP; proc; write_json init.json" >/dev/null 2>&1
    rc=$?
    [ $rc -eq 0 ] && [ -s init.json ] || { failed init "exit $rc, no netlist"; return; }
    "$YOSYS" $YOSYS_ARGS -q -l init.cpu.log -p "read_slang --top edubos5 -G USE_HW_MUL=1 -G EN_COUNTERS=1 \
        -I src $(echo $EDUBOS5_SV); hierarchy -check -top edubos5; proc; write_json init.cpu.json" >/dev/null 2>&1
    rc=$?
    [ $rc -eq 0 ] && [ -s init.cpu.json ] || { failed init "eduBOS5 RV32M: exit $rc, no netlist"; return; }
  fi
  { "$PYTHON" "$HERE/run-lint-init.py" init.json && "$PYTHON" "$HERE/run-lint-init.py" init.cpu.json; } \
    > init.out 2>> init.log || { failed init "netlist check failed"; return; }
  found init < <(sort -u init.out)
}

# A memory mapped to block or LUT RAM must need no read-first or transparency
# logic in fabric: Yosys builds it there, saying so only in its debug log.
# synth_xilinx up to its memory mapping, then that step under debug, so the
# libraries and options are synth_xilinx's own. The memories' source lines
# come from a netlist written before it (after it, the simulation models it
# reads stop write_json). One finding per memory, at its source line; the
# rules are in run-lint-ram.py.
# Also the size of each memory, from a dump of the memories just before the
# mapping: depth first, LUT RAM up to RAM_LUT_MAX_DEPTH_XILINX words (256),
# block RAM deeper; width never decides (run-lint-ram.py)
run_ram() {
  have "$YOSYS" || { skip ram "$YOSYS not found"; return; }
  bb || { skip ram "no Xilinx stubs"; return; }
  local syn="synth_xilinx -family xc7 -top $TOP"
  "$YOSYS" $YOSYS_ARGS -q -l ram.log -p "read_slang -D SYN_YOSYS_BUG -D PCIE_LANES=$LANES ${GEN:+-D PCIE_GEN=$GEN} $SL_DEFS --top $TOP -I $P -I src \
      bb.sv $SV $SHIMS; hierarchy -check -top $TOP; proc; flatten; write_json ram.json; \
      $syn -run begin:map_memory; tee -q -o ram.mem dump t:\$mem_v2; debug $syn -run map_memory:map_ffram" \
      >/dev/null 2>&1
  local rc=$?
  [ $rc -eq 0 ] && [ -s ram.json ] && [ -e ram.mem ] && grep -q 'Executing MEMORY_LIBMAP' ram.log ||
    { failed ram "exit $rc, memory_libmap not reached"; return; }
  "$PYTHON" "$HERE/run-lint-ram.py" ram.log ram.json ram.mem > ram.out 2>> ram.log ||
    { failed ram "log check failed"; return; }
  found ram < <(sort -u ram.out)
}

# IOB flops: every data pin of the top reaches its flop directly, so Vivado
# and nextpnr can put the flop in the I/O tile (run-lint-iob.py). Uses the
# reset phase's netlist when this run made one
run_iob() {
  have "$YOSYS" || { skip iob "$YOSYS not found"; return; }
  bb || { skip iob "no Xilinx stubs"; return; }
  local rc
  if [[ " $PHASES " != *" reset "* ]] || [ ! -s reset.json ]; then
    "$YOSYS" $YOSYS_ARGS -q -l iob.log -p "read_slang -D SYN_YOSYS_BUG -D PCIE_LANES=$LANES ${GEN:+-D PCIE_GEN=$GEN} $SL_DEFS --top $TOP -I $P -I src \
        bb.sv $SV $SHIMS; hierarchy -check -top $TOP; proc; flatten; opt_expr; opt_clean; opt_dff; opt_clean; write_json reset.json" \
        >/dev/null 2>&1
    rc=$?
    [ $rc -eq 0 ] && [ -s reset.json ] || { failed iob "exit $rc, no netlist"; return; }
  fi
  "$PYTHON" "$HERE/run-lint-iob.py" reset.json > iob.out 2>> iob.log ||
    { failed iob "netlist check failed"; return; }
  found iob < <(sort -u iob.out)
}

# Ticks, strobes and clock enables must be flopped: logic in their place adds
# itself to every path they enable (run-lint-strobe.py). Uses the reset
# phase's netlist of the top when this run made one
run_strobe() {
  have "$YOSYS" || { skip strobe "$YOSYS not found"; return; }
  bb || { skip strobe "no Xilinx stubs"; return; }
  local rc
  if [[ " $PHASES " != *" reset "* ]] || [ ! -s reset.json ]; then
    "$YOSYS" $YOSYS_ARGS -q -l strobe.log -p "read_slang -D SYN_YOSYS_BUG -D PCIE_LANES=$LANES ${GEN:+-D PCIE_GEN=$GEN} $SL_DEFS --top $TOP -I $P -I src \
        bb.sv $SV $SHIMS; hierarchy -check -top $TOP; proc; flatten; opt_expr; opt_clean; opt_dff; opt_clean; write_json reset.json" \
        >/dev/null 2>&1
    rc=$?
    [ $rc -eq 0 ] && [ -s reset.json ] || { failed strobe "exit $rc, no netlist"; return; }
  fi
  "$PYTHON" "$HERE/run-lint-strobe.py" reset.json > strobe.out 2>> strobe.log ||
    { failed strobe "netlist check failed"; return; }
  found strobe < <(sort -u strobe.out)
}

# CDC, reset and clock checks with the checkrtl plugin, on the netlist of the
# top after opt_dff, as the reset phase makes it: read_slang gives a
# synchronous reset as a mux before a $dff, which the plugin would take for
# logic before a synchronizer; opt_dff makes it the flop's reset pin.
#   checkrtl_models the plugin's pass (8ce297e2 or newer): plain RTL in place of
#                   the black boxes that have a model in checkrtl_models
#                   (<name>.sv, -dir, ahead of the plugin's own) or are listed
#                   in one-clock.txt (a clocked shell made from the ports).
#                   README.md there: the method, how to add one.
#                   NO_CHECKRTL_MODELS=1 runs without the pass, to compare
#   -clock-buffers  only these black boxes pass a clock on. Not BUFGCTRL, which
#                   the plugin's default list has: it has a model
#   -cdc-attr none  ASYNC_REG does not excuse a crossing: the plugin would
#                   accept a single marked flop with no second stage
#   -sdc            the XDC files of the build, the reference for rule sdc:
#                   every clock of the design declared, every declared clock
#                   on a real object, and every crossing between two clocks
#                   declared
# The rules are those on clocks and resets, sdc, and xctrl (17fbba4a or
# newer): a register with no reset and no power-up value whose X decides what
# a reset register captures, or what it captures itself. Data and address
# flops need no reset (the reset phase checks the control ones); a data
# register it still takes for control is declared: -data CHECKRTL_DATA, as
# design names, or (* checkrtl_data *) in our RTL.
# Then rstglitch once more with -all, in a run of its own (-all also widens
# cdc, rdc and cdcbus): kind gated, any logic on an asynchronous reset, as
# Vivado's LUTAR-1. Not rstmix: opt_dff makes a synchronous reset pin of any
# select that picks a constant, of either level.
CHECKRTL_RULES="cdc cdcbus cdcdup reconv rdc rstsync rstglitch rstclk clkdata clkgate clkedge looppath sdc xctrl"
CHECKRTL_DATA=(
  'u_soc.cpu.dmem_wdat'  # eduBOS5's store data: soc_top reads the tx.send count in it only on a store
  '*.pcpi_div.dividend' '*.pcpi_div.divisor'  # PicoRV32: divider operands (CPU=picorv32)
  '*.pcpi_mul.rs1'                            # PicoRV32: multiplier operand
)
run_checkrtl() {
  have "$YOSYS" || { skip checkrtl "$YOSYS not found"; return; }
  bb || { skip checkrtl "no Xilinx stubs"; return; }
  rm -f checkrtl.*
  if ! "$YOSYS" -m "$CHECKRTL" -p 'help checkrtl' > checkrtl.log 2>&1 ||
     ! grep -q '^ *checkrtl \[' checkrtl.log; then
    if [ -z "$CHECKRTL_SET" ] && grep -q 'checkrtl\.so: cannot open shared object file' checkrtl.log; then
      skip checkrtl "no checkrtl plugin in $YOSYS (set CHECKRTL=<checkrtl.so>)"
    else
      failed checkrtl "plugin $CHECKRTL does not load"
    fi
    return
  fi
  # older ones report every data register as unreset_control
  grep -q '^ *-data <pattern>' checkrtl.log ||
    { failed checkrtl "checkrtl plugin too old, need 17fbba4a or newer (no -data)"; return; }
  # a black box that has a model is that RTL here
  local rc models="checkrtl_models -dir $HERE/checkrtl_models -one-clock-file $HERE/checkrtl_models/one-clock.txt;"
  if [ -n "${NO_CHECKRTL_MODELS:-}" ]; then
    models=""
  elif ! "$YOSYS" -m "$CHECKRTL" -p 'help checkrtl_models' > checkrtl.log 2>&1 ||
       ! grep -q '^ *checkrtl_models \[' checkrtl.log; then
    failed checkrtl "checkrtl plugin too old, need 8ce297e2 or newer (no checkrtl_models pass)"
    return
  fi
  local d data=""
  for d in "${CHECKRTL_DATA[@]}"; do data+="-data $d "; done
  cat xdc/*.xdc > checkrtl.sdc   # the files the build reads
  # CHECKRTL_MODELS_PATH unset: only our models and the plugin's
  env -u CHECKRTL_MODELS_PATH \
  "$YOSYS" $YOSYS_ARGS -m "$CHECKRTL" -q -l checkrtl.log -p "read_slang -D SYN_YOSYS_BUG -D PCIE_LANES=$LANES ${GEN:+-D PCIE_GEN=$GEN} $SL_DEFS --top $TOP -I $P -I src \
      bb.sv $SV $SHIMS; $models hierarchy -check -top $TOP; \
      proc; flatten; opt_expr; opt_clean; opt_dff; opt_clean; write_json checkrtl.net.json; \
      checkrtl $(printf -- '-rule %s ' $CHECKRTL_RULES) \
      $data \
      -clock-buffers BUFG,IBUFDS_GTE2 -cdc-attr none -sdc checkrtl.sdc \
      -max-violations 0 -json checkrtl.json; \
      checkrtl -rule rstglitch -all -clock-buffers BUFG,IBUFDS_GTE2 -cdc-attr none \
      -max-violations 0 -json checkrtl.rstglitch.json" >/dev/null 2>&1
  rc=$?
  [ $rc -eq 0 ] && [ "$(grep -c '^==== end of checkrtl report' checkrtl.log)" -eq 2 ] &&
    [ -s checkrtl.json ] && [ -s checkrtl.rstglitch.json ] ||
    { failed checkrtl "exit $rc, no report"; return; }
  "$PYTHON" "$HERE/run-lint-checkrtl.py" checkrtl.json checkrtl.net.json checkrtl.rstglitch.json \
    > checkrtl.out 2>> checkrtl.log ||
    { failed checkrtl "report check failed"; return; }
  found checkrtl < <(sed -E 's#^[^ :]*/hw_build\.openXC7/(checkrtl_models/)#\1#' checkrtl.out | sort -u)
}

run_slang() {
  have "$YOSYS" || { skip slang "$YOSYS not found"; return; }
  bb || { skip slang "no Xilinx stubs"; return; }
  "$YOSYS" $YOSYS_ARGS -q -l slang.log -p "read_slang -D SYN_YOSYS_BUG -D PCIE_LANES=$LANES ${GEN:+-D PCIE_GEN=$GEN} $SL_DEFS --top $TOP -I $P -I src \
      -Wextra bb.sv $SV $SHIMS" >/dev/null 2>&1
  local rc=$?
  # Yosys' built-in read_slang prints "file:line:col: warning:" and "error:",
  # the yosys-slang plugin (OSS CAD Suite, CI) "file:line: Warning:", read_slang's
  # elaboration errors "file:line: ERROR:" (or "Error:"): bring all to the first
  # form, so the waivers match either and every error is a finding. A Yosys
  # ERROR with no source line is one too ("Design elaboration failed" only sums
  # up the errors above it)
  found slang < <(sed -E 's/^([^ :]+:[0-9]+): Warning:/\1:0: warning:/;
                          s/^([^ :]+:[0-9]+): (Error|ERROR):/\1:0: error:/;
                          /^ERROR: Design elaboration failed/d;
                          s/^ERROR: /yosys: error: /' slang.log |
                  grep -E '^([^ ]+: )?(warning|error):')
  exit_check slang $rc
}

run_verible() {
  have "$VERIBLE" || { skip verible "$VERIBLE not found"; return; }
  cp "$HERE/run-lint.verible" .
  "$VERIBLE" --rules_config=run-lint.verible $OWN_SV > verible.log 2>&1
  local rc=$?
  [ $rc -le 1 ] || { failed verible "exit $rc"; return; }
  found verible < <(grep -E ':[0-9]+:[0-9]+' verible.log)
  exit_check verible $rc any
}

# Vivado has its own XPM and UNIMACRO libraries, so no shims here. One
# synthesis serves the cdc, check-timing and methodology phases (about 3 min);
# VIVADO_RC keeps its outcome
VIVADO_RC=
vivado_run() {
  [ -n "$VIVADO_RC" ] && return $VIVADO_RC
  cat > vivado.tcl <<EOF
read_verilog -sv {$SV}
read_xdc [glob xdc/*.xdc]
synth_design -top $TOP -part $PART -flatten_hierarchy rebuilt -verilog_define PCIE_LANES=$LANES${GEN:+ -verilog_define PCIE_GEN=$GEN}$VIV_DEFS
report_cdc -details -file cdc.rpt
report_clock_interaction -file clock_interaction.rpt
check_timing -verbose -file check_timing.rpt
report_methodology -file methodology.rpt
EOF
  rm -f cdc.rpt check_timing.rpt methodology.rpt
  "$VIVADO" -mode batch -nojournal -log vivado.log -source vivado.tcl >/dev/null 2>&1
  VIVADO_RC=$?
  echo "exit $VIVADO_RC" > vivado.err
  [ $VIVADO_RC -eq 0 ] && [ -s cdc.rpt ] && [ -s check_timing.rpt ] && [ -s methodology.rpt ] ||
    { [ $VIVADO_RC -eq 0 ] && VIVADO_RC=3; echo "exit $VIVADO_RC, a report is missing" > vivado.err; }
  return $VIVADO_RC
}

vivado_phase() {  # $1 phase: skip without Vivado, else run it once
  have "$VIVADO" || { skip $1 "$VIVADO not found"; return 1; }
  vivado_run || { failed $1 "Vivado: $(cat vivado.err)" "$W/vivado.log"; return 1; }
}

run_cdc() {
  vivado_phase cdc || return
  # detail rows: <row> CDC-<n> <severity> <description> ... <from> <to>
  found cdc < <(grep -E '^ +[0-9]+ +CDC-[0-9]+ +(Critical|Warning) ' cdc.rpt)
}

# check_timing: every HIGH or MEDIUM line, as "<check>: <line>" (no_clock,
# unconstrained_internal_endpoints, no_input_delay, multiple_clock, loops, ...)
run_check_timing() {
  vivado_phase check-timing || return
  found check-timing < <(awk '/^[0-9]+\. checking / { chk = $3 }
      /\((HIGH|MEDIUM)\) *$/ { l = $0; sub(/^ +/, "", l); print chk ": " l }' check_timing.rpt)
}

# report_methodology: every Critical Warning and Warning, as
# "<rule> <severity>: <message>" (TIMING-17 Critical Warning: The clock pin ...);
# and every CRITICAL WARNING of the Vivado run that points at an XDC line
# (a constraint on nothing: "'set_property' expects at least one object"), as
# "XDC <file>:<line>: <message>"
run_methodology() {
  vivado_phase methodology || return
  found methodology < <(awk '/^[A-Z]+-[0-9]+#[0-9]+ (Critical Warning|Warning) *$/ {
      r = $1; sub(/#.*/, "", r); s = $0; sub(/^[^ ]+ /, "", s); sub(/ +$/, "", s)
      getline; getline m; sub(/ +$/, "", m); print r " " s ": " m }' methodology.rpt
    sed -n -E 's#^CRITICAL WARNING: (.*) \[([^]]*/)?([^]/]+\.xdc):([0-9]+)\]$#XDC \3:\4: \1#p' vivado.log)
}

for ph in $PHASES; do
  echo "== $ph"; run_${ph//-/_}  # names checked at start-up
done

echo; echo "== summary  (x$LANES${GEN:+ Gen$GEN}$([ $INTEROP = 1 ] && echo ", interop")${LINT_WORK:+, $W})"
FAIL=0
for ph in $PHASES; do
  printf '  %-14s %s\n' "$ph" "${RESULT[$ph]}"
  case ${RESULT[$ph]} in skipped*|"0 finding"*) ;; *) FAIL=1 ;; esac
done
[ $FAIL = 1 ] || LINT_PASSED=1
exit $FAIL

# -----------------------------------------------------------------------------
# Project:     openPCIE
# Description: NLnet-sponsored open-source implementation
# Version:     1.0
# Date:        May 24, 2024
# -----------------------------------------------------------------------------
