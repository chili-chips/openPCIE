#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Regression, before a push: the sanity runs, then the link widths and rates,
# the switched variant, the other CPUs and cores, the endpoint's faults
# (SIM_FAULT) on both RCs, openCologne-PCIE's endpoint behind the hard macro, the RC model's PHYs and load, 100 random seeds of
# the tester, the checker against broken endpoints (mutants), and eduBOS5's
# RV32M and halt benches, and the host memory alone (host_mem).
# A run that fails by design is reported as "known"; update KNOWN when that
# changes. Prints one line per run, in this order, logs in obj/regression/;
# exits 1 if a run fails that should pass, or a known one passes.
# Needs the environment of 4.build/set-env.sh (Vivado for XSIM).
#
# JOBS runs side by side, each in its own obj/regression/<name>/ (make
# RUN_DIR), after the VIP they share is built (make vip), the longest first.
# The seeds and the mutants run JOBS at a time (at most 8 and 6), the SOC
# bench's build on cores/JOBS. Default: half the cores, at most one run per
# RUN_MB of free memory (a run peaks at about 1.5 GB). JOBS=1 given: one after
# the other, in this folder, as make alone (8 seeds, 6 mutants at a time).
# Ctrl-C stops every run. Needs bash 5.1 or later.
# 2026-11-29, 16 cores: 15 min at JOBS=8 (all runs at most 10 GB), 37 min at
# JOBS=1.
#
# Usage: [JOBS=N] bash run-regression.sh [-j N] [make variables, e.g. SEED=2]

set -u
if ((BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1] < 501)); then
    echo "run-regression.sh needs bash 5.1 or later (wait -n -p), not $BASH_VERSION"; exit 2
fi
cd "$(dirname "$0")"
HERE=$PWD
LOG=$HERE/obj/regression
mkdir -p $LOG
fails=0

# -j N (anywhere); the rest are make variables
args=()
while [ $# -gt 0 ]; do
    case "$1" in
        -j) [ $# -ge 2 ] || { echo "-j needs a number"; exit 2; }; JOBS=$2; shift 2 ;;
        -j*) JOBS=${1#-j}; shift ;;
        *) args+=("$1"); shift ;;
    esac
done
set -- "${args[@]}"

RUN_MB=3000
min() { echo $(($1 < $2 ? $1 : $2)); }
if [ -n "${JOBS:-}" ]; then
    case "$JOBS" in
        *[!0-9]* | 0*) echo "JOBS must be a positive number (got \"$JOBS\")"; exit 2 ;;
    esac
    if [ $JOBS = 1 ]; then RJ=8 MJ=6; else RJ=$(min 8 $JOBS) MJ=$(min 6 $JOBS); fi
else
    mem=$(awk '/^MemAvailable:/ { print int($2 / 1024) }' /proc/meminfo)
    JOBS=$(min $(( $(nproc) / 2 )) $((mem / RUN_MB)))
    [ $JOBS -ge 1 ] || JOBS=1
    RJ=$(min 8 $JOBS) MJ=$(min 6 $JOBS)   # also when memory allows one run only
fi
SOCJ=$(( $(nproc) / JOBS )); [ $SOCJ -ge 1 ] || SOCJ=1

# the runs that fail today, and why
declare -A KNOWN=(
    [hm-fault-nocpl]="by design"      # SIM_FAULT=nocpl: the request is never completed
    [model-fault-nocpl]="by design"
)
# ... and what the log of each must show: another failure is not the known one
declare -A KNOWN_SIG=(
    [hm-fault-nocpl]="0xbad00002"     # the firmware's no-completion code
    [model-fault-nocpl]="TL.CPL-ALL"
)

report() {  # name, seconds, pass (0/1), what, result
    local n=$1 t=$2 ok=$3 what=$4 r=$5 st
    if [ -n "${KNOWN[$n]:-}" ]; then
        if [ $ok = 1 ]; then st="PASS, known ${KNOWN[$n]}: update KNOWN"; fails=$((fails + 1))
        elif ! grep -a -q -i -F "${KNOWN_SIG[$n]}" $LOG/$n.log; then
            st="FAIL, not as known ${KNOWN[$n]}: no \"${KNOWN_SIG[$n]}\""; fails=$((fails + 1))
        else st="known: ${KNOWN[$n]}"; fi
    elif [ $ok = 1 ]; then st="PASS"
    else st="FAIL"; fails=$((fails + 1)); fi
    printf '%-20s %5d s  %-46s %s  (%s)\n' "$n" "$t" "$what" "$st" "$r"
}

