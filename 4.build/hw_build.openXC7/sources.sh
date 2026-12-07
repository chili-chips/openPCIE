# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause

#==========================================================================
# openPCIE * NLnet-sponsored open-source implementation
#--------------------------------------------------------------------------
# Description:
#   The RTL file lists, one place for the Makefile (synthesis), run-lint.sh,
#   run-format.sh, run-leq.sh and LintCrux. They read 2.rtl/top.filelist and
#   its sub-lists, rendered by filelist.sh beside this file. Source it, then
#   call a function with the 2.rtl directory; a relative one gives paths
#   relative to the current folder, an absolute one absolute paths. One path
#   a line:
#
#     design_rtl <2.rtl> [CPU]
#                           the files of RC_opensource for one CPU build
#                           (edubos5, the default, edubos5_3stg or picorv32),
#                           in compile order: top.filelist without the other
#                           core (soc_top builds one, by `ifdef; it imports
#                           edubos5_pkg with either)
#     cpu_rtl <2.rtl> <CPU> the files of that core (edubos5_3stg: edubos5's)
#     fcapz_rtl <2.rtl>     fpgacapZero, for FCAPZ=1 (fcapz.filelist)
#     own_rtl <2.rtl>       what run-format.sh formats: the files of
#                           top.filelist but the generated CSRs
#==========================================================================

FILELIST_SH=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/filelist.sh
RTL_SRC=0.common.opensource/src

# render the lists $2... of the 2.rtl directory $1, relative to the current
# folder when $1 is relative. A list that does not render: filelist.sh's
# error on stderr, exit status 1
render_rtl() {
  local r=$1 out
  shift
  out=$(bash "$FILELIST_SH" "$@") || return 1
  case $r in
    /*) echo "$out" ;;
    *) echo "$out" | sed "s#^$PWD/##" ;;
  esac
}

cpu_rtl() {
  case $2 in
    edubos5 | edubos5_3stg) render_rtl "$1" "$1/$RTL_SRC/CPU.eduBOS5/edubos5.filelist" ;;
    picorv32) render_rtl "$1" "$1/$RTL_SRC/picorv32.filelist" ;;
    *) echo "sources.sh: CPU must be edubos5, edubos5_3stg or picorv32, got \"$2\"" >&2; return 1 ;;
  esac
}

design_rtl() {
  local r=$1 cpu=${2:-edubos5} top other
  top=$(render_rtl "$r" "$r/top.filelist") || return 1
  case $cpu in
    picorv32) other=$(cpu_rtl "$r" edubos5 | grep -v '/edubos5_pkg\.sv$') ;;
    *) other=$(cpu_rtl "$r" picorv32) ;;
  esac || return 1
  echo "$top" | grep -v -x -F -f <(echo "$other")
}

fcapz_rtl() {
  render_rtl "$1" "$1/$RTL_SRC/fcapz.filelist"
}

own_rtl() {
  local top
  top=$(render_rtl "$1" "$1/top.filelist") || return 1
  echo "$top" | grep -v '/csr_build/generated-files/'
}

# -----------------------------------------------------------------------------
# Project:     openPCIE
# Description: NLnet-sponsored open-source implementation
# -----------------------------------------------------------------------------
