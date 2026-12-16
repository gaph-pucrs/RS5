# KR260 PMOD1 (J2), same jumper wiring as the SoC prototype.
# The PS supplies the pl_clk0 timing constraint.
set_property -dict {PACKAGE_PIN H12 IOSTANDARD LVCMOS33} [get_ports pmod_uart_tx]
set_property -dict {PACKAGE_PIN B10 IOSTANDARD LVCMOS33 PULLUP TRUE} [get_ports pmod_uart_rx]
