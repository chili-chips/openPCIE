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

#include "interop.h"

// ---- The endpoint's BAR0 registers ------------------------------------------
// LitePCIe's: bus errors, the DMA Writer (EP to host), the DMA Reader (host to
// EP) and the loopback. Each engine runs a table of buffers (DMA_TABLE_WE)
#define EP_BUS_ERRORS    0x8008u
#define EP_DMA_WRITER    0xC000u
#define EP_DMA_READER    0xC020u
#define DMA_ENABLE       0x00u
#define DMA_VALUE_HI     0x04u
#define DMA_VALUE_LO     0x08u
#define DMA_TABLE_WE     0x0Cu
#define DMA_LOOP_PROG_N  0x10u
#define DMA_LOOP_STATUS  0x14u
#define DMA_FLUSH        0x1Cu
#define DMA_NO_IRQ       (1u << 24)
#define DMA_NO_LAST      (1u << 25)
#define EP_DMA_LOOPBACK  0xC040u

// The DMA's test: a frame generator for the Writer, a checker for the Reader
#define FT_ID            0xC800u
#define FT_ID_VALUE      0x46540002u
#define FT_CTRL          0xC804u
#define FT_CTRL_GEN      (1u << 0)
#define FT_CTRL_CHK      (1u << 1)
#define FT_CTRL_SCENE(s) ((s) << 2)
#define FT_CTRL_OVERLAY  (1u << 5)
#define FT_CTRL_BUFW     (1u << 6)
#define FT_SIZE          0xC808u
#define FT_LIMIT         0xC80Cu
#define FT_FAULT         0xC814u
#define FT_BSIZE         0xC81Cu
#define FT_FRAMES        0xC820u
#define FT_ERRS          0xC824u
#define FT_PIX           0xC828u
#define FT_BUFS          0xC838u
#define FT_BERRS         0xC83Cu

// The tap: the picture modes' bytes leave the endpoint here, at a cable's pace
#define EP_TAP           0xCC00u
#define EP_TAP_ID        0x5031u
#define EP_TAP_ON        0x8000u
#define EP_TAP_LEVEL     0x7FFFu
#define EP_TAP_TAKEN     0xCC04u
#define EP_TAP_DATA      0xCE00u
#define EP_TAP_BYTES     0x8000u

// One DMA run: INTEROP_DMA_BUFS buffers of frames, 160 x 120, with an 8-DW head
#define FRAME_W          160u
#define FRAME_H          120u
#define FRAME_WORDS      (8u + FRAME_W * FRAME_H / 4u)
#define SCENES           5u

#define RUN_BYTES        (INTEROP_DMA_BUFS * DMA_BUF_BYTES)
#define RUN_FRAMES       (INTEROP_DMA_BUFS * (DMA_BUF_BYTES / 8u - 1u) / FRAME_WORDS)
#define RUN_LIMIT        US2WAIT(50000)
#define PIC_LIMIT        US2WAIT(4000000)

// The control run: one bit flipped in host memory, at this byte offset
#define CTL_FLIP_OFF     800u
#define CTL_FLIP_BIT     0x00000010u

// Config space: Device Control in the PCIe Capability, MPS [7:5] and MRRS
// [14:12]; the endpoint's link counters at A4h; Memory Space and Bus Master
#define CFG_DEV_CTL      0x08u
#define DEV_CTL_MPS      0x00E0u
#define DEV_CTL_MPS_256  0x0020u
#define DEV_CTL_MPS_SH   5u
#define DEV_CTL_MRRS     0x7000u
#define DEV_CTL_MRRS_512 0x2000u
#define CFG_EP_CNT0      0xA4u
#define CMD_MEM_BME      0x00000006u

// ---- The report, in the last 4 KB of the host memory (interop.h) ------------
static uint32_t ep;
static uint32_t rep_off;

static void rep(uint32_t i, uint32_t v) {
    HM_DW(rep_off + 4 * i) = v;
}

