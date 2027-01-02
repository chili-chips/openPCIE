// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// openPCIE * NLnet-sponsored open-source implementation
//--------------------------------------------------------------------------
//                   Copyright (C) 2026 Chili.CHIPS
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions
// are met:
//
// 1. Redistributions of source code must retain the above copyright
// notice, this list of conditions and the following disclaimer.
//
// 2. Redistributions in binary form must reproduce the above copyright
// notice, this list of conditions and the following disclaimer in the
// documentation and/or other materials provided with the distribution.
//
// 3. Neither the name of the copyright holder nor the names of its
// contributors may be used to endorse or promote products derived
// from this software without specific prior written permission.
//
// THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS
// IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED
// TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A
// PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
// HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
// SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
// LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
// DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
// THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
// (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
// OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
//              https://opensource.org/license/bsd-3-clause
//--------------------------------------------------------------------------
// Description:
//   Interoperability test with openCologne-PCIE's EP (make INTEROP=1), and its demos (3.sw/README.md)
//==========================================================================

#ifndef OPENPCIE_INTEROP_H
#define OPENPCIE_INTEROP_H

#include "pcie.h"

#define HM_BASE          0x40000000u
#define HM_DW(off)       (*(volatile uint32_t *)(uintptr_t)(HM_BASE + (off)))
#define HM_HW(off)       (*(volatile uint16_t *)(uintptr_t)(HM_BASE + (off)))
#define HM_REG(off)      (*(volatile uint32_t *)(uintptr_t)(HM_BASE + 0x800000u + (off)))
#define HM_ID            HM_REG(0x00)
#define HM_CTRL          HM_REG(0x04)
#define HM_CTRL_CPL256   0x1u
#define HM_CTRL_CLR      0x2u
#define HM_ARG           HM_REG(0x08)
#define HM_ERRS          HM_REG(0x0C)
#define HM_WR_DWS        HM_REG(0x10)
#define HM_WR_DWS1       HM_REG(0x14)
#define HM_WR_CLKS       HM_REG(0x18)
#define HM_RD_DWS        HM_REG(0x20)
#define HM_RD_DWS1       HM_REG(0x24)
#define HM_RD_CLKS       HM_REG(0x28)
#define HM_ID_VALUE      0x484D0000u

#ifndef INTEROP_PIO_ROUNDS
#define INTEROP_PIO_ROUNDS  100u
#endif
#ifndef INTEROP_DMA_ROUNDS
#define INTEROP_DMA_ROUNDS  100u
#endif
#define DMA_BUF_BYTES       8192u
#ifndef INTEROP_DMA_BUFS
#define INTEROP_DMA_BUFS    31u
#endif

#define REPORT_OFF(size)    ((size) - 0x1000u)
#define REPORT_MAGIC        0x52435031u
enum {
    REP_MAGIC,
    REP_BOOTS,
    REP_STAGE,
    REP_RESULT,
    REP_CPU_KHZ,
    REP_EP_ID,
    REP_LINK,
    REP_ROUNDS,
    REP_CNT0,
    REP_CNT1,
    REP_CNT2,
    REP_CNT0_START,
    REP_CNT1_START,
    REP_CNT2_START,
    REP_BAR0,
    REP_BAR2 = REP_BAR0 + 8,
    REP_DMA  = 32,
    REP_PIC  = REP_DMA + 2 * 24,
    REP_WORDS = REP_PIC + 16
};
enum {
    REP_P_ROUNDS,
    REP_P_WR1,
    REP_P_WRB,
    REP_P_RD1,
    REP_P_RDB,
    REP_P_WR1B,
    REP_P_BAD,
    REP_P_BAR
};
enum {
    REP_D_MPS,
    REP_D_ROUNDS,
    REP_D_WR_DWS,
    REP_D_WR_DWS_HI,
    REP_D_WR_CLKS,
    REP_D_WR_CLKS_HI,
    REP_D_RD_DWS,
    REP_D_RD_DWS_HI,
    REP_D_RD_CLKS,
    REP_D_RD_CLKS_HI,
    REP_D_FRAMES,
    REP_D_PIX,
    REP_D_FERRS,
    REP_D_BERRS,
    REP_D_STALLS,
    REP_D_HMERRS,
    REP_D_BUSERRS,
    REP_D_CTL_PIX,
    REP_D_CTL_SUM,
    REP_D_BYTES
};
enum {
    REP_G_SEQ,
    REP_G_BAD,
    REP_G_BYTES,
    REP_G_SUM1,
    REP_G_SUM2,
    REP_G_CLKS,
    REP_G_RD_DWS,
    REP_G_WR_DWS,
    REP_G_HMERRS,
    REP_G_BUSERRS,
    REP_G_CNT0,
    REP_G_CNT1,
    REP_G_CNT2,
    REP_G_TAP,
    REP_G_BY
};
#define STAGE_PIO        1
#define STAGE_DMA        2
#define STAGE_DONE       4
#define STAGE_PICTURE    5
#define REP_E_PIO        0x1u
#define REP_E_NO_DMA     0x2u
#define REP_E_DMA        0x4u

