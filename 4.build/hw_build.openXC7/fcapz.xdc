# make FCAPZ=1: appended to the board's XDC. The JTAG clock of the
# fpgacapZero logic analyzer: the TCK of its BSCANE2 (USER1), after the BUFG
# Yosys adds. 30 MHz, above what a Xilinx Platform Cable USB II drives
# (12 MHz at most)
create_clock -period 33.333 -name fcapz_tck [get_nets g_fcapz.u_ela.g_ela_only.u_ela.jtag_clk]
