create_clock -name board_clock -period 20.0 [get_ports MAX10_CLK1_50]
create_generated_clock -name cpu_clock -source [get_ports MAX10_CLK1_50] -divide_by 8 [get_pins {clock_divider[2]|q}]
derive_clock_uncertainty