# ---- the runs: each writes its seconds, pass, what and result to <name>.res
result() { printf '%s\n' "$2" "$3" "$4" "$5" > $LOG/$1.res; }
# JOBS=1: here, as make alone; else in its own RUN_DIR, with the VIP built first
VIP=
rundir() { [ $JOBS = 1 ] || echo "RUN_DIR=$LOG/$1 VIP_DIR=$VIP"; }

run() {  # name, make variables
    local n=$1 t0=$SECONDS r ok=0
    shift
    make run $(rundir $n) "$@" > $LOG/$n.log 2>&1 && ok=1
    r=$(grep -a -m1 'MODEL ERRORS\|FIRMWARE RESULT\|RC MODEL RESULT\|time limit\|^Fatal:' $LOG/$n.log | sed 's/^.*===> *//')
    case "$r" in *"PASS"*) ;; *) ok=0 ;; esac
    result $n $((SECONDS - t0)) $ok "make $*" "${r:-no result}"
}

regress() {  # name, make variables: 100 seeds of the tester
    local n=$1 t0=$SECONDS r ok=0
    shift
    make regress RC=model SEEDS=100 REGRESS_JOBS=$RJ $(rundir $n) "$@" > $LOG/$n.log 2>&1
    r=$(grep -a 'seeds failed' $LOG/$n.log | tail -1)
    case "$r" in "0 of "*) ok=1;; esac
    result $n $((SECONDS - t0)) $ok "make regress RC=model SEEDS=100" \
        "${r:-no result}; $(grep -a 'rules checked in no seed' $LOG/$n.log | tail -1)"
}

mutants() {  # name: the checker against broken endpoints (openPCIE_BFM 4.build/mutants.py)
    local n=$1 t0=$SECONDS ok=0
    make mutants MUTANT_JOBS=$MJ ${VIP:+VIP_DIR=$VIP} > $LOG/$n.log 2>&1 && ok=1
    result $n $((SECONDS - t0)) $ok "make mutants" "$(grep -a 'mutants missed' $LOG/$n.log)"
}

muldiv() {  # name: eduBOS5's RV32M bench, every configuration PASS, none FAIL
    local n=$1 t0=$SECONDS ok=0 np nf
    bash ../2.rtl/0.common.opensource/src/CPU.eduBOS5/sim/run-muldiv.sh > $LOG/$n.log 2>&1 && ok=1
    np=$(grep -a -c '^PASS' $LOG/$n.log); nf=$(grep -a -c '^FAIL' $LOG/$n.log)
    [ "$nf" = 0 ] && [ "$np" -ge 12 ] || ok=0
    result $n $((SECONDS - t0)) $ok "run-muldiv.sh (eduBOS5 RV32M)" "$np PASS, $nf FAIL"
}

halt() {  # name: eduBOS5's halt, halted bench, at its fixed seed
    local n=$1 t0=$SECONDS ok=0
    bash ../2.rtl/0.common.opensource/src/CPU.eduBOS5/sim/run-halt.sh > $LOG/$n.log 2>&1 && ok=1
    result $n $((SECONDS - t0)) $ok "run-halt.sh (eduBOS5 halt, halted)" "$(grep -a '^run-halt:' $LOG/$n.log)"
}

soc() {  # name: the SOC alone (soc/tb_soc.sv, Verilator): the Tx batches, the
         # Rx ring filled past full, the request layer's split reads and discards
    local n=$1 t0=$SECONDS ok=0
    SOC_JOBS=$SOCJ bash soc/run-soc.sh all > $LOG/$n.log 2>&1 && ok=1
    result $n $((SECONDS - t0)) $ok "soc/run-soc.sh all (tx, rx, cpl)" "$(grep -a -c 'TEST PASSED' $LOG/$n.log) of 3 PASSED"
}

