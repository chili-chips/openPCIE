<!--
SPDX-FileCopyrightText: 2026 Chili.CHIPS

SPDX-License-Identifier: BSD-3-Clause
-->

# Models for checkrtl

[checkrtl](https://github.com/chipsalliance/uhdm2rtlil/tree/main/src/plugins/checkrtl) checks clock and reset domain crossings on RTL. A vendor primitive is a black box to it: a clock through one is lost, and a crossing into one is not seen. Here such a primitive gets a small plain-RTL model. The checker needs no change: it reads the model as it reads the rest of the design. The method and its first models come from [wireguard-fpga](https://github.com/chili-chips/wireguard-fpga/tree/main/3.build/hw_build.openXC7/checkrtl_models).

The `checkrtl` phase of [`run-lint.sh`](../run-lint.sh) puts these models in place of the black boxes, with the plugin's own pass ([`checkrtl_models`](https://github.com/chipsalliance/uhdm2rtlil/blob/main/src/plugins/checkrtl/docs/models.md)), after `read_slang` and before `hierarchy`:

```
checkrtl_models -dir checkrtl_models -one-clock-file checkrtl_models/one-clock.txt
```

It loads `<module>.sv` from `-dir` for each black box of that name, and makes a clocked shell of each block in `one-clock.txt`. Ours take precedence over the plugin's. The models are for lint only, never for synthesis or simulation.

## Models

| Block | Model | What it makes visible |
|---|---|---|
| `BUFGCTRL` | [`BUFGCTRL.sv`](BUFGCTRL.sv) | `pipe_clk` has the clocks of both inputs (125 and 250 MHz); a clock enable, or a select with `IGNORE` high, from another clock |
| `FDCE` | [`FDCE.sv`](FDCE.sv) | the reset synchronizer of `clk_rst_gen.sv`: its clock, its clear and what it samples |
| `DSP48E1` | clocked shell, [`one-clock.txt`](one-clock.txt) | any input from another clock (eduBOS5's multiplier) |

Black boxes on purpose: `BUFG` and `IBUFDS_GTE2` (the checker follows them by itself), `MMCME2_ADV` (it makes clocks). `GTPE2_CHANNEL`, `GTPE2_COMMON` and `PCIE_2_1` are hard blocks with several clocks each (`TXUSRCLK2`, `RXUSRCLK2`, `DRPCLK`; `PIPECLK`, `USERCLK`) and outputs with no clock (`RXELECIDLE`, `PLL0LOCK`, ...): a one-clock shell does not fit them, and a model needs every pin sorted by its clock. Until then, a crossing at their pins is not checked here (Vivado `report_cdc`, the cdc phase, sees them).

## With and without

x4, 2026-12-08, findings before waivers:

| | Without | With |
|---|---|---|
| Clock domains | 3 | 4 |
| `clk_250mhz` | clocks nothing (`not_a_clock`) | clocks the BUFGCTRL's flops; `pipe_clk` is the mux of 125 and 250 MHz |
| `pipe_clk` | a root of its own, named by the XDC (`not_generated`, `same_clock`) | the MMCM's two clocks, muxed |
| reset synchronizer (`FDCE`) | no clock ("cells that look like flip-flops") | checked |
| eduBOS5 multiplier (`DSP48E1`) | not checked | checked (210 flop bits) |

The crossings between `clk125` and `pipe_clk` are waived in `run-lint-waivers.txt`: the clocks come from one MMCM and are timed as synchronous; checkrtl takes the output of a clock mux for a domain of its own.

`NO_CHECKRTL_MODELS=1 bash run-lint.sh checkrtl` runs without them.

## Add a model

- **One clock:** add a line `<module> <clock port>` to `one-clock.txt`. The plugin makes a shell from the ports of the black-box stub: a flop on every input and every output.
- **Anything else:** write `<module>.sv` with the same ports and parameters. It replaces the black box of that name; nothing to register or rebuild. It needs every parameter of the stub (`bb.sv` of `run-lint.sh`), even one it does not use: read_slang gives each instance all of them, and `hierarchy` rejects one the model lacks.
- Add a case to `tests/`, with the findings expected without and with the model in its header.

A good model:

- samples every pin with the clock that samples it in the real block, and only then uses it;
- adds no synchronizer the block does not have: a crossing at its pins must stay a finding (the exception is a pin the vendor guarantees for any clock, as the selects of `BUFGCTRL`);
- crosses between its own clocks only from a flop, through two flops;
- holds a clock enable in a latch that is open while the clock is low, not in a falling-edge flop;
- leaves out everything that changes no clock and no reset, and says so in its header.

## Tests

```bash
bash run-tests.sh    # seconds: yosys with the checkrtl plugin
```

It runs each case without and with the models. "With" uses only the models of this folder (`-no-builtin`), so a model of the plugin cannot pass a test for ours. CI runs it too. `bufgctrl_select_inv` shows a limit of the checker: an inverter between the select's flop and the model's synchronizer is logic to it, as in `clk_rst_gen.sv` (`S0` is `~pipe_clk_sel`).
