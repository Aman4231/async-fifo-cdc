# Primary write clock (50 MHz)
create_clock -name wr_clk -period 20.000 [get_ports {MAX10_CLK1_50}]

# Derived read clock (12.5 MHz = 50 MHz / 4)
create_generated_clock -name rd_clk -source [get_ports {MAX10_CLK1_50}] -divide_by 4 [get_registers {rd_div[1]}]

derive_clock_uncertainty

# Treat write and read domains as asynchronous (guarded by Gray-code 2-FF synchronizers)
set_clock_groups -asynchronous -group {wr_clk} -group {rd_clk}

# Human I/O
set_false_path -from [get_ports {KEY[*] SW[*]}]
set_false_path -to   [get_ports {LEDR[*] HEX0[*] HEX1[*] HEX2[*] HEX3[*] HEX4[*] HEX5[*]}]
