#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# filelist.sh LIST...: renders source lists, the one rule for every flow of
# this repo (synthesis, lint, LEQ, format, LintCrux, the co-simulation, the
# SOC and eduBOS5 benches). Prints the files the lists name, in order, one
# absolute path a line.
#
# A list: one path a line, relative to the folder of the list itself; lines
# starting with // and blank lines are skipped; `-F <list>` reads another list
# there (its path relative to the including list). No defines, no options.
# A file or list that does not exist is an error (exit 1), and so is a file
# named twice in one call (all its lists together).
#
#   2.rtl/top.filelist        the design RTL; its sub-lists, one per area,
#                             under 2.rtl/0.common.opensource/src
#   5.sim/*.filelist          the co-simulation benches, after openPCIE_BFM's
#                             2.rtl/bfm.filelist and $VIP_DIR/vip.filelist
#   5.sim/soc/tb_soc.filelist the SOC bench
set -euo pipefail
die() { echo "filelist.sh: $*" >&2; exit 1; }

# path relative to DIR, made absolute; .. resolved, symlinks kept
abs() {
    case $2 in /*) realpath -m -s -- "$2" ;; *) realpath -m -s -- "$1/$2" ;; esac
}

render() {
    local list=$1 dir line p
    [ -f "$list" ] || die "no list $list"
    dir=$(cd "$(dirname "$list")" && pwd)
    while IFS= read -r line || [ -n "$line" ]; do
        line=${line%$'\r'}
        line=${line#"${line%%[![:space:]]*}"}     # leading blanks
        line=${line%"${line##*[![:space:]]}"}     # trailing blanks
        case $line in
            '' | //*) ;;
            -F\ *)
                p=${line#-F}
                p=${p#"${p%%[![:space:]]*}"}
                render "$(abs "$dir" "$p")" ;;
            -*) die "$list: only -F <list> is allowed: $line" ;;
            *)
                p=$(abs "$dir" "$line")
                [ -f "$p" ] || die "$list: no file $line"
                [ -z "${SEEN[$p]:-}" ] || die "$list: $line is named twice (also in ${SEEN[$p]})"
                SEEN[$p]=$list
                echo "$p" ;;
        esac
    done < "$list"
}

declare -A SEEN=()
[ $# -gt 0 ] || die "usage: filelist.sh LIST..."
for l in "$@"; do render "$l"; done
