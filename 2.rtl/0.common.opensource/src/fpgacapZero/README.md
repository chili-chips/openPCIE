<!--
SPDX-FileCopyrightText: 2026 Chili.CHIPS

SPDX-License-Identifier: BSD-3-Clause
-->

# fpgacapZero (fcapz) RTL, vendored

The Embedded Logic Analyzer (ELA) of [fpgacapZero](https://github.com/lcapossio/fpgacapZero), Apache-2.0 ([`LICENSES/Apache-2.0.txt`](../../../../LICENSES/Apache-2.0.txt)).

- **Version:** `main` at commit `f7ad9bf` (2026-12-09), after v0.5.2; its RTL still reports 0.5.2. Since v0.5.1: a smaller ELA sequencer, comparators and burst readout, a busy bit (`STATUS[4]`) while an arm or reset crosses to the sample clock, and a probe-layout ID at `0x00F0` (0 here: unstamped).
- **Files:** the 12 its [RTL integration guide](https://github.com/lcapossio/fpgacapZero/blob/f7ad9bf/docs/04_rtl_integration.md) lists for `fcapz_ela_xilinx7`, from `rtl/` (`jtag_tap_xilinx7.v` from `rtl/jtag_tap/`), and `fcapz_build_id.vh`, which `fcapz_ela.v` includes (the guide does not list it). Unmodified.
- **Host tools:** from the same commit, `pip install "fpgacapzero @ git+https://github.com/lcapossio/fpgacapZero@f7ad9bf"`.
- **Used by:** `RC_opensource.sv`, with `make FCAPZ=1` ([how to capture](../../../README.md#on-chip-debug-fpgacapzero)).
- **Update:** copy the same files from a newer tag or commit, then build with `FCAPZ=1` and capture once on the board.