static uint32_t rep_get(uint32_t i) {
    return HM_DW(rep_off + 4 * i);
}

static void rep_add(uint32_t i, uint32_t v) {
    rep(i, rep_get(i) + v);
}

static void rep_add64(uint32_t i, uint32_t v) {
    uint32_t lo = rep_get(i) + v;

    rep(i, lo);
    if (lo < v) {
        rep_add(i + 1, 1);
    }
}

// ---- The endpoint: its registers, and its PCIe Capability --------------------
static void ep_wr(uint32_t reg, uint32_t v) {
    pcie_mem_write(ep + reg, bswap32(v));
}

static uint32_t ep_rd(uint32_t reg) {
    uint32_t v;

    return (pcie_mem_read(ep + reg, &v) == CPL_STAT_SC) ? bswap32(v) : 0xFFFFFFFF;
}

static uint32_t find_pcie_cap(void) {
    uint32_t p = cfg_read32_checked(1, 0, CFG_CAP_PTR) & 0xFC;

    for (int i = 0; i < 16 && p != 0; i++) {
        uint32_t v = cfg_read32_checked(1, 0, p);

        if ((v & 0xFF) == CAP_ID_PCIE) {
            return p;
        }
        p = (v >> 8) & 0xFC;
    }
    return 0;
}

#ifndef INTEROP_LIVE
// ---- 1. PIO: pcie_perf_test() runs in one BAR, the clocks added up -----------
static int pio_runs(uint32_t r, uint32_t base) {
    uint32_t v[PERF_REPORT_DW];

    rep(r + REP_P_BAR, base);
    for (uint32_t i = 0; i < INTEROP_PIO_ROUNDS; i++) {
        int bad = pcie_perf_test(base);

        if (pcie_mem_read_burst(base + PERF_REPORT, v, PERF_REPORT_DW) != CPL_STAT_SC ||
            v[0] != (PERF_MAGIC | BURST_MAX_DW)) {
            bad = 1;
        }
        if (bad) {
            rep_add(r + REP_P_BAD, 1);
            continue;
        }
        rep_add(r + REP_P_ROUNDS, 1);
        rep_add(r + REP_P_WR1, v[1]);
        rep_add(r + REP_P_WRB, v[2]);
        rep_add(r + REP_P_RD1, v[3]);
        rep_add(r + REP_P_RDB, v[4]);
        rep_add(r + REP_P_WR1B, v[6]);
    }
    return (rep_get(r + REP_P_BAD) == 0) ? 0 : -1;
}
#endif

// ---- DMA engines: a table of buffers, no MSI; a run ends at a byte count ----
static void dma_stop(uint32_t eng) {
    ep_wr(eng + DMA_LOOP_PROG_N, 0);
    ep_wr(eng + DMA_FLUSH, 1);
    wait_cycles(US2WAIT(2));
    ep_wr(eng + DMA_ENABLE, 0);
    ep_wr(eng + DMA_FLUSH, 1);
}

static void dma_arm(uint32_t eng, uint32_t addr, uint32_t bufs, uint32_t len) {
    ep_wr(eng + DMA_ENABLE, 0);
    ep_wr(eng + DMA_FLUSH, 1);
    ep_wr(eng + DMA_LOOP_PROG_N, 0);
    for (uint32_t i = 0; i < bufs; i++) {
        ep_wr(eng + DMA_VALUE_HI, DMA_NO_LAST | DMA_NO_IRQ | len);
        ep_wr(eng + DMA_VALUE_LO, addr + i * len);
        ep_wr(eng + DMA_TABLE_WE, 0);
    }
}

// Until the host memory's DW counter (HM_WR_DWS or HM_RD_DWS) shows the run's bytes
static int run_wait(volatile uint32_t *cnt, uint32_t bytes, uint32_t limit) {
    uint32_t t = rdcycle();

    while (*cnt != bytes / 4) {
        if (rdcycle() - t > limit) {
            return -1;
        }
    }
    return 0;
}