#define PIC_FIRST_CMD    0xF0000000u
#define PIC_IDLE         0xF0000000u
#define PIC_IS_GO(a)     (((a) >> 24) == 0xF1u)
#define PIC_GO_BUFS(a)   (((a) >> 8) & 0x1Fu)
#define PIC_GO_BY(a)     (((a) >> 13) & 0x3u)
#define PIC_BY_DMA       0u
#define PIC_BY_PIO       1u
#define PIC_BY_BURST     2u
#define PIC_GO_SEQ(a)    ((a) & 0xFFu)
#define PIC_BUFS         15u
#define PIC_SRC          0u
#define PIC_DST          (PIC_BUFS * DMA_BUF_BYTES)
#define PIC_E_STALL      0x1u
#define PIC_E_LOOP       0x2u
#define PIC_E_TAP        0x4u
#define PIC_E_LOST       0x8u
#define PIC_E_BY         0x10u
#define PIC_E_SIZE       0x20u

#define PIC_IS_LIVE(a)   (((a) >> 24) == 0xF2u)
#define LIVE_W           640u
#define LIVE_H           360u
#define LIVE_RUNS        48u
#define LIVE_SCENE       0x2000u
#define LIVE_KIND        0u
#define LIVE_SHAPES      1u
#define LIVE_S_N         1u
#define LIVE_S_BG        2u
#define LIVE_S_PAL       3u
#define LIVE_COLORS      16u
#define LIVE_S_FIG_X     19u
#define LIVE_S_FIG_Y     20u
#define LIVE_S_FIG_H     21u
#define LIVE_S_FIG       22u
#define LIVE_S_RECTS     24u
#define LIVE_TEXT        2u
#define LIVE_T_ROW       1u
#define LIVE_T_C0        2u
#define LIVE_T_C1        3u
#define LIVE_T_CELLS     256u
#define LIVE_T_FONT      512u
#define LIVE_COLS        40u
#define LIVE_ROWS        (2u * (LIVE_T_FONT - LIVE_T_CELLS) / LIVE_COLS)

#define LIVE_OUT         (2u * PIC_DST)
#define LIVE_MAX         0x2000u
#define LIVE_HEAD        32u
#define LIVE_MAGIC0      0x2D50436Fu
#define LIVE_MAGIC1      0x6576696Cu
#define LIVE_AHEAD       128u

#define RESULT_INTEROP_FAILED 0xBAD00006

int interop_test(uint32_t bar0, uint32_t bar2);

#endif

// -----------------------------------------------------------------------------
// Project:     openPCIE
// Description: NLnet-sponsored open-source implementation
// Version:     1.0
// Date:        Dec 23, 2026
// -----------------------------------------------------------------------------
