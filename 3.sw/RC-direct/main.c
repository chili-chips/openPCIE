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
//   opensource openPCIE software FSM that replaces AMD-proprietary RTL FSM
//==========================================================================

#include "pcie.h"
#ifdef INTEROP
#include "interop.h"
#endif

// Memory window the endpoint BARs are placed in: the upper 2 GB of the 32-bit
// space. BAR0 lands at its base, so the self-test address stays 0x80000000.
#define WINDOW_BASE      0x80000000
#define WINDOW_SIZE      0x80000000

// Result markers written to PCIE_RESULT
#define RESULT_PASS        0x0000FACE // data 0x6 was written and read back
#define RESULT_FAIL        0x0000DEAD // the readback did not match, or failed
#define RESULT_NO_DEVICE   0xBAD00000 // no endpoint answered the first config read
// RESULT_CFG_FAILED  0xBAD00002    a config request to the endpoint failed (pcie.h)
#define RESULT_BAR0_FAILED 0xBAD00003 // BAR0 is missing, I/O, or does not fit

int main(void) {

    wait_cycles(US2WAIT(STARTUP_US));

    uint32_t dev_id;

    if (cfg_read32(1, 0, CFG_ID, &dev_id) != CPL_STAT_SC || dev_id == 0xFFFFFFFF) {
        halt(RESULT_NO_DEVICE);
    }

    uint32_t test_addr = assign_bars(1, 0, WINDOW_BASE, WINDOW_SIZE);

    if (test_addr == 0) {
        halt(RESULT_BAR0_FAILED);
    }

    cfg_write32(1, 0, CFG_COMMAND, CMD_MEM_SPACE);

    uint32_t test_data = 0x00000006;
    uint32_t readback;

#ifdef HM_PROBE
    // Simulation only (5.sim: make HM_PROBE=1): traffic for the endpoint's
    // Data Link faults against the hard macro (5.sim/usercode/hm_probe.h)
    for (uint32_t i = 1; i <= 16; i++) {
        pcie_mem_write(test_addr + 4 * i, i);
        if (pcie_mem_read(test_addr + 4 * i, &readback) != CPL_STAT_SC || readback != i) {
            halt(RESULT_FAIL);
        }
    }
#endif

    pcie_mem_write(test_addr, test_data);

    if (pcie_mem_read(test_addr, &readback) != CPL_STAT_SC || readback != test_data) {
        halt(RESULT_FAIL);
    }
#ifdef PIO_BURST
    if (pcie_burst_test(test_addr + 0x40) != 0 || pcie_perf_test(test_addr) != 0) {
        halt(RESULT_BURST_FAILED);
    }

    // The same in BAR2, when the endpoint has a memory BAR2 placed in the
    // window: openCologne-PCIE's Burst PIO, served in hardware, next to its
    // BAR0 (PLUS_BAR2_BURSTPIO; 64-bit, as it is prefetchable). A 64-bit
    // BAR2 counts only below 4 GB: its upper DW, BAR3, must be 0. One that
    // did not fit (the pcieVHost endpoint's) is parked above 4 GB and left out
    uint32_t bar2    = cfg_read32_checked(1, 0, CFG_BAR0 + 8);
    uint32_t bar2_hi = ((bar2 & 0x7) == 0x4) ? cfg_read32_checked(1, 0, CFG_BAR0 + 12) : 0;

    bar2 = ((bar2 & 0x1) == 0 && bar2_hi == 0 && (bar2 & 0xFFFFFFF0) >= WINDOW_BASE) ?
        bar2 & 0xFFFFFFF0 : 0;
    if (bar2 != 0) {
        if (pcie_burst_test(bar2 + 0x40) != 0 || pcie_perf_test(bar2) != 0) {
            halt(RESULT_BURST_FAILED);
        }
    }
#endif
#ifdef INTEROP
    if (interop_test(test_addr, bar2) != 0) {
        halt(RESULT_INTEROP_FAILED);
    }
#endif
    halt(RESULT_PASS);
}

//--------------------------------------------------------------------------
// Revision history:
//  2026/02/01 AV - initial creation
//  2026/02/20 AV - updates based on test results on hardware
//  2026/10/06    - Completion Status checked on every request (CRS retry on
//                  config writes too), real BAR sizing, explicit byte swap
//--------------------------------------------------------------------------

// -----------------------------------------------------------------------------
// Project:     openPCIE
// Description: NLnet-sponsored open-source implementation
// Version:     1.0
// Date:        May 24, 2024
// -----------------------------------------------------------------------------