host_mem() {  # name: the host memory alone (host_mem/tb_host_mem.sv, Verilator):
              # MWr, MRd, CplD cuts, UR, the queue full, the CPU beside them
    local n=$1 t0=$SECONDS ok=0
    HM_JOBS=$SOCJ HM_BUILD=$LOG/$n.obj bash host_mem/run-host-mem.sh > $LOG/$n.log 2>&1 && ok=1
    result $n $((SECONDS - t0)) $ok "host_mem/run-host-mem.sh" "$(grep -a -m1 '^tb_host_mem: [0-9]* error' $LOG/$n.log)"
}

sim_match() {  # name, run, simulator: it prints the same ===> lines as XSIM (model)
    if diff -q <(grep -a '===>' $LOG/model.log) <(grep -a '===>' $LOG/$2.log) > /dev/null; then
        report $1 0 1 "XSIM = $3, RC=model" "the same ===> lines"
    else
        report $1 0 0 "XSIM = $3, RC=model" "diff the ===> lines of model.log and $2.log"
    fi
}

# ---- the list, in print order: name, slots it takes, function, its arguments
N=0
job() {  # name, slots, function, arguments
    name[N]=$1 slots[N]=$(min $2 $JOBS) cmd[N]=$(printf '%q ' "$3" "$1" "${@:4}")
    N=$((N + 1))
}
check() { name[N]=$1 slots[N]=0 cmd[N]=$2; N=$((N + 1)); }   # after the runs before it

# The hard macro + firmware (RC=hm, the default)
job hm                  1 run "$@"
job hm-gen1             1 run SIM_GEN=1 "$@"
job hm-speed            1 run SIM_SPEED_TEST=1 "$@"
job hm-x4               1 run SIM_LANES=4 "$@"
job hm-x4g2             1 run SIM_LANES=4 SIM_GEN=2 "$@"
job hm-switched         1 run VARIANT=switched "$@"
job hm-noburst          1 run PIO_BURST=0 "$@"
job hm-vproc            1 run CPU=vproc "$@"
job hm-iss              1 run CPU=iss "$@"
job hm-picorv32         1 run CORE=picorv32 "$@"
job hm-fault-crs        1 run SIM_FAULT=crs RUN_US=2000 "$@"
job hm-fault-late       1 run SIM_FAULT=late "$@"
job hm-fault-nocpl      1 run SIM_FAULT=nocpl RUN_US=3000 "$@"
job hm-fault-bme        1 run SIM_FAULT=bme "$@"
# openCologne-PCIE's endpoint RTL behind the hard macro (EP=ocp), from the
# checkout beside this one (or OCP_DIR)
if [ -f "${OCP_DIR:-$HERE/../../opencologne-pcie}/2.rtl/pcie_top.filelist" ]; then
    job hm-ocp          1 run EP=ocp "$@"
else
    echo "hm-ocp: not run, no openCologne-PCIE checkout in ${OCP_DIR:-$HERE/../../opencologne-pcie} (OCP_DIR)"
fi

# The Artix-7 RC model (RC=model)
job model               1 run RC=model "$@"
job model-janus         1 run RC=model SIM=janushdl "$@"
check sim-match           "sim_match sim-match model-janus JanusHDL"
job model-vlt           1 run RC=model SIM=verilator "$@"
check sim-match-vlt       "sim_match sim-match-vlt model-vlt Verilator"
job model-icarus        1 run RC=model SIM=icarus "$@"
check sim-match-icarus    "sim_match sim-match-icarus model-icarus Icarus"
job model-vlt-core      1 run RC=model SIM=verilator PHY=core "$@"
job model-icarus-core   1 run RC=model SIM=icarus PHY=core "$@"
job model-gen1          1 run RC=model SIM_GEN=1 RUN_US=8000 "$@"   # Gen1: the tester's list runs to about 4.6 ms
job model-speed         1 run RC=model SIM_SPEED_TEST=1 "$@"
job model-x4            1 run RC=model SIM_LANES=4 "$@"
job model-serial        1 run RC=model IFACE=serial "$@"
job model-phy-core      1 run RC=model PHY=core "$@"
job model-phy-hm        1 run RC=model PHY=hm "$@"
job model-literal       1 run RC=model A7RC=1 "$@"
job model-load          1 run RC=model MIX=1000 "$@"
job model-fault-crs     1 run RC=model SIM_FAULT=crs "$@"
job model-fault-late    1 run RC=model SIM_FAULT=late "$@"
job model-fault-nocpl   1 run RC=model SIM_FAULT=nocpl RUN_US=3000 "$@"