#ifndef INTEROP_LIVE
// ---- 2-4. DMA: the generator writes, the checker reads back ------------------
static int run_write(uint32_t ctrl) {
    int bad;

    dma_arm(EP_DMA_WRITER, HM_BASE, INTEROP_DMA_BUFS, DMA_BUF_BYTES);
    ep_wr(EP_DMA_WRITER + DMA_ENABLE, 1);
    (void)ep_rd(FT_ID);
    ep_wr(FT_CTRL, ctrl | FT_CTRL_GEN);
    bad = run_wait(&HM_WR_DWS, RUN_BYTES, RUN_LIMIT);
    ep_wr(FT_CTRL, ctrl);
    dma_stop(EP_DMA_WRITER);
    return bad;
}

static int run_read(uint32_t ctrl) {
    int      bad;
    uint32_t t;

    dma_arm(EP_DMA_READER, HM_BASE, INTEROP_DMA_BUFS, DMA_BUF_BYTES);
    ep_wr(FT_CTRL, ctrl | FT_CTRL_CHK);
    ep_wr(EP_DMA_READER + DMA_ENABLE, 1);
    bad = run_wait(&HM_RD_DWS, RUN_BYTES, RUN_LIMIT);
    t = rdcycle();
    while (ep_rd(EP_DMA_READER + DMA_LOOP_STATUS) != INTEROP_DMA_BUFS) {
        if (rdcycle() - t > RUN_LIMIT) {
            bad = -1;
            break;
        }
    }
    wait_cycles(US2WAIT(2));
    ep_wr(FT_CTRL, ctrl);
    dma_stop(EP_DMA_READER);
    return bad;
}

static uint32_t sum_bytes(uint32_t v) {
    return (v & 0xFF) + ((v >> 8) & 0xFF) + ((v >> 16) & 0xFF) + (v >> 24);
}

// Rounds at one MPS, then the control run: the checker must find the one flip
static void dma_rounds(uint32_t d, uint32_t rounds) {
    for (uint32_t n = 0; n < rounds; n++) {
        uint32_t ctrl  = FT_CTRL_SCENE(n % SCENES) | FT_CTRL_OVERLAY | FT_CTRL_BUFW;
        uint32_t stall = 0;

        HM_CTRL = (HM_CTRL & HM_CTRL_CPL256) | HM_CTRL_CLR;
        stall |= (run_write(ctrl) != 0);
        stall |= (run_read(ctrl) != 0);

        rep_add64(d + REP_D_WR_DWS, HM_WR_DWS1);
        rep_add64(d + REP_D_WR_CLKS, HM_WR_CLKS);
        rep_add64(d + REP_D_RD_DWS, HM_RD_DWS1);
        rep_add64(d + REP_D_RD_CLKS, HM_RD_CLKS);
        rep_add(d + REP_D_FRAMES, ep_rd(FT_FRAMES));
        rep_add(d + REP_D_PIX, ep_rd(FT_PIX));
        rep_add(d + REP_D_FERRS, sum_bytes(ep_rd(FT_ERRS)));
        rep_add(d + REP_D_BERRS, (ep_rd(FT_BERRS) & 0xFF) + (ep_rd(FT_BUFS) != INTEROP_DMA_BUFS));
        rep_add(d + REP_D_HMERRS, HM_ERRS);
        rep_add(d + REP_D_STALLS, stall);
        rep_add(d + REP_D_ROUNDS, 1);
        if (stall) {
            break;
        }
    }

    HM_CTRL = (HM_CTRL & HM_CTRL_CPL256) | HM_CTRL_CLR;
    HM_DW(CTL_FLIP_OFF) ^= CTL_FLIP_BIT;
    (void)run_read(FT_CTRL_SCENE((rounds - 1) % SCENES) | FT_CTRL_OVERLAY | FT_CTRL_BUFW);
    rep(d + REP_D_CTL_PIX, ep_rd(FT_PIX));
    rep(d + REP_D_CTL_SUM, ep_rd(FT_ERRS) >> 24);
    rep(d + REP_D_BUSERRS, ep_rd(EP_BUS_ERRORS));
}

