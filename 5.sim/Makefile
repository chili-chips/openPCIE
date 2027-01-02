###################################################################
# Makefile for virtual processor openpcie top level test bench
# code in Vivado xsim
#
# Copyright (C) 2025 Chili.CHIPS
#
###################################################################

# --------------------------------------------
# Command line modifiable variables
# --------------------------------------------

# What is always there is the endpoint model on node 1, plus the LTSSM helper
# it calls for link training. The root complex is the DUT (RC=hm), or the
# Artix-7 RC model on node 2 (RC=model, below). Node 0 is the SOC's CPU, and
# which model fills it is the CPU variable below.
USER_C           = ltssm.c
USRCODEDIR       = $(CURDIR)/usercode
PCIE_C           = VUserMain1.cpp $(if $(filter switched,$(VARIANT)),pcie_switch.cpp) $(if $(filter model,$(RC)),VUserMain2.cpp a7rc_check.cpp)
PCIECODEDIR      = $(CURDIR)/usercode
# The PCIE model, from openPCIE_BFM (the submodule vip/openPCIE_BFM): the
# Artix-7 RC model (3.sw/a7rc: VUserMain2.cpp, a7rc_check.cpp) and the LTSSM
# helper (3.sw/ltssm: ltssm.c)
BFM              = $(CURDIR)/vip/openPCIE_BFM
A7RC_DIR         = $(BFM)/3.sw/a7rc
LTSSM_DIR        = $(BFM)/3.sw/ltssm
OPTFLAG         ?= -O2 -g
VPROC_PLI        = $(if $(filter icarus,$(SIM)),VProc.vpi,VProc.so)
USRSIMOPTS      =
# PLUSARGS: run-time options for the test bench, e.g. BUS_TRACE_N=10 (no rebuild)
PLUSARGS         =
# BUILD (DEFAULT or ISS) follows CPU; not a command-line option
override BUILD   = DEFAULT

# --------------------------------------------
# The RC
# --------------------------------------------
# RC=hm (default): the RC_opensource DUT, with the PCIE_2_1 hard macro (tb.sv).
# RC=model: the Artix-7 RC model, pcieVHost on node 2 (openPCIE_BFM 3.sw/a7rc),
# against the same endpoint, without the RTL (tb_rc.sv), x1 or x4.
# IFACE (RC=model): pipe (default), the PIPE as in tb.sv; serial, the serial
# line, both sides upstream's PcieVhostSerial with 8b/10b and scrambling
# (tb_rc_serial.sv).
# PHY (RC=model IFACE=pipe): none (default), the two models meet at the PIPE;
# core, the RC model is the MAC of a PIPE (openPCIE_BFM pipe_mac_adapter.sv) above
# the PIPE PHY of the co-simulation (openPCIE_BFM pipe_phy_core.sv), whose link
# partner is the endpoint; hm, the same in the hard macro's socket: pcie_top
# with models/pcie_core.RC-model.sv, clk_rst_gen and the phy_top of tb.sv
# (tb_socket.sv, no SOC).
# A7RC (RC=model): 0 (default), the tester: the lab RC's sequence, then what
# its firmware never sends but the spec allows (8 writes and 8 reads to BAR0
# back to back, checked); 1, literal: only what the lab RC sends. Both match
# the hard macro up to the firmware's result.
# SEED (RC=model): the seed of the tester's random stimulus (default 1); read
# at run time (A7RC_SEED), so a new seed needs no rebuild. make regress
# SEEDS=N runs seeds 1 to N, REGRESS_JOBS at a time, each in obj/regress/<seed>/
# with the packet display off (REGRESS_QUIET=0: as hex/ContDisps.hex), a time
# limit of REGRESS_S seconds, and again (up to REGRESS_TRIES times) when it
# hits the limit with no result (openPCIE_BFM 4.build/regress.sh).
# MIX (RC=model): the tester's random mix, N writes and reads (default 64),
# read at run time (A7RC_MIX): sustained load, as a hardware BAR test
RC                ?= hm
ifdef RC_LINE
  $(error RC_LINE is now IFACE=pipe|serial)
endif
IFACE             ?= pipe
A7RC              ?= 0
SEED              ?= 1
MIX               ?= 64
export A7RC_MIX    = $(MIX)
BURST             ?= 64
export A7RC_BURST  = $(BURST)
BURST_ROUNDS      ?= 1
export A7RC_BURST_ROUNDS = $(BURST_ROUNDS)
ACK               ?=
START_US          ?=
export A7RC_START_US = $(START_US)
export A7RC_ACK_TICKS = $(ACK)
SEEDS             ?= 10
REGRESS_S         ?= 900
REGRESS_TRIES     ?= 3
REGRESS_JOBS      ?= 1
REGRESS_QUIET     ?= 1
REGRESS_DUMP      ?= none
# make mutants: the checker against broken endpoints, MUTANT_JOBS at a time,
# each in obj/mutants/<name>/; each must fail the rule it breaks (openPCIE_BFM
# 4.build/mutants.py: 8 PL, 5 DL, 1 TL and 1 FC mutant of the endpoint model;
# pl-idle-to is n/a here: it needs make IDLE_TO, which this Makefile does not pass)
MUTANT_JOBS       ?= 3
# make wavecrux RC=model SEED=N: that seed again with its waveform (DUMP_VCD, then
# the FST), opened in WaveCrux at the checker's first violation (openPCIE_BFM 4.build/wavecrux.py;
# WaveCrux runs with --wcp-port 54321). WCX_OPEN=0: the dump only.
# REGRESS_DUMP=fail: after make regress, every failing seed dumped that way
WCX_OPEN          ?= 1
# the endpoint's view: its PIPE (or 10-bit symbols on the serial line) and TLPs
WCX_EP             = $(if $(filter hm,$(PHY)),tb.u_pcie.u_phy_top.u_pcie_ep,tb.u_ep)
WCX_SIGNALS        = $(if $(filter serial,$(IFACE)),$(addprefix $(WCX_EP).pvh.,LinkIn0 LinkOut0 ElecIdleOut \
                     TlpRxValid TlpRxData TlpTxValid TlpTxData),$(addprefix $(WCX_EP).,pipe_dn_data pipe_dn_datak \
                     pipe_up_data pipe_up_datak tlp_dn_valid tlp_dn_data tlp_up_valid tlp_up_data))
ifneq ($(filter mutants,$(MAKECMDGOALS)),)
  ifneq ($(or $(PHY),none),none)  # PHY gets its default (none) further down
    $(error make mutants runs the PIPE without a PHY: leave PHY out)
  endif
endif
ifneq ($(filter regress,$(MAKECMDGOALS)),)
  ifneq ($(RC),model)
    $(error make regress needs RC=model)
  endif
endif
ifeq ($(filter hm model,$(RC)),)
  $(error RC must be hm or model (got "$(RC)"))
endif
ifeq ($(filter 0 1,$(A7RC)),)
  $(error A7RC must be 0 or 1 (got "$(A7RC)"))
endif
ifeq ($(A7RC)$(RC),1hm)
  $(error A7RC=1 needs RC=model)
endif

