<!--
SPDX-FileCopyrightText: 2026 Chili.CHIPS

SPDX-License-Identifier: BSD-3-Clause
-->

# fpgacapZero (fcapz) RTL, vendored

The Embedded Logic Analyzer (ELA) of [fpgacapZero](https://github.com/lcapossio/fpgacapZero), Apache-2.0 ([`LICENSES/Apache-2.0.txt`](../../../../LICENSES/Apache-2.0.txt)).

- **Version:** v0.5.1, commit `3e91813` (2026-11-02).
- **Files:** the 12 its [RTL integration guide](https://github.com/lcapossio/fpgacapZero/blob/v0.5.1/docs/04_rtl_integration.md) lists for `fcapz_ela_xilinx7`, from `rtl/` (`jtag_tap_xilinx7.v` from `rtl/jtag_tap/`). Unmodified.
- **Used by:** `RC_opensource.sv`, with `make FCAPZ=1` ([how to capture](../../../README.md#on-chip-debug-fpgacapzero)).
- **Update:** copy the same files from a newer tag, then build with `FCAPZ=1` and capture once on the board.