static int dma_ok(uint32_t d, uint32_t rounds) {
    return rep_get(d + REP_D_ROUNDS) == rounds
        && rep_get(d + REP_D_FRAMES) == rounds * RUN_FRAMES
        && (rep_get(d + REP_D_PIX) | rep_get(d + REP_D_FERRS) | rep_get(d + REP_D_BERRS)
            | rep_get(d + REP_D_STALLS) | rep_get(d + REP_D_HMERRS) | rep_get(d + REP_D_BUSERRS)) == 0
        && rep_get(d + REP_D_CTL_PIX) == 1
        && rep_get(d + REP_D_CTL_SUM) == 1;
}

// MPS 128, then 256, MRRS 512 both times; the host memory's CplDs follow MPS
static uint32_t dma_all(uint32_t cap) {
    uint32_t rounds = HM_ARG & 0x00FFFFFFu;
    uint32_t bad    = 0;

    if (rounds == 0) {
        rounds = INTEROP_DMA_ROUNDS;
    }
    rep(REP_ROUNDS, rounds);
    if ((ep_rd(FT_ID) & ~0x100u) != FT_ID_VALUE) {
        return REP_E_NO_DMA;
    }

    cfg_write32(1, 0, CFG_COMMAND, CMD_MEM_BME);
    ep_wr(EP_DMA_LOOPBACK, 0);
    ep_wr(EP_BUS_ERRORS, 0);
    ep_wr(FT_CTRL, 0);
    ep_wr(FT_FAULT, 0);
    ep_wr(FT_LIMIT, 0);
    ep_wr(FT_SIZE, FRAME_W | (FRAME_H << 16));
    ep_wr(FT_BSIZE, DMA_BUF_BYTES);

    for (uint32_t m = 0; m < 2; m++) {
        uint32_t d   = REP_DMA + 24 * m;
        uint32_t ctl = cfg_read32_checked(1, 0, cap + CFG_DEV_CTL) & 0x0000FFFFu;

        rep(REP_STAGE, STAGE_DMA + m);
        cfg_write32(1, 0, cap + CFG_DEV_CTL,
                    (ctl & ~(DEV_CTL_MRRS | DEV_CTL_MPS)) | DEV_CTL_MRRS_512 | (m << DEV_CTL_MPS_SH));
        HM_CTRL = m ? HM_CTRL_CPL256 : 0;
        rep(d + REP_D_MPS, 128u << m);
        rep(d + REP_D_BYTES, RUN_BYTES);
        dma_rounds(d, rounds);
        if (!dma_ok(d, rounds)) {
            bad = REP_E_DMA;
        }
    }
    return bad;
}
#endif

// ---- Picture mode: the JTAG host's data, moved by DMA or PIO -----------------
// The arg word, read until it holds still: JTAG may change it mid-read
static uint32_t pic_arg(void) {
    uint32_t a = HM_ARG;
    uint32_t b;

    while ((b = HM_ARG) != a) {
        a = b;
    }
    return a;
}

// The tap's state, once it holds at most max bytes, or after PIC_LIMIT
static uint32_t pic_tap(uint32_t max) {
    uint32_t t = rdcycle();
    uint32_t v;

    do {
        v = ep_rd(EP_TAP);
        if ((v >> 16) != EP_TAP_ID) {
            return 0;
        }
    } while ((v & EP_TAP_ON) && (v & EP_TAP_LEVEL) > max && rdcycle() - t <= PIC_LIMIT);
    return v;
}