# --------------------------------------------
# Link: width and rate
# --------------------------------------------
# SIM_LANES: 1 (default) or 4.
# SIM_GEN: 2 lets both sides advertise Gen2, and the RC changes the link to
# Gen2 after L0; 1 pins the RC to Gen1 (SIM_GEN1_ONLY) and the endpoint model
# advertises Gen1. The default follows the bitstreams: Gen2 at x1, Gen1 at x4.
# It goes to link_pkg.sv as PCIE_GEN (xvlog.defines), which sets the user clock.
# SIM_RC_GEN (RC=model): the rates the RC model advertises, 1 or 2 (default
# SIM_GEN); SIM_RC_GEN=1 SIM_GEN=2 is a Gen1 RC and a Gen2 endpoint.
# SIM_SPEED_TEST=1 (SIM_GEN=2): the endpoint then changes the link down to
# Gen1 and back up (a Gen1 RC keeps it at Gen1).
# SIM_FAULT: the endpoint misbehaves, for the RC firmware's error paths:
# crs, nocpl, late, linkdown or bme (usercode/VUserMain1.cpp). bme (RC=hm):
# the endpoint reads the RC, whose Bus Master Enable is clear; the run
# fails unless the hard macro answers with its own UR Completion.
SIM_LANES         ?= 1
PHY               ?= none
SIM_GEN           ?= $(if $(filter 4,$(SIM_LANES)),1,2)
SIM_RC_GEN        ?= $(SIM_GEN)
# SIM_POLARITY=1 (RC=model IFACE=serial): both lines with D+ and D- swapped;
# each receiver must invert its lane in Polling (4.2.4.4)
SIM_POLARITY      ?= 0
# SIM_LANE_REVERSE=1 (x4): the lanes wired reversed, lane l to lane 3-l, both
# ways (4.2.4.9.1); SIM_LANE_REV: the port that may reverse its lanes, none, ep,
# rc (RC=model) or both
SIM_LANE_REVERSE  ?= 0
SIM_LANE_REV      ?= ep
SIM_SPEED_TEST    ?= 0
SIM_FAULT         ?= none
# HM_PROBE=1 (VARIANT=direct, x1): the endpoint measures the Data Link behaviour
# of the hard macro (RC=hm) or of the RC model (RC=model) under faults
# (usercode/hm_probe.h); RC=hm: on more firmware traffic (3.sw: -DHM_PROBE)
HM_PROBE          ?= 0
ifeq ($(filter 1 2,$(SIM_GEN)),)
  $(error SIM_GEN must be 1 or 2 (got "$(SIM_GEN)"))
endif
ifeq ($(filter 1 2,$(SIM_RC_GEN)),)
  $(error SIM_RC_GEN must be 1 or 2 (got "$(SIM_RC_GEN)"))
endif
ifneq ($(SIM_RC_GEN),$(SIM_GEN))
  ifneq ($(RC),model)
    $(error SIM_RC_GEN needs RC=model: the hard macro advertises SIM_GEN)
  endif
endif
ifeq ($(filter 0 1,$(SIM_POLARITY)),)
  $(error SIM_POLARITY must be 0 or 1 (got "$(SIM_POLARITY)"))
endif
ifeq ($(SIM_POLARITY)$(IFACE),1pipe)
  $(error SIM_POLARITY=1 needs IFACE=serial: on a PIPE the PHY inverts)
endif
ifeq ($(filter 0 1,$(SIM_LANE_REVERSE)),)
  $(error SIM_LANE_REVERSE must be 0 or 1 (got "$(SIM_LANE_REVERSE)"))
endif
ifeq ($(SIM_LANE_REVERSE)$(SIM_LANES),11)
  $(error SIM_LANE_REVERSE=1 needs SIM_LANES=4)
endif
ifeq ($(filter none ep rc both,$(SIM_LANE_REV)),)
  $(error SIM_LANE_REV must be none, ep, rc or both (got "$(SIM_LANE_REV)"))
endif
ifneq ($(filter rc both,$(SIM_LANE_REV)),)
  ifneq ($(RC),model)
    $(error SIM_LANE_REV=$(SIM_LANE_REV) needs RC=model: the hard macro does not reverse its lanes)
  endif
  ifeq ($(A7RC),1)
    $(error SIM_LANE_REV=$(SIM_LANE_REV) needs the tester: A7RC=1 does not reverse its lanes, as the hard macro)
  endif
endif
ifeq ($(SIM_LANE_REVERSE)$(SIM_LANE_REV),1none)
  $(error SIM_LANE_REVERSE=1 SIM_LANE_REV=none never trains: no port reverses its lanes)
endif
ifeq ($(filter 0 1,$(SIM_SPEED_TEST)),)
  $(error SIM_SPEED_TEST must be 0 or 1 (got "$(SIM_SPEED_TEST)"))
endif
ifeq ($(filter none crs nocpl late linkdown bme,$(SIM_FAULT)),)
  $(error SIM_FAULT must be none, crs, nocpl, late, linkdown or bme (got "$(SIM_FAULT)"))
endif
ifeq ($(SIM_SPEED_TEST)$(filter none,$(SIM_FAULT)),1)
  $(error SIM_SPEED_TEST=1 and SIM_FAULT go one at a time)
endif
ifeq ($(SIM_SPEED_TEST)$(SIM_GEN),11)
  $(error SIM_SPEED_TEST=1 needs SIM_GEN=2: the endpoint waits for a Gen2 link)
endif
ifeq ($(filter pipe serial,$(IFACE)),)
  $(error IFACE must be pipe or serial (got "$(IFACE)"))
endif
ifeq ($(filter none core hm,$(PHY)),)
  $(error PHY must be none, core or hm (got "$(PHY)"))
endif
ifneq ($(filter core hm,$(PHY)),)
  ifneq ($(RC)$(IFACE)$(SIM_LANE_REVERSE),modelpipe0)
    $(error PHY=$(PHY) needs RC=model IFACE=pipe, no SIM_LANE_REVERSE)
  endif
endif
ifeq ($(IFACE)$(RC),serialhm)
  $(error IFACE=serial needs RC=model)