job regress             $RJ regress "$@"   # 100 seeds of the tester
job mutants             $MJ mutants
job muldiv              1 muldiv
job halt                1 halt
job soc                 1 soc
job host-mem            1 host_mem

# ---- run them in JOBS slots: JOBS=1 in the order above, else the most
# slot-seconds first (by the last run's times, in <name>.res), then the widest;
# whatever fits starts when a run ends. Print in the order above, each as soon
# as it and those before it have ended
order=()
for ((i = 0; i < N; i++)); do
    [ ${slots[i]} = 0 ] && continue
    [ $JOBS = 1 ] && { order+=($i); continue; }
    t=$(head -1 $LOG/${name[i]}.res 2>/dev/null)
    case "$t" in '' | *[!0-9]*) t=0 ;; esac
    order+=("$((t * slots[i])) ${slots[i]} $i")
done
[ $JOBS = 1 ] || order=($(printf '%s\n' "${order[@]}" | sort -s -k1,1rn -k2,2rn | awk '{ print $3 }'))

tree() {  # pid: it and all its descendants (mutants.py starts sessions of its own)
    ps -e -o pid=,ppid= | awk -v r=$1 '{ up[$1] = $2 } END { for (p in up) for (q = p; q > 1; q = up[q])
                                         if (q == r) { print p; break } }'
}
declare -A running=()   # pid -> index
reap() {  # the runs still going, on any way out (Ctrl-C, an error, set -u)
    local all=() p
    for p in "${!running[@]}"; do all+=($(tree $p)); done
    running=()
    [ ${#all[@]} = 0 ] || { kill -TERM "${all[@]}" 2>/dev/null; sleep 2; kill -KILL "${all[@]}" 2>/dev/null; }
}
stop() { trap '' INT TERM HUP; reap; echo "regression: stopped"; exit 130; }
trap stop INT TERM HUP
trap reap EXIT

if [ $JOBS != 1 ]; then
    echo "JOBS=$JOBS: each run in obj/regression/<name>/"
    make vip > $LOG/vip.log 2>&1 && VIP=$(tail -1 $LOG/vip.log) && [ -d "$VIP" ] ||
        { echo "regression: building the VIP failed, see $LOG/vip.log"; exit 1; }
fi
for ((i = 0; i < N; i++)); do rm -f $LOG/${name[i]}.res; done
ended=() started=() idle=$JOBS shown=0
while [ $shown -lt $N ]; do
    for i in "${order[@]}"; do
        [ -z "${started[i]:-}" ] && [ ${slots[i]} -le $idle ] || continue
        eval "${cmd[i]}" &
        running[$!]=$i started[i]=1
        idle=$((idle - slots[i]))
    done
    while [ $shown -lt $N ]; do
        if [ ${slots[shown]} = 0 ]; then
            ${cmd[shown]}
        elif [ -n "${ended[shown]:-}" ]; then
            if [ -f $LOG/${name[shown]}.res ]; then
                { read -r t; read -r ok; read -r what; read -r r; } < $LOG/${name[shown]}.res
                report ${name[shown]} "$t" "$ok" "$what" "$r"
            else
                report ${name[shown]} 0 0 "${name[shown]}" "no result, see $LOG/${name[shown]}.log"
            fi
        else
            break
        fi
        shown=$((shown + 1))
    done
    [ $shown -lt $N ] || break
    p=
    wait -n -p p
    [ -n "${p:-}" ] || { echo "regression: lost track of the runs"; exit 1; }
    i=${running[$p]}
    unset "running[$p]"
    ended[i]=1 idle=$((idle + slots[i]))
done

echo "regression: $fails unexpected"
[ $fails = 0 ]