static uint32_t pic_pio(uint32_t by, uint32_t bytes, uint32_t tap) {
    uint32_t src = HM_BASE + PIC_DST;
    uint32_t end = src + bytes;
    uint32_t n;
    uint32_t t;

    if (!(tap & EP_TAP_ON)) {
        return PIC_E_TAP;
    }
    if ((tap & EP_TAP_LEVEL) || bytes > EP_TAP_BYTES) {
        return PIC_E_STALL;
    }
    n = ep_rd(EP_TAP_TAKEN);
    t = rdcycle();
    if (by == PIC_BY_PIO) {
        for (; src != end; src += 4) {
            pcie_mem_write(ep + EP_TAP_DATA, *(volatile uint32_t *)(uintptr_t)src);
        }
    }
    else {
        for (; src != end; src += 4 * BURST_MAX_DW) {
            pcie_mem_write_burst(ep + EP_TAP_DATA, (const uint32_t *)(uintptr_t)src, BURST_MAX_DW);
        }
    }
    n = ep_rd(EP_TAP_TAKEN) - n;
    rep(REP_PIC + REP_G_CLKS, rdcycle() - t);
    return (n == bytes / 8) ? 0 : PIC_E_LOST;
}

static uint32_t pic_dma(uint32_t src, uint32_t bufs, uint32_t len) {
    uint32_t bad = 0;
    uint32_t t;

    ep_wr(EP_DMA_LOOPBACK, 1);
    if (ep_rd(EP_DMA_LOOPBACK) != 1) {
        return PIC_E_LOOP;
    }
    dma_arm(EP_DMA_WRITER, HM_BASE + PIC_DST, bufs, len);
    dma_arm(EP_DMA_READER, HM_BASE + src, bufs, len);
    ep_wr(EP_DMA_WRITER + DMA_ENABLE, 1);
    (void)ep_rd(EP_DMA_LOOPBACK);
    t = rdcycle();
    ep_wr(EP_DMA_READER + DMA_ENABLE, 1);
    if (run_wait(&HM_WR_DWS, bufs * len, PIC_LIMIT) != 0) {
        bad = PIC_E_STALL;
    }
    rep(REP_PIC + REP_G_CLKS, rdcycle() - t);
    dma_stop(EP_DMA_READER);
    dma_stop(EP_DMA_WRITER);
    ep_wr(EP_DMA_LOOPBACK, 0);
    return bad;
}

static void pic_report(uint32_t bytes, uint32_t sum1, uint32_t sum2, uint32_t tap, uint32_t by) {
    rep(REP_PIC + REP_G_BYTES, bytes);
    rep(REP_PIC + REP_G_SUM1, sum1);
    rep(REP_PIC + REP_G_SUM2, sum2);
    rep(REP_PIC + REP_G_TAP, tap);
    rep(REP_PIC + REP_G_BY, by + 1);
    rep(REP_PIC + REP_G_RD_DWS, HM_RD_DWS);
    rep(REP_PIC + REP_G_WR_DWS, HM_WR_DWS);
    rep(REP_PIC + REP_G_HMERRS, HM_ERRS);
    rep(REP_PIC + REP_G_BUSERRS, ep_rd(EP_BUS_ERRORS));
    for (uint32_t i = 0; i < 3; i++) {
        rep(REP_PIC + REP_G_CNT0 + i, cfg_read32_checked(1, 0, CFG_EP_CNT0 + 4 * i));
    }
}

static uint32_t pic_send(uint32_t bufs, uint32_t by) {
    uint32_t bytes = bufs * DMA_BUF_BYTES;
    uint32_t sum1  = 0;
    uint32_t sum2  = 0;
    uint32_t bad;
    uint32_t tap;

    for (uint32_t i = 0; i < bytes; i += 4) {
        uint32_t v = HM_DW(PIC_SRC + i);

        sum1 += v;
        sum2 += sum1;
        HM_DW(PIC_DST + i) = by ? bswap32(v) : ~v;
    }

    HM_CTRL = HM_CTRL_CPL256 | HM_CTRL_CLR;
    ep_wr(EP_BUS_ERRORS, 0);
    rep(REP_PIC + REP_G_CLKS, 0);
    tap = pic_tap(0);
    if (by != PIC_BY_DMA) {
        bad = (by > PIC_BY_BURST) ? PIC_E_BY : pic_pio(by, bytes, tap);
    }
    else {
        bad = pic_dma(PIC_SRC, bufs, DMA_BUF_BYTES);
    }

    pic_report(bytes, sum1, sum2, tap, by);
    return bad;
}

