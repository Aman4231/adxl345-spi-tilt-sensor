# 50 MHz board clock
create_clock -name MAX10_CLK1_50 -period 20.000 [get_ports {MAX10_CLK1_50}]

derive_clock_uncertainty

# Slow board pins (switches, buttons, LEDs, displays, 1 MHz SPI)
set_false_path -from [get_ports {KEY[*] SW[*] GSENSOR_SDI GSENSOR_SDO}]
set_false_path -to   [get_ports {LEDR[*] HEX0[*] HEX1[*] HEX2[*] HEX3[*] HEX4[*] HEX5[*] GSENSOR_CS_N GSENSOR_SCLK GSENSOR_SDI GSENSOR_SDO}]
