# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause

# The interop build (::interop 1, FCAPZ=1). fpgacapZero's JTAG clock: the TCK
# of its BSCANE2 (USER1), 20 MHz at most
create_clock -name fcapz_tck -period 50.000 [get_pins {g_fcapz.u_ela/u_tap_ctrl/u_bscan/TCK}]

# TCK and the design's clocks (the user clock, the PIPE clock) meet only at
# synchronizers and handshakes: fpgacapZero's, and host_mem's dbg_addr and
# dbg_arg. Not timed as related clocks; each crossing gets at most 16 ns of
# data path (one user clock at x1), so a bus lands within one sample
set_max_delay -datapath_only -from [get_clocks fcapz_tck] -to [get_clocks -of_objects [get_pins u_pcie/u_clk_rst_gen/u_mmcm/CLKOUT2]] 16.000
set_max_delay -datapath_only -from [get_clocks -of_objects [get_pins u_pcie/u_clk_rst_gen/u_mmcm/CLKOUT2]] -to [get_clocks fcapz_tck] 16.000
set_max_delay -datapath_only -from [get_clocks {clk_125mhz_x0y0 clk_125mhz_mux_x0y0 clk_250mhz_mux_x0y0}] -to [get_clocks fcapz_tck] 16.000
set_max_delay -datapath_only -from [get_clocks fcapz_tck] -to [get_clocks {clk_125mhz_x0y0 clk_125mhz_mux_x0y0 clk_250mhz_mux_x0y0}] 16.000