#ifdef INTEROP_LIVE
// ---- Live mode: the CPU draws a scene, the DMA fetches it (3.sw/README.md) ----
typedef volatile uint16_t hw_t;

static uint32_t live_span(const uint16_t *in, uint16_t *out, uint32_t n,
                          const hw_t *with, uint32_t runs, uint32_t x, uint32_t x1) {
    uint32_t x0 = (with[0] & 0xFFFu) + x;
    uint32_t m  = 0;

    if (n + runs >= LIVE_RUNS) {
        return 0;
    }
    for (uint32_t i = 0; i < n; i++) {
        uint32_t a   = in[i] & 0xFFFu;
        uint32_t col = in[i] & 0xF000u;
        uint32_t b   = (i + 1 < n) ? (in[i + 1] & 0xFFFu) : LIVE_W;

        if (a < x0) {
            out[m++] = (uint16_t)(a | col);
        }
        if (a <= x0 && x0 < b) {
            for (uint32_t k = 0; k < runs; k++) {
                out[m++] = (uint16_t)(with[k] + x);
            }
        }
        if (b > x1) {
            out[m++] = (uint16_t)((a > x1 ? a : x1) | col);
        }
    }
    return m;
}

static hw_t *live_shapes(const hw_t *s, hw_t *o, const hw_t *end) {
    uint16_t    buf[4][LIVE_RUNS];
    uint16_t   *rects = buf[0];
    uint16_t   *spare = buf[1];
    uint32_t    n     = 1;
    uint32_t    band  = 0;
    uint32_t    y     = 0;
    uint32_t    top   = s[LIVE_S_FIG_Y];
    const hw_t *fig   = s + s[LIVE_S_FIG];

    for (uint32_t i = 0; i < LIVE_COLORS; i++) {
        *o++ = s[LIVE_S_PAL + i];
    }
    while (y < LIVE_H) {
        const uint16_t *row  = rects;
        uint32_t        runs = n;
        uint32_t        next;

        if (y >= band) {
            const hw_t *r = s + LIVE_S_RECTS;

            band     = LIVE_H;
            n        = 1;
            rects[0] = s[LIVE_S_BG];
            for (uint32_t i = s[LIVE_S_N]; i != 0; i--, r += 4) {
                uint32_t edge = r[2];

                if (y >= edge) {
                    uint32_t m;

                    edge = r[3];
                    if (y >= edge) {
                        continue;
                    }
                    m = live_span(rects, spare, n, r, 1, 0, r[1]);
                    if (m != 0) {
                        uint16_t *was = rects;

                        rects = spare;
                        spare = was;
                        n     = m;
                    }
                }
                if (edge < band) {
                    band = edge;
                }
            }
            row  = rects;
            runs = n;
        }
        next = band;
        if (y < top) {
            if (top < next) {
                next = top;
            }
        }
        else if (y - top < s[LIVE_S_FIG_H]) {
            uint32_t x    = s[LIVE_S_FIG_X];
            uint32_t into = 2;
            uint32_t g;

            next = y + 1;
            do {
                uint32_t m;

                g = *fig++;
                m = live_span(row, buf[into], runs, fig, g & 0xFFu, x, x + ((g >> 8) & 0x7Fu));
                if (m != 0) {
                    row  = buf[into];
                    runs = m;
                    into ^= 1u;
                }
                fig += g & 0xFFu;
            } while ((g & 0x8000u) && fig < s + LIVE_SCENE / 2);
        }
        if (o + runs >= end) {
            return 0;
        }
        *o++ = (uint16_t)((next - y) | (runs << 9));
        for (uint32_t i = 0; i < runs; i++) {
            uint32_t b = (i + 1 < runs) ? (row[i + 1] & 0xFFFu) : LIVE_W;

            *o++ = (uint16_t)((b - (row[i] & 0xFFFu)) | (row[i] & 0xF000u));
        }
        y = next;
    }
    return o;
}

