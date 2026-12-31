# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause

create_clock -name fcapz_tck -period 50.000 [get_pins -hierarchical -filter {NAME =~ *u_tap_ctrl*/TCK}]
set_clock_groups -asynchronous -group [get_clocks fcapz_tck]