endif
ifeq ($(RC)$(SIM_FAULT),modelbme)
  $(error SIM_FAULT=bme tests the hard macro's UR: RC=hm only)
endif
ifeq ($(RC)$(SIM_FAULT),modellinkdown)
  $(error SIM_FAULT=linkdown with RC=model: not modelled, the model would retrain forever)
endif
ifeq ($(RC),model)
  ifneq ($(or $(VARIANT),direct),direct)
    $(error RC=model is VARIANT=direct for now)
  endif
endif

# --------------------------------------------
# Simulator
# --------------------------------------------
# SIM: xsim (default); for make, make run and make regress with RC=model,
# PHY=none or core, also:
#   janushdl   JanusHDL (jhdl 0.31 or later; free, closed source); compiles the
#              sources at each run, loads VProc.so as a DPI-C library
#   verilator  Verilator 5 (--timing): one executable, the models linked in
#              (DPI-C), obj/vlt/Vtb
#   icarus     Icarus Verilog 14: obj/tb.vvp, the models over VPI (VProc.vpi)
# RC=hm and PHY=hm need the hard macro's secureip model, which only XSIM can
# decrypt.
# No `timescale in the HDL: the simulator command line gives it (xelab and jhdl
# --timescale, verilator --timescale, iverilog +timescale+), 1ns/10ps as in
# openPCIE_BFM, openSERDES_BFM and openCologne-PCIE
TIMESCALE         = 1ns/10ps
SIM               ?= xsim
ifeq ($(filter xsim janushdl verilator icarus,$(SIM)),)
  $(error SIM must be xsim, janushdl, verilator or icarus (got "$(SIM)"))
endif
ifneq ($(SIM),xsim)
  ifeq ($(filter modelnone modelcore,$(RC)$(PHY)),)
    $(error SIM=$(SIM) needs RC=model, PHY=none or core)
  endif
  ifneq ($(filter sim rungui gui wavecrux mutants,$(MAKECMDGOALS)),)
    $(error SIM=$(SIM) has make, make run and make regress only)
  endif
endif

# --------------------------------------------
# CPU model for the SOC (VProc node 0)
# --------------------------------------------
#   rtl   the real RTL core (CORE below), executing the compiled firmware.hex
#         out of the SOC's instruction RAM. This is the configuration that goes
#         into the bitstream, so it is both the default and the reference.
#   vproc VProc running the 3.sw firmware itself, compiled for the host
#         (usercode/VUserMain0.cpp calls its main). It drives the very same
#         CSR bus. No RISC-V involved at all.
#   iss   VProc running Simon's rv32 instruction set simulator on the real
#         firmware.elf -- real RISC-V instructions, interpreted rather than
#         executed by RTL.
#
# The DUT is identical in all three; only the module plugged into the CPU
# socket of soc_top.sv changes. See models/soc_cpu.VPROC.native.sv.
CPU             ?= rtl

# The RISC-V core: edubos5 (2-state), edubos5_3stg or picorv32. The default
# follows the bitstreams: edubos5_3stg at x4 Gen2, edubos5 otherwise.
# CPU=rtl builds that core; CPU=iss uses its timing model (-V in vusermain.cfg).
CORE_DEF         = $(if $(and $(filter 4,$(SIM_LANES)),$(filter 2,$(SIM_GEN))),edubos5_3stg,edubos5)
CORE            ?= $(CORE_DEF)
ifeq ("$(CORE)", "edubos5")
  ISS_CORE       = EDUBOS5STG2
else ifeq ("$(CORE)", "edubos5_3stg")
  ISS_CORE       = EDUBOS5STG3
  CORE_DEFINE    = --define SOC_EDUBOS5_3STG
else ifeq ("$(CORE)", "picorv32")
  ISS_CORE       = PICORV32
  CORE_DEFINE    = --define SOC_CPU_PICORV32
else
  $(error CORE must be one of: edubos5, edubos5_3stg, picorv32  (got "$(CORE)"))
endif

ifeq ("$(CPU)", "vproc")
  USER_C        += VUserMain0.cpp
  FW_HOST_OBJS   = $(VOBJDIR)/fw_pcie.o $(VOBJDIR)/fw_main.o
  CPUDEFINE      = --define SOC_CPU_VPROC
else ifeq ("$(CPU)", "iss")
  override BUILD = ISS
  CPUDEFINE      = --define SOC_CPU_VPROC
else ifeq ("$(CPU)", "rtl")
  CPUDEFINE      = $(CORE_DEFINE)
else
  $(error CPU must be one of: rtl, vproc, iss  (got "$(CPU)"))
endif

# COUNTERS=1 (default): the CPU has its cycle counter, and the firmware times
# its waits with it (rdcycle); 0: neither (SOC_NO_COUNTERS), the waits count
# loops. Both come from this one switch, so they always match
COUNTERS        ?= 1
ifeq ($(filter 0 1,$(COUNTERS)),)
  $(error COUNTERS must be 0 or 1 (got "$(COUNTERS)"))
endif
ifeq ($(COUNTERS),0)
  CPUDEFINE     += --define SOC_NO_COUNTERS
endif

# MUL=1 (default): RV32M in the CPU and an rv32im firmware; 0: RV32I only
# (SOC_NO_MUL)
MUL             ?= 1
ifeq ($(filter 0 1,$(MUL)),)
  $(error MUL must be 0 or 1 (got "$(MUL)"))
endif
ifeq ($(MUL),0)
  CPUDEFINE     += --define SOC_NO_MUL
endif

# PIO_BURST=1 (default here; the board build is PIO_BURST=0): the firmware's
# self-test also sends a 32-DW Memory Write and reads it back in one Memory
# Read (PIO_BURST, 3.sw/common/pcie.c). pcieVHost's endpoint takes bursts;
# the board's, the AMD PIO example, does not
PIO_BURST       ?= 1
ifeq ($(filter 0 1,$(PIO_BURST)),)
  $(error PIO_BURST must be 0 or 1 (got "$(PIO_BURST)"))
endif

# DUMP_SOC_CPU (the CPU in WaveCrux, tb.sv) and SOC_IPC (the IPC count, tb.sv)
# need the core's RVFI outputs
ifneq ($(findstring DUMP_SOC_CPU,$(USRSIMOPTS))$(findstring SOC_IPC,$(USRSIMOPTS)),)
  CPUDEFINE     += --define RISCV_FORMAL
endif

# --------------------------------------------
# Global exported environment variables
# --------------------------------------------

HW_SRC          := $(CURDIR)/../2.rtl
BLD_DIR         := $(CURDIR)/../4.build
SIM_DIR         := $(CURDIR)/../5.sim
TB_NAME         := tb

export BLD_DIR HW_SRC SIM_DIR TB_NAME

# RUN_DIR: where a build runs (default here): obj/ with the user code and the
# firmware, VProc.so, the xsim snapshot, the .cfg files and the logs. Runs in
# different RUN_DIRs can go side by side (run-regression.sh JOBS); they share
# the VIP (VIP_DIR) here. Only from the command line: one in the environment
# is ignored, so a plain make stays here.
ifneq ($(filter environment%,$(origin RUN_DIR)),)
  RUN_DIR       :=
endif
override RUN_DIR := $(abspath $(or $(strip $(RUN_DIR)),$(CURDIR)))
ifeq ($(filter-out /,$(RUN_DIR)),)
  $(error RUN_DIR must be a folder below /, not "$(RUN_DIR)")
endif

# --------------------------------------------
# VProc C/C++ variables
# --------------------------------------------

# VProc, pcieVHost and mem_model: libraries, C headers and HDL, built from
# openPCIE_BFM's upstream copies with its two patches (pcievhost-speed for the
# RC model, vproc-coroutine) into VIP_DIR (lib/, include/, hdl/). Built once,
# then reused until a source changes; from VIP_BUILD=obj/vip (a build-vip.sh
# with one folder per VIP version puts them in obj/vip.d), so each make mutants
# copy has its own. VIP_DIR on the command line: that VIP as it is, unchecked (runs side
# by side, after make vip, so none rebuilds it under the others).
ifeq ($(wildcard $(BFM)/4.build/build-vip.sh),)
  $(error no vip/openPCIE_BFM: clone with --recurse-submodules, or run git submodule update --init)
endif
VIP_ENV          = VIP_PATCH=$(BFM)/1.upstream/patches/pcievhost-speed.patch \
                   VPROC_PATCH=$(BFM)/1.upstream/patches/vproc-coroutine.patch \
                   VIP_BUILD=$(CURDIR)/obj/vip
ifeq ($(filter clean help,$(MAKECMDGOALS))$(filter command%,$(origin VIP_DIR)),)
  VIP_DIR       := $(shell $(VIP_ENV) bash $(BFM)/4.build/build-vip.sh)
  ifeq ($(VIP_DIR),)
    $(error building the VIP failed: $(VIP_ENV) bash $(BFM)/4.build/build-vip.sh)
  endif
endif

# --------------------------------------------
# RV32 ISS variables
# --------------------------------------------
#
# If BUILD is ISS, then override user source code list and directory
# and define extra flags
#
ifeq ("$(BUILD)", "ISS")
  USER_C         += VUserMain0.cpp mem_vproc_api.cpp uart.cpp rv32_cache.cpp vuserutils.cpp
  USRCODEDIR     = $(CURDIR)/models/rv32/usercode

  RV32DIR        = $(CURDIR)/models/rv32
  RV32SRC        = $(RV32DIR)/src
  RV32INCLOPTS   = -I$(RV32SRC)
  # the ISS library is built in RUN_DIR from the rv32 sources (upstream iss/src)
  RV32OBJDIR     = $(RUN_DIR)/obj/rv32
  RV32LIB        = $(RV32OBJDIR)/librv32.a
  RV32LDOPTS     = $(RV32LIB)
  RV32_CPP       = rv32i_cpu_elf rv32_cpu_gdb rv32i_cpu rv32csr_cpu rv32m_cpu rv32a_cpu \
                   rv32f_cpu rv32d_cpu rv32c_cpu rv32zba_cpu rv32zbb_cpu rv32zbs_cpu rv32zbc_cpu
  RV32OBJS       = $(addprefix $(RV32OBJDIR)/, $(RV32_CPP:=.o))
  # options come from iss.cfg: vusermain.cfg with CORE's timing model
  # COUNTERS=1: the core reads its counters, and MUL=1 has RV32M, so the ISS's
  # RV32I filter lets them through
  ISS_DEFS       = -DCFGFILENAME=\"iss.cfg\" $(if $(filter 1,$(COUNTERS)),-DCORE_COUNTERS) $(if $(filter 1,$(MUL)),-DCORE_MUL)
  RUN_CFG        = iss.cfg
endif

# --------------------------------------------
# VProc user code build variables
# --------------------------------------------

# Compiler executables and standard flags
CC               = $(HOST_CC)
C++              = $(HOST_CXX)
CPPSTD           = -std=c++20
ARCHFLAG         = -m64 

# C/C++ include paths for VProc, memory model and user code
# $(BLD_DIR)/csr_build carries csr_regs.h, the firmware's register accessors
# (VProc bus cycles with CPU=vproc), and generated-files/ the PeakRDL
# register layout they use (csr.h, csr_top.h).
INCLPATHS        = -I$(USRCODEDIR) -I$(PCIECODEDIR) -I$(A7RC_DIR) -I$(VIP_DIR)/include -I$(LTSSM_DIR) -I$(BLD_DIR)/csr_build -I$(BLD_DIR)/csr_build/generated-files $(RV32INCLOPTS)
# The C side of VProc: DPI-C (VPROC_SV), or VPI on Icarus (ICARUS, with
# Icarus's vpi_user.h)
IVERILOG        ?= iverilog
ifeq ($(SIM),icarus)
  ICA_INC        = $(dir $(shell command -v $(IVERILOG)))../include/iverilog
  ICA_LIB        = $(dir $(shell command -v $(IVERILOG)))../lib
  API_DEFS       = -DICARUS -I$(ICA_INC)
else
  API_DEFS       = -DVPROC_SV
endif
DEFS             = $(API_DEFS) -DVPROC -DEXCLUDE_LTSSM $(ISS_DEFS) \
                   $(if $(filter switched,$(VARIANT)),-DSIM_SWITCHED) \
                   -DEP_GEN=$(SIM_GEN) -DRC_GEN=$(SIM_RC_GEN) $(if $(filter 1,$(SIM_SPEED_TEST)),-DSPEED_TEST) \
                   $(if $(filter-out none,$(SIM_FAULT)),-DSIM_FAULT_$(shell echo $(SIM_FAULT) | tr a-z A-Z)) \
                   $(if $(filter serial,$(IFACE)),-DSIM_SERIAL) -DA7RC_LITERAL=$(A7RC) \
                   $(if $(filter 1,$(HM_PROBE)),-DHM_PROBE) $(if $(filter 1,$(PIO_BURST)),-DPIO_BURST) \
                   -DLANE_REV_EP=$(if $(filter ep both,$(SIM_LANE_REV)),1,0) -DLANE_REV_RC=$(if $(filter rc both,$(SIM_LANE_REV)),1,0)

VOBJDIR          = $(RUN_DIR)/obj

# Separate C and C++ source files
USER_CPP_BASE    = $(notdir $(filter %cpp, $(USER_C) $(PCIE_C)))
USER_C_BASE      = $(notdir $(filter %c,   $(USER_C) $(PCIE_C)))

# Create list of object files (excluding any veriuser object)
VOBJS            = $(addprefix $(VOBJDIR)/,                   \
                    $(USER_C_BASE:%.c=%.o)                    \
                    $(USER_CPP_BASE:%.cpp=%.o))               \
                   $(FW_HOST_OBJS)

USERLIB          = $(RUN_DIR)/libuser.a
# VProc.so in RUN_DIR, where xelab and xsim look for VPROC_PLI (VProc.vpi
# for vvp)
VPROC_SO         = $(RUN_DIR)/$(VPROC_PLI)

# The VIP's libraries: VPI ones for Icarus, linked whole (they carry its
# start-up table), with Icarus's libvpi
ifeq ($(SIM),icarus)
  COSIMLDOPT     = -Wl,-whole-archive -lpcieica -lcosimica -Wl,-no-whole-archive -L$(ICA_LIB) -lvpi -ldl
  PCIELDOPT      =
else
  COSIMLDOPT     = -lcosimlnx
  PCIELDOPT      = -lpcielnx
endif

# xsim loads Vivado's own, older libstdc++ first; link ours in statically so
# VProc.so does not depend on which one is loaded
FLAGSOS          = -shared -lpthread -lrt -rdynamic -static-libstdc++ -static-libgcc

# Flags for compiling/linking shared object
CFLAGS_SO        = $(ARCHFLAG)                         \
                   $(FLAGSOS) -lpthread                \
                   -Wl,-whole-archive                  \
                   -L$(RUN_DIR)      -luser            \
                   -Wl,-no-whole-archive               \
                   -L$(VIP_DIR)/lib  $(COSIMLDOPT)     \
                   $(PCIELDOPT)                        \
                   $(RV32LDOPTS)                       \
                   -o $(VPROC_SO)

# --------------------------------------------
# Simulation variables
# --------------------------------------------


WORKDIR          = work

# Tool binaries. ../4.build/set-env.sh finds them and sets these from the
# environment (source it first); anything left unset falls back to the bare
# name on PATH. HOST_CC/HOST_CXX build the VProc and pcievhost C/C++ code.
HOST_CC         ?= gcc
HOST_CXX        ?= g++
HOST_AR         ?= ar

# Xilinx simulation libraries. The design instantiates PCIE_2_1 (secureip),
# plus MMCME2_ADV, BUFG, BUFGCTRL and IBUFDS_GTE2 (unisims). glbl carries the
# GSR/GTS nets those models expect, so it is elaborated as a second top.
# Time limit of a run, in us. A run ends 10 us after the firmware reports its
# result; the limit only stops one that never does. Firmware built without
# SIM=1 opens with wait_cycles(100000), tens of milliseconds of simulated time
# (about 37 ms on eduBOS5, more on picorv32), so it needs more:
#   make run RUN_US=40000
# 4000: the RC model's tester (RC=model) ends at about 1.9 ms since its
# CPU access rates and Messages() stage (openPCIE_BFM e74bf2c)
RUN_US          ?= 4000

# PIO throughput ceilings, in CPU cycles: 1-DW writes, the batch, the burst
# write, 1-DW reads, the burst read (the run of 2026-11-27 plus 10%). tb.sv
# fails a run above one. They hold only for the reference run (xsim, x1 Gen2,
# CPU=rtl, CORE=edubos5, RC=hm, direct, no FW_OPT, SIM_SPEED_TEST or fault):
# elsewhere 0, and tb.sv checks nothing
PERF_REF         = $(and $(filter xsim,$(SIM)),$(filter rtl,$(CPU)),$(filter edubos5,$(CORE)),$(filter 1,$(SIM_LANES)),$(filter 2,$(SIM_GEN)),$(filter hm,$(RC)),$(filter pcievhost,$(EP)),$(filter direct,$(VARIANT)),$(filter 1,$(MUL)),$(filter 0,$(HM_PROBE)),$(filter none,$(SIM_FAULT)),$(filter 0,$(SIM_SPEED_TEST)),$(if $(FW_OPT),,1))
PERF_MAX        ?= $(if $(PERF_REF),2290 2277 651 10956 1443,0 0 0 0 0)

XILINX_VIVADO   ?= /tools/Xilinx/2026.2/Vivado
GLBL             = $(XILINX_VIVADO)/data/verilog/src/glbl.v
XILLIBS          = -L unisims_ver -L unimacro_ver -L secureip

# The firmware is built here, on every build, with the short co-simulation
# start-up delay (SIM=1), into RUN_DIR/obj/fw -- not into 4.build/sw_build,
# whose firmware.hex stays the board build. VARIANT=switched builds the
# RC-switched firmware, and puts a switch with endpoints behind the link partner
# (usercode/pcie_switch.cpp). soc_top.sv reads firmware.hex with a bare
# name, so a copy sits in RUN_DIR; the ISS (CPU=iss) runs obj/fw/firmware.elf
# there.
VARIANT         ?= direct
ifeq ($(filter direct switched,$(VARIANT)),)
  $(error VARIANT must be direct or switched (got "$(VARIANT)"))
endif
ifeq ($(VARIANT)$(SIM_LANES),switched4)
  $(error VARIANT=switched is x1 only, as the board)
endif
# pcie_switch.cpp answers every request there, so the endpoint's config-space faults cannot act
ifeq ($(VARIANT)$(if $(filter crs nocpl linkdown bme,$(SIM_FAULT)),1),switched1)
  $(error SIM_FAULT=$(SIM_FAULT) needs VARIANT=direct: the switch model answers the requests it acts on)
endif
ifeq ($(HM_PROBE),1)
  ifneq ($(filter hm model,$(RC))$(VARIANT)$(SIM_FAULT)$(SIM_LANES)$(SIM_SPEED_TEST),$(RC)directnone10)
    $(error HM_PROBE=1 measures the RC (RC=hm or RC=model): VARIANT=direct, x1, no SIM_FAULT, no SIM_SPEED_TEST)
  endif
endif

# EP (RC=hm): pcievhost (default), the pcieVHost endpoint (models/phy_top.EP-PIPE-BFM.sv);
# ocp, openCologne-PCIE's endpoint RTL from OCP_DIR (models/phy_top.EP-oCP.sv,
# models/ocp_ep.sv), its sources (its lists, rendered by its filelist.sh:
# openPCIE_BFM's bfm.filelist, 2.rtl/pcie_top.filelist, 5.sim/ep_rtl.f) and
# the GateMate cell models (OCP_CELLS) compiled into the library ocp; its
# firmware OCP_FW.
# x1, direct, xsim. It is Gen1: the hard macro must not change the rate
EP               ?= pcievhost
# OCP_DIR: by default a checkout beside this one
OCP_DIR          ?= $(abspath $(CURDIR)/../../opencologne-pcie)
OCP_FW           ?= $(OCP_DIR)/4.build/sw_build/firmware.hex
OCP_CELLS        ?= $(shell yosys-config --datdir 2>/dev/null)/gatemate/cells_sim.v
ifeq ($(filter pcievhost ocp,$(EP)),)
  $(error EP must be pcievhost or ocp (got "$(EP)"))
endif
ifeq ($(EP),ocp)
  ifeq ($(wildcard $(OCP_DIR)/2.rtl/pcie_top.filelist),)
    $(error EP=ocp needs an openCologne-PCIE checkout in OCP_DIR (got "$(OCP_DIR)"))
  endif
  ifneq ($(RC)$(SIM)$(SIM_LANES)$(VARIANT)$(HM_PROBE)$(SIM_FAULT)$(SIM_SPEED_TEST),hmxsim1direct0none0)
    $(error EP=ocp needs RC=hm, SIM=xsim, SIM_LANES=1, VARIANT=direct, no HM_PROBE, SIM_FAULT or SIM_SPEED_TEST)
  endif
endif
OCP_F            = $(VOBJDIR)/ocp.f
OCP_BUILD        = { echo $(OCP_CELLS); bash $(OCP_DIR)/4.build/hw_build/filelist.sh $(OCP_DIR)/5.sim/vip/openPCIE_BFM/2.rtl/bfm.filelist \
                     $(OCP_DIR)/2.rtl/pcie_top.filelist $(OCP_DIR)/5.sim/ep_rtl.f; \
                     echo $(OCP_DIR)/5.sim/models/ep_sva.sv; echo $(CURDIR)/models/ocp_ep.sv; } > $(OCP_F) && \
                   cp -f $(OCP_FW) $(RUN_DIR)/ocp_firmware.hex && cd $(RUN_DIR) && $(XVLOG) --sv --work ocp -f $(OCP_F)
FW_DIR           = $(VOBJDIR)/fw

# Flags for xsim
# SIM_FAST_TRAIN turns on the hard macro's shortened LTSSM training timers.
# It is a simulation-only parameter of PCIE_2_1 -- see pcie_core.sv.
# PCIE_LANES and PCIE_GEN go to xvlog through an options file (xvlog.defines); at 4
# lanes also PIPE_X4, which dumps the four-lane PIPE page (tb.sv).
TB_BENCH           = $(if $(filter model,$(RC)),$(if $(filter serial,$(IFACE)),tb_rc_serial,$(if $(filter hm,$(PHY)),tb_socket,tb_rc)),tb)
ANALYSEFLAGS       = -i $(VIP_DIR)/hdl/headers -i $(VIP_DIR)/hdl --define VPROC_SV --define VPROC_BYTE_ENABLE --define SIM_FAST_TRAIN $(if $(filter 1,$(SIM_GEN)),--define SIM_GEN1_ONLY) $(if $(filter 1,$(SIM_POLARITY)),--define SIM_POLARITY) $(if $(filter 1,$(SIM_LANE_REVERSE)),--define SIM_LANE_REVERSE) --define SIM_PIPE_CODING $(if $(filter core,$(PHY)),--define SIM_PIPE_PHY)$(if $(filter hm,$(PHY)), --define NO_LTSSM_TRACE) -f xvlog.defines $(CPUDEFINE) $(USRSIMOPTS) --prj $(VOBJDIR)/$(TB_BENCH).prj
# The sources: SRC_F, obj/<bench>.f, one absolute path a line, rendered by
# ../4.build/hw_build.openXC7/filelist.sh from openPCIE_BFM's models
# (vip/openPCIE_BFM/2.rtl/bfm.filelist, its package first), the VIP's HDL
# ($(VIP_DIR)/vip.filelist, written by build-vip.sh), then the bench's list
# (TB_BENCH.filelist: tb, tb_rc, tb_rc_serial or tb_socket), which takes the
# design's lists from ../2.rtl. RC=hm adds the endpoint in phy_top's place,
# ep_pcievhost.filelist or ep_ocp.filelist (EP). Every simulator reads SRC_F:
# xsim as obj/<bench>.prj ("sv work" before each line), JanusHDL and
# Verilator with -f, Icarus with -c
FILELIST           = bash $(BLD_DIR)/hw_build.openXC7/filelist.sh
BENCH_LISTS        = $(BFM)/2.rtl/bfm.filelist $(VIP_DIR)/vip.filelist $(CURDIR)/$(TB_BENCH).filelist \
                     $(if $(filter tb,$(TB_BENCH)),$(CURDIR)/ep_$(EP).filelist)
SRC_F              = $(VOBJDIR)/$(TB_BENCH).f
# EP=ocp: -L work before -L ocp, so each instance takes the module of its own library
ELABFLAGS          = -sv_lib $(VPROC_PLI) --timescale $(TIMESCALE) --debug typical $(XILLIBS) $(if $(filter ocp,$(EP)),-L work -L ocp) $(TB_NAME) glbl
# The snapshot xelab produces when two tops are elaborated is named
# "<top>#glbl". The hash has to be escaped or make treats the rest as a comment.
SIMFLAGS           = work.$(TB_NAME)\#work.glbl $(addprefix -testplusarg ,$(PLUSARGS))

XVLOG           ?= xvlog
XELAB           ?= xelab
SIMEXE          ?= xsim

# JanusHDL, Verilator and Icarus: the defines of ANALYSEFLAGS and xvlog.defines
SIM_DEFS        = $(filter-out --define -i $(VIP_DIR)/hdl/headers $(VIP_DIR)/hdl -f xvlog.defines --prj $(VOBJDIR)/$(TB_BENCH).prj,$(ANALYSEFLAGS)) \
                   PCIE_LANES=$(SIM_LANES) PCIE_GEN=$(SIM_GEN) $(if $(filter 4,$(SIM_LANES)),PIPE_X4)

# JanusHDL. --xprop merge: an if or a case on X runs every branch and merges
# the results, and the run lists where that happened. --strict: code IEEE 1800
# forbids is an error, also where its meaning is clear (without it: a warning,
# simulated as written; jhdl 0.31 or later)
JHDL            ?= jhdl
JHDLFLAGS        = --top $(TB_NAME) --timescale $(TIMESCALE) --xprop merge --strict $(addprefix +define+,$(SIM_DEFS)) -f $(SRC_F) \
                   --sv-lib $(VPROC_SO) $(addprefix +,$(PLUSARGS))

# Verilator: one executable with the models' libraries linked in (VLT_EXE).
# CFG_LDFLAGS_VERILATED cleared: a Verilator built with mold links through it,
# and mold fails on network shares. VLT_J: C++ compile jobs (0: all cores)
VERILATOR       ?= verilator
VLT_J           ?= 0
VLT_DIR          = $(VOBJDIR)/vlt
VLT_EXE          = $(VLT_DIR)/V$(TB_NAME)
VLT_LIBS         = $(USERLIB) $(wildcard $(VIP_DIR)/lib/*lnx.a)
VLTFLAGS         = --binary -j $(VLT_J) -sv --timing --timescale $(TIMESCALE) --top-module $(TB_NAME) -Mdir $(VLT_DIR) \
                   $(if $(findstring DUMP_VCD,$(USRSIMOPTS)),--trace) -Wno-fatal -Wno-WIDTH -Wno-lint -Wno-style \
                   $(addprefix +define+,$(SIM_DEFS)) -f $(SRC_F) \
                   -MAKEFLAGS "--quiet CFG_LDFLAGS_VERILATED=" -CFLAGS "$(CPPSTD) -Wno-attributes" \
                   -LDFLAGS "-Wl,-whole-archive $(USERLIB) -Wl,-no-whole-archive -L$(VIP_DIR)/lib $(COSIMLDOPT) $(PCIELDOPT) -lpthread -lrt -ldl -rdynamic"

# Icarus: iverilog compiles to ICA_VVP, vvp runs it with VProc.vpi. The
# timescale comes in a command file of its own (ICA_TS)
VVP             ?= vvp
ICA_VVP          = $(VOBJDIR)/$(TB_NAME).vvp
ICA_TS           = $(VOBJDIR)/timescale.f
ICAFLAGS         = -g2012 -s $(TB_NAME) $(addprefix -D,$(SIM_DEFS)) -c $(ICA_TS) -c $(SRC_F)

# What make run and make regress start
SIM_RUN          = $(if $(filter janushdl,$(SIM)),$(JHDL) $(JHDLFLAGS), \
                   $(if $(filter verilator,$(SIM)),$(VLT_EXE) $(addprefix +,$(PLUSARGS)), \
                   $(if $(filter icarus,$(SIM)),$(VVP) -n -M $(RUN_DIR) -m $(basename $(VPROC_PLI)) $(ICA_VVP) $(addprefix +,$(PLUSARGS)), \
                   $(SIMEXE) -R $(SIMFLAGS))))

#
# Formatting
#

SPC =

#======================================================
# BUILD RULES
#======================================================

.PHONY: all sysverilog sim run regress mutants wavecrux rungui gui fst help clean vip

all: sysverilog

# Rule to build object file temporary directory
$(VOBJDIR):
	@mkdir -p $(VOBJDIR)

# Rule to build user C sources
$(VOBJDIR)/%.o: $(USRCODEDIR)/%.c
	@$(CC) -c -fPIC -MMD -MP $(OPTFLAG) -Wno-write-strings $(DEFS) $(INCLPATHS) $< -o $@

# Rule to build user C++ sources
$(VOBJDIR)/%.o: $(USRCODEDIR)/%.cpp
	@$(C++) -c -fPIC -MMD -MP $(OPTFLAG) $(CPPSTD) -Wno-write-strings $(DEFS) $(INCLPATHS) $< -o $@

# Rule to build PCIe user C sources
$(VOBJDIR)/%.o: $(PCIECODEDIR)/%.c
	@$(CC) -c -fPIC -MMD -MP $(OPTFLAG) -Wno-write-strings $(DEFS) $(INCLPATHS) $< -o $@

# Rule to build PCIe user C++ sources
$(VOBJDIR)/%.o: $(PCIECODEDIR)/%.cpp
	@$(C++) -c -fPIC -MMD -MP $(OPTFLAG) $(CPPSTD) -Wno-write-strings $(DEFS) $(INCLPATHS) $< -o $@

# Rule to build PCIe LTSSM support model (openPCIE_BFM 3.sw/ltssm)
$(VOBJDIR)/%.o: $(LTSSM_DIR)/%.c
	@$(CC) -c -fPIC -MMD -MP $(OPTFLAG) -Wno-write-strings $(DEFS) $(INCLPATHS) $< -o $@

# Rule to build the Artix-7 RC model (openPCIE_BFM 3.sw/a7rc)
$(VOBJDIR)/%.o: $(A7RC_DIR)/%.cpp
	@$(C++) -c -fPIC -MMD -MP $(OPTFLAG) $(CPPSTD) -Wno-write-strings $(DEFS) $(INCLPATHS) $< -o $@

# CPU=vproc: the 3.sw firmware itself, compiled for the host as C++, with
# main() renamed fw_main() for usercode/VUserMain0.cpp to call. Under VPROC,
# csr_regs.h turns its register accesses into VProc bus cycles.
FW_SRC_DIR       = $(CURDIR)/../3.sw
FW_HOST_FLAGS    = -x c++ -Dmain=fw_main -Wno-volatile -I$(FW_SRC_DIR)/common -DCPL_TIMEOUT_US=2180 -DCRS_WAIT_US=374 -DSTARTUP_US=75
FW_HOST_DEPS     = $(FW_SRC_DIR)/common/pcie.h $(BLD_DIR)/csr_build/csr_regs.h \
                   $(BLD_DIR)/csr_build/generated-files/csr.h $(BLD_DIR)/csr_build/generated-files/csr_top.h

$(VOBJDIR)/fw_pcie.o: $(FW_SRC_DIR)/common/pcie.c $(FW_HOST_DEPS) | $(VOBJDIR)
	@$(C++) -c -fPIC -MMD -MP $(OPTFLAG) $(CPPSTD) $(FW_HOST_FLAGS) $(DEFS) $(INCLPATHS) $< -o $@

$(VOBJDIR)/fw_main.o: $(FW_SRC_DIR)/RC-$(VARIANT)/main.c $(FW_HOST_DEPS) | $(VOBJDIR)
	@$(C++) -c -fPIC -MMD -MP $(OPTFLAG) $(CPPSTD) $(FW_HOST_FLAGS) $(DEFS) $(INCLPATHS) $< -o $@

# The user code differs per CPU option (VUserMain0, the ISS and its defines),
# per VARIANT (the switch model, the firmware), per C side of VProc (API_DEFS), per SIM_GEN/SIM_SPEED_TEST/SIM_FAULT
# (the endpoint), per RC, IFACE and A7RC (the RC model), per SIM_LANE_REV (both) and per COUNTERS, MUL (ISS_DEFS) and PIO_BURST: a change of any throws the objects and the library away, so
# that the next build cannot mix them. obj/.cpu holds them for the last build.
CPU_STAMP = $(VOBJDIR)/.cpu
$(CPU_STAMP): FORCE | $(VOBJDIR)
	@if [ "$$(cat $@ 2>/dev/null)" != "$(CPU) $(VARIANT) $(SIM_GEN) $(SIM_RC_GEN) $(SIM_POLARITY) $(SIM_SPEED_TEST) $(SIM_FAULT) $(RC) $(IFACE) $(A7RC) $(COUNTERS) $(MUL) $(HM_PROBE) $(PIO_BURST) $(SIM_LANE_REV) $(API_DEFS)" ]; then \
	    rm -f $(VOBJDIR)/*.o $(USERLIB) $(VPROC_SO); echo "$(CPU) $(VARIANT) $(SIM_GEN) $(SIM_RC_GEN) $(SIM_POLARITY) $(SIM_SPEED_TEST) $(SIM_FAULT) $(RC) $(IFACE) $(A7RC) $(COUNTERS) $(MUL) $(HM_PROBE) $(PIO_BURST) $(SIM_LANE_REV) $(API_DEFS)" > $@; fi

# Rule to build library of user code
$(USERLIB): $(CPU_STAMP) $(VOBJS)
	@$(HOST_AR) cr $(USERLIB) $(VOBJS)

# The VIP the objects were built against (VIP_DIR; one folder per VIP version
# with a build-vip.sh that keeps them): another VIP rebuilds them
$(VOBJDIR)/vip.ref: FORCE | $(VOBJDIR)
	@[ "$$(cat $@ 2>/dev/null)" = "$(VIP_DIR)" ] || echo "$(VIP_DIR)" > $@
$(VOBJS): $(VOBJDIR)/vip.ref

# Rules to build the rv32 ISS library (CPU=iss), with upstream's flags
$(RV32OBJDIR):
	@mkdir -p $@

$(RV32OBJDIR)/%.o: $(RV32SRC)/%.cpp $(wildcard $(RV32SRC)/*.h) | $(RV32OBJDIR)
	@$(C++) -c -fPIC $(ARCHFLAG) $(OPTFLAG) -I$(RV32SRC) -D_REENTRANT $< -o $@

$(RV32LIB): $(RV32OBJS)
	@rm -f $@
	@$(HOST_AR) cr $@ $(RV32OBJS)

# Rule to build VProc shared object
$(VPROC_SO): $(USERLIB) $(RV32LIB)
	@$(C++) $(CFLAGS_SO) -o $@

#
# Compile simulation
#
# xvlog, xelab and the simulator run in RUN_DIR. pcieVHost reads
# hex/ContDisps.hex from there: elsewhere than here, hex is a link to ours.
HEX_LINK = $(if $(filter-out $(realpath $(CURDIR)),$(or $(realpath $(RUN_DIR)),$(RUN_DIR))),ln -sfn $(CURDIR)/hex $(RUN_DIR)/hex)
# The sources of this build (BENCH_LISTS, rendered), for every simulator
$(SRC_F): FORCE | $(VOBJDIR)
	@$(FILELIST) $(BENCH_LISTS) > $@.new && mv -f $@.new $@

# RC=model runs no firmware
ifeq ($(SIM),janushdl)
# No compile step
sysverilog: $(VPROC_SO) $(SRC_F)
	@$(HEX_LINK)
else ifeq ($(SIM),verilator)
# The models' libraries are no make dependency of Verilator's build: a newer
# one removes the executable, so that it links again
sysverilog: $(USERLIB) $(SRC_F)
	@for f in $(VLT_LIBS); do [ $$f -nt $(VLT_EXE) ] && rm -f $(VLT_EXE); done; true
	@$(HEX_LINK)
	@$(VERILATOR) $(VLTFLAGS)
else ifeq ($(SIM),icarus)
sysverilog: $(VPROC_SO) $(SRC_F)
	@echo '+timescale+$(TIMESCALE)' > $(ICA_TS)
	@$(HEX_LINK)
	@$(IVERILOG) -o $(ICA_VVP) $(ICAFLAGS)
else
sysverilog: $(VPROC_SO) $(SRC_F) $(if $(filter hm,$(RC)),$(RUN_DIR)/firmware.hex)
	@sed 's#^#sv work #' $(SRC_F) > $(VOBJDIR)/$(TB_BENCH).prj
	@echo "--define PCIE_LANES=$(SIM_LANES) --define PCIE_GEN=$(SIM_GEN)$(if $(filter 4,$(SIM_LANES)), --define PIPE_X4)" > $(RUN_DIR)/xvlog.defines
	@$(HEX_LINK)
	@$(if $(filter ocp,$(EP)),$(OCP_BUILD))
	@cd $(RUN_DIR) && $(XVLOG) $(ANALYSEFLAGS)
	@cd $(RUN_DIR) && $(XVLOG) $(GLBL)
	@cd $(RUN_DIR) && $(XELAB) $(ELABFLAGS)
endif

# Built and copied on every build, not by date: a tree on a network share can
# carry timestamps from the future, and a stale image would then look newer
# than its sources.
$(RUN_DIR)/firmware.hex: FORCE
	@$(MAKE) --no-print-directory -C $(BLD_DIR)/sw_build SIM=1 VARIANT=$(VARIANT) COUNTERS=$(COUNTERS) MUL=$(MUL) HM_PROBE=$(HM_PROBE) PIO_BURST=$(PIO_BURST) \
	    LINK=x$(SIM_LANES)g$(SIM_GEN) OUT=$(FW_DIR)
	@cp -f $(FW_DIR)/firmware.hex $@


#======================================================
# EXECUTION RULES
#======================================================

# tb.sv reads the run length from this file at time 0
$(RUN_DIR)/run_us.cfg: FORCE
	@echo $(RUN_US) > $@

# and the perf ceilings from this one, at the end of the run
$(RUN_DIR)/perf_max.cfg: FORCE
	@echo $(PERF_MAX) > $@

$(RUN_DIR)/iss.cfg: FORCE
	@sed -E -e "s/-V [A-Z0-9]+/-V $(ISS_CORE)/" -e "s|-t [^ ]*firmware\.elf|-t obj/fw/firmware.elf|" vusermain.cfg > $@

FORCE:

# what a run reads from RUN_DIR, besides the snapshot and VProc.so
RUN_FILES = run_us.cfg perf_max.cfg $(RUN_CFG)

sim: sysverilog $(addprefix $(RUN_DIR)/,$(RUN_FILES))
	@cd $(RUN_DIR) && A7RC_SEED=$(SEED) $(SIMEXE) $(SIMFLAGS)

# A run with DUMP_VCD also converts tb.vcd into the tracked FST, named like
# the bitstreams: tb.x1g2.direct.fst, tb.x1g1.switched.fst, tb.x4g1.direct.fst
# (g is SIM_GEN, the fastest rate the link may train to; SIM_SPEED_TEST adds
# .speed, SIM_FAULT .fault-<name>). The conversion runs whatever xsim returns.
# xsim exits 0 even after $fatal, so a "Fatal:" line in xsim.log (a FAIL
# result, or the time limit) sets the exit code to 1. Those names are for CPU=rtl and the default CORE; any other CPU or core
# adds its name (tb.x1g2.direct.vproc.fst, not tracked), so it never replaces
# a tracked dump.
DUMP_TAG = $(if $(filter rtl,$(CPU)),$(filter-out $(CORE_DEF),$(CORE)),$(CPU))$(if $(filter 1,$(SIM_SPEED_TEST)),.speed)$(if $(filter-out none,$(SIM_FAULT)),.fault-$(SIM_FAULT))$(if $(filter 1,$(A7RC)),.a7rc)$(if $(filter-out 1,$(SEED)),.seed$(SEED))
DUMP_FST = tb.x$(SIM_LANES)g$(SIM_GEN).$(if $(filter model,$(RC)),model$(if $(filter serial,$(IFACE)),.serial)$(if $(filter-out none,$(PHY)),.phy-$(PHY)),$(VARIANT))$(if $(filter 1,$(SIM_LANE_REVERSE)),.rev)$(if $(DUMP_TAG),.$(patsubst .%,%,$(DUMP_TAG))).fst
run: sysverilog $(addprefix $(RUN_DIR)/,$(RUN_FILES))
	@cd $(RUN_DIR) || exit 1; rm -f xsim.log; A7RC_SEED=$(SEED) $(SIM_RUN); rc=$$?; $(if $(filter xsim,$(SIM)),grep -q '^Fatal:' xsim.log && rc=1; $(if $(filter bme,$(SIM_FAULT)),grep -q '===> EP fault: UR Completion' xsim.log || rc=1;)) \
	$(if $(findstring DUMP_VCD,$(USRSIMOPTS)),bash $(CURDIR)/tools/vcd2fst.sh tb.vcd $(DUMP_FST);) exit $$rc

# The tester over seeds 1 to SEEDS, each in obj/regress/<seed>/ with its own
# copy of the snapshot (xsim.dir), so seeds can run side by side
regress: sysverilog $(addprefix $(RUN_DIR)/,$(RUN_FILES))
	@cd $(RUN_DIR) || exit 1; bash $(BFM)/4.build/regress.sh $(SEEDS) $(REGRESS_JOBS) $(REGRESS_S) $(REGRESS_TRIES) $(REGRESS_QUIET) \
	    $(VOBJDIR)/regress "xsim.dir $(VPROC_PLI) $(RUN_FILES)" -- $(SIM_RUN); s=$$?; \
	$(if $(filter fail,$(REGRESS_DUMP)),for d in $(VOBJDIR)/regress/*/; do [ ! -e $$d/failed ] || \
	    $(MAKE) --no-print-directory -C $(CURDIR) wavecrux RC=model SEED=$$(basename $$d) WCX_OPEN=0; done;) exit $$s

# Only the VIP (VIP_DIR; the parse above builds it): before runs side by side,
# which then share it
vip:
	@echo $(VIP_DIR)

# The checker against broken endpoints: each mutant must fail its rule.
# RUN_US 30000, as openPCIE_BFM runs them: a broken endpoint slows the tester
mutants:
	@python3 $(BFM)/4.build/mutants.py --jobs $(MUTANT_JOBS) --out $(VOBJDIR)/mutants \
	    --need gen2= --need gen1-rc="SIM_RC_GEN=1 SIM_SPEED_TEST=1" --need idle-count= -- run RC=model RUN_US=30000

# One seed with its waveform, opened in WaveCrux at the first violation
wavecrux:
	@$(if $(filter model,$(RC)),,echo "wavecrux needs RC=model"; exit 1;) \
	cd $(RUN_DIR) || exit 1; rm -f xsim.log tb.vcd $(DUMP_FST); \
	$(MAKE) --no-print-directory -C $(CURDIR) run SEED=$(SEED) USRSIMOPTS="$(USRSIMOPTS) --define DUMP_VCD"; \
	if [ ! -f xsim.log ] || [ ! -f $(DUMP_FST) ]; then echo "seed $(SEED): no run or no waveform"; exit 1; fi; \
	cp xsim.log wavecrux.$(SEED).log; echo "seed $(SEED): $$(grep -a -m1 'RC MODEL RESULT' xsim.log), $(DUMP_FST)"; \
	$(if $(filter 1,$(WCX_OPEN)),python3 $(BFM)/4.build/wavecrux.py $(DUMP_FST) wavecrux.$(SEED).log $(WCX_SIGNALS),echo "  open it: make wavecrux RC=model$(if $(filter serial,$(IFACE)), IFACE=serial)$(if $(filter-out none,$(PHY)), PHY=$(PHY)) SEED=$(SEED)")

fst:
	@cd $(RUN_DIR) && bash $(CURDIR)/tools/vcd2fst.sh tb.vcd $(DUMP_FST)

rungui: sysverilog $(addprefix $(RUN_DIR)/,$(RUN_FILES))
	@cd $(RUN_DIR) && A7RC_SEED=$(SEED) $(SIMEXE) -g --autoloadwcfg $(SIMFLAGS)

gui: rungui

help:
	@$(info make help          Display this message)
	@$(info make               Build C/C++ and HDL code without running simulation)
	@$(info make run           Build and run batch simulation)
	@$(info make regress       RC=model: run the tester over seeds 1 to SEEDS)
	@$(info make mutants       the checker against broken endpoints: each must fail its rule (MUTANT_JOBS at a time, default 3))
	@$(info make vip           build only the VIP (VIP_DIR), shared by the runs in every RUN_DIR; prints its folder, for VIP_DIR=)
	@$(info make wavecrux      RC=model SEED=N: that seed with its waveform, in WaveCrux at the first violation (--wcp-port 54321))
	@$(info make rungui/gui    Build and run GUI simulation)
	@$(info make fst           Convert tb.vcd into tb.<link>.<variant>.fst, e.g. tb.x1g2.direct.fst (run does it when USRSIMOPTS has DUMP_VCD))
	@$(info make clean         clean previous build artefacts)
	@$(info )
	@$(info Command line configurable variables:)
	@$(info $(SPC) $(SPC) USER_C:       list of user source code files for VProc (default ltssm.c; CPU=vproc/iss add VUserMain0.cpp))
	@$(info $(SPC) $(SPC) PCIE_C:       list of user source code files for pcievhost modules (default VUserMain1.cpp, plus pcie_switch.cpp with VARIANT=switched))
	@$(info $(SPC) $(SPC) USRCODEDIR:   directory containing user source code (default $$(CURDIR)/usercode))
	@$(info $(SPC) $(SPC) OPTFLAG:      Optimisation flag for user VProc code (default -O2 -g))
	@$(info $(SPC) $(SPC) USRSIMOPTS:   additional simulator analysis flags, such as setting defines (default blank))
	@$(info $(SPC) $(SPC) PLUSARGS:     run-time options, no rebuild: BUS_TRACE_N=<n>, PIPE_DUMP_FROM=<ps> (default blank))
	@$(info $(SPC) $(SPC) CPU:          CPU model on VProc node 0 (default rtl))
	@$(info $(SPC) $(SPC) $(SPC)   rtl    the RTL core (CORE), executing firmware.hex)
	@$(info $(SPC) $(SPC) $(SPC)   vproc  the 3.sw firmware, compiled for the host (usercode/VUserMain0.cpp))
	@$(info $(SPC) $(SPC) $(SPC)   iss    the rv32 ISS, executing firmware.elf)
	@$(info $(SPC) $(SPC) CORE:         edubos5, edubos5_3stg or picorv32: the RTL core, or the ISS timing model (default edubos5, at x4 Gen2 edubos5_3stg))
	@$(info $(SPC) $(SPC) SIM:          xsim; janushdl (JanusHDL, jhdl 0.31 or later), verilator or icarus for make, run and regress with RC=model, PHY=none or core (default xsim))
	@$(info $(SPC) $(SPC) RC:           hm (the RC_opensource DUT, tb.sv) or model (the Artix-7 RC model, tb_rc.sv; direct) (default hm))
	@$(info $(SPC) $(SPC) EP:           with RC=hm: pcievhost, or ocp (openCologne-PCIE's endpoint RTL from OCP_DIR; x1, direct) (default pcievhost))
	@$(info $(SPC) $(SPC) IFACE:        with RC=model: pipe, or serial (the serial line, 8b/10b and scrambling on; tb_rc_serial.sv) (default pipe))
	@$(info $(SPC) $(SPC) PHY:          with RC=model IFACE=pipe: none; core (the RC model as the MAC of pipe_phy_core, through pipe_mac_adapter); hm (the same in the hard macro's socket, tb_socket.sv) (default none))
	@$(info $(SPC) $(SPC) A7RC:         1 with RC=model: literal, only what the lab RC sends; 0 (default): the tester, also back-to-back requests)
	@$(info $(SPC) $(SPC) SEED:         with RC=model: the seed of the tester's random stimulus, no rebuild (default 1))
	@$(info $(SPC) $(SPC) SEEDS:        make regress RC=model: seeds 1 to SEEDS, REGRESS_S seconds each (default 10, 900))
	@$(info $(SPC) $(SPC) REGRESS_JOBS: seeds run side by side (default 1); REGRESS_QUIET=0 keeps the packet display (default 1: off))
	@$(info $(SPC) $(SPC) REGRESS_DUMP: fail: dump every failing seed after make regress (default none))
	@$(info $(SPC) $(SPC) VARIANT:      direct (one endpoint) or switched (a switch, endpoints behind it); firmware built with SIM=1 into obj/fw (default direct))
	@$(info $(SPC) $(SPC) SIM_LANES:    link width, 1 or 4 (default 1))
	@$(info $(SPC) $(SPC) SIM_GEN:      fastest link rate, 1 or 2; 2 lets the RC change the link to Gen2 after L0 (default 2, at x4 1))
	@$(info $(SPC) $(SPC) SIM_RC_GEN:   with RC=model: the rates the RC advertises, 1 or 2; SIM_RC_GEN=1 SIM_GEN=2: a Gen1 RC, a Gen2 endpoint (default SIM_GEN))
	@$(info $(SPC) $(SPC) SIM_POLARITY: 1 with RC=model IFACE=serial: both lines with D+ and D- swapped; each receiver inverts its lane (default 0))
	@$(info $(SPC) $(SPC) SIM_LANE_REVERSE: 1 with SIM_LANES=4: the lanes wired reversed (default 0))
	@$(info $(SPC) $(SPC) SIM_LANE_REV: none, ep, rc or both: the port that may reverse its lanes; rc and both need RC=model (default ep))
	@$(info $(SPC) $(SPC) SIM_SPEED_TEST: 1 with SIM_GEN=2: the endpoint then changes the link to Gen1 and back to Gen2 (default 0))
	@$(info $(SPC) $(SPC) SIM_FAULT:    crs, nocpl, late, linkdown or bme: the endpoint misbehaves, for the error paths (default none))
	@$(info $(SPC) $(SPC) RUN_US:       time limit in microseconds; a run ends 10 us after the firmware result (default $(RUN_US)))
	@$(info $(SPC) $(SPC) RUN_DIR:      where the build runs, its obj/, snapshot and logs; runs in different RUN_DIRs can go side by side; command line only (default here))
	@$(info $(SPC) $(SPC) VIP_DIR:      the folder make vip prints: that VIP as it is, not checked or rebuilt (default: built from VIP_BUILD=obj/vip, rebuilt when a source changes))
	@$(info )

#======================================================
# CLEANING RULES
#======================================================

clean:
	@cd $(RUN_DIR) && rm -rf $(WORKDIR) $(VOBJDIR) $(USERLIB) VProc.so VProc.vpi xelab.* xvlog.* xsim.* *.wdb .Xil
	@cd $(RUN_DIR) && rm -rf firmware.hex run_us.cfg perf_max.cfg iss.cfg *.jou *.log webtalk*

# -----------------------------------------------------------------------------
# Project:     openPCIE
# Description: NLnet-sponsored open-source implementation
# Version:     1.0
# Date:        May 24, 2024
# -----------------------------------------------------------------------------

# Header dependencies of the user objects (-MMD -MP); by name, as obj/ also
# holds vip.d, a folder
-include $(wildcard $(VOBJS:.o=.d))