// The row and the columns come from the JTAG host: outside the cells, nothing
// is drawn (0, as live_shapes() on overflow)
static hw_t *live_text(const hw_t *s, hw_t *o) {
    uint32_t          row  = s[LIVE_T_ROW];
    uint32_t          c0   = s[LIVE_T_C0];
    uint32_t          c1   = s[LIVE_T_C1];
    volatile uint8_t *cell = (volatile uint8_t *)(s + LIVE_T_CELLS) + LIVE_COLS * row;

    if (row >= LIVE_ROWS || c1 > LIVE_COLS || c0 > c1) {
        return 0;
    }
    for (uint32_t k = 0; k < 32; k++) {
        for (uint32_t c = c0; c < c1; c++) {
            *o++ = s[LIVE_T_FONT + 32 * cell[c] + k];
        }
    }
    return o;
}

static uint32_t live_send(uint32_t bytes) {
    static uint32_t    number;
    const hw_t        *s    = &HM_HW(PIC_SRC);
    volatile uint32_t *p    = &HM_DW(LIVE_OUT);
    hw_t              *o    = &HM_HW(LIVE_OUT + LIVE_HEAD);
    uint32_t           kind = s[LIVE_KIND];
    uint32_t           sum1 = 0;
    uint32_t           sum2 = 0;
    uint32_t           got1;
    uint32_t           got2;
    uint32_t           bad;
    uint32_t           tap;
    uint32_t           len;

    for (uint32_t i = 0; i < bytes; i += 4) {
        sum1 += HM_DW(PIC_SRC + i);
        sum2 += sum1;
    }
    got1 = sum1;
    got2 = sum2;

    HM_CTRL = HM_CTRL_CPL256 | HM_CTRL_CLR;
    p[4]    = LIVE_W | (LIVE_H << 16);
    if (kind == LIVE_TEXT) {
        p[4] = s[LIVE_T_ROW] | (s[LIVE_T_C0] << 8) | (s[LIVE_T_C1] << 16);
        o    = live_text(s, o);
    }
    else {
        o = live_shapes(s, o, &HM_HW(LIVE_OUT + LIVE_MAX));
    }
    tap = 0;
    bad = PIC_E_SIZE;
    if (o != 0) {
        while ((uint32_t)(uintptr_t)o & 7u) {
            *o++ = 0;
        }
        len  = (uint32_t)(uintptr_t)o - (HM_BASE + LIVE_OUT);
        p[0] = LIVE_MAGIC0;
        p[1] = LIVE_MAGIC1;
        p[2] = number++;
        p[3] = len;
        p[5] = kind;
        sum1 = 0;
        sum2 = 0;
        for (uint32_t i = 2; i < len / 4; i++) {
            if (i != 6 && i != 7) {
                sum1 += p[i];
                sum2 += sum1;
            }
        }
        p[6] = sum1;
        p[7] = sum2;
        tap  = pic_tap(LIVE_AHEAD);
        bad  = pic_dma(LIVE_OUT, 1, len);
    }
    pic_report(bytes, got1, got2, tap, PIC_BY_DMA);
    return bad;
}
#endif

static void __attribute__((noreturn)) pic_run(uint32_t cap) {
    uint32_t ctl = cfg_read32_checked(1, 0, cap + CFG_DEV_CTL) & 0x0000FFFFu;
    uint32_t seq = 0;

    cfg_write32(1, 0, CFG_COMMAND, CMD_MEM_BME);
    cfg_write32(1, 0, cap + CFG_DEV_CTL,
                (ctl & ~(DEV_CTL_MRRS | DEV_CTL_MPS)) | DEV_CTL_MRRS_512 | DEV_CTL_MPS_256);
    ep_wr(FT_CTRL, 0);
    rep(REP_STAGE, STAGE_PICTURE);

    for (;;) {
        uint32_t a = pic_arg();

        if (a < PIC_FIRST_CMD) {
            HM_HW(PIC_SRC + 2 * (a >> 16)) = (uint16_t)a;
        }
        else if (PIC_IS_GO(a) && PIC_GO_SEQ(a) != seq && PIC_GO_BUFS(a) - 1u < PIC_BUFS) {
            seq = PIC_GO_SEQ(a);
            rep(REP_PIC + REP_G_BAD, pic_send(PIC_GO_BUFS(a), PIC_GO_BY(a)));
            rep(REP_PIC + REP_G_SEQ, seq);
        }
#ifdef INTEROP_LIVE
        else if (PIC_IS_LIVE(a) && PIC_GO_SEQ(a) != seq && PIC_GO_BUFS(a) - 1u < 8u) {
            seq = PIC_GO_SEQ(a);
            rep(REP_PIC + REP_G_BAD, live_send(PIC_GO_BUFS(a) * 1024u));
            rep(REP_PIC + REP_G_SEQ, seq);
        }
#endif
    }
}

// The report's end: the result, then the magic, written last
static int rep_end(uint32_t bad) {
    rep(REP_RESULT, bad);
    rep(REP_STAGE, STAGE_DONE);
    rep(REP_MAGIC, REPORT_MAGIC);
    return bad ? -1 : 0;
}

// ---- The test: the report's head, then PIO, DMA and the result --------------
int interop_test(uint32_t bar0, uint32_t bar2) {
    uint32_t id  = HM_ID;
    uint32_t bad = 0;
    uint32_t boots;
    uint32_t cap;

    if ((id & 0xFFFF0000u) != HM_ID_VALUE) {
        return -1;
    }
    ep      = bar0;
    rep_off = REPORT_OFF(1u << (id & 0x1F));

    rep(REP_MAGIC, 0);
    boots = rep_get(REP_BOOTS) + 1;
    for (uint32_t i = REP_STAGE; i < REP_WORDS; i++) {
        rep(i, 0);
    }
    rep(REP_BOOTS, boots);
    rep(REP_CPU_KHZ, CPU_KHZ);
    rep(REP_EP_ID, cfg_read32_checked(1, 0, CFG_ID));
    // No PCIe Capability (0): no link status, no MPS to set, so no DMA
    cap = find_pcie_cap();
    if (cap != 0) {
        rep(REP_LINK, cfg_read32_checked(1, 0, cap + CAP_LINK_STATUS));
    }
    for (uint32_t i = 0; i < 3; i++) {
        rep(REP_CNT0_START + i, cfg_read32_checked(1, 0, CFG_EP_CNT0 + 4 * i));
    }

#ifdef INTEROP_LIVE
    (void)bar2;
    (void)bad;
    if (cap != 0) {
        pic_run(cap);
    }
    return rep_end(REP_E_NO_DMA);
#else
    if (cap != 0 && HM_ARG >= PIC_FIRST_CMD) {
        pic_run(cap);
    }

    // No BAR2 in the window (bar2 0): Burst PIO is missing, and PIO fails
    rep(REP_STAGE, STAGE_PIO);
    if (pio_runs(REP_BAR0, bar0) != 0 || bar2 == 0 || pio_runs(REP_BAR2, bar2) != 0) {
        bad |= REP_E_PIO;
    }
    bad |= (cap != 0) ? dma_all(cap) : REP_E_NO_DMA;

    for (uint32_t i = 0; i < 3; i++) {
        rep(REP_CNT0 + i, cfg_read32_checked(1, 0, CFG_EP_CNT0 + 4 * i));
    }
    return rep_end(bad);
#endif
}

// -----------------------------------------------------------------------------
// Project:     openPCIE
// Description: NLnet-sponsored open-source implementation
// Version:     1.0
// Date:        Dec 23, 2026
// -----------------------------------------------------------------------------
