# R21 pin mapping, REV3 compatibility previously confirmed by owner.
set_property PACKAGE_PIN L14 [get_ports eth_tx_clk]
set_property PACKAGE_PIN N16 [get_ports eth_tx_ctl]
set_property PACKAGE_PIN M14 [get_ports {eth_txd[0]}]
set_property PACKAGE_PIN L15 [get_ports {eth_txd[1]}]
set_property PACKAGE_PIN M15 [get_ports {eth_txd[2]}]
set_property PACKAGE_PIN N15 [get_ports {eth_txd[3]}]
set_property PACKAGE_PIN G14 [get_ports eth_mdc]
set_property PACKAGE_PIN J15 [get_ports eth_mdio]
set_property PACKAGE_PIN L19 [get_ports eth_reset_n]
set_property PACKAGE_PIN R14 [get_ports led_n]
set pl_out [get_ports {eth_tx_clk eth_tx_ctl eth_txd[*] eth_mdc eth_mdio eth_reset_n led_n}]
set_property IOSTANDARD LVCMOS33 $pl_out
set_property DRIVE 8 $pl_out
set_property SLEW FAST [get_ports {eth_tx_clk eth_tx_ctl eth_txd[*]}]
set_property SLEW SLOW [get_ports {eth_mdc eth_mdio eth_reset_n led_n}]
set_property PULLUP true [get_ports eth_mdio]
# No RX pins, RX clock or interrupt are ports of this bitstream.
# Leave unused RX pads electrically undriven, without FPGA weak pulls changing
# the PHY's external strap resistors during reset.
set_property BITSTREAM.CONFIG.UNUSEDPIN Pullnone [current_design]
# Forwarded edge-aligned TXC. RTL8211F TX-delay strap adds sampling delay.
set core_clock [get_clocks -of_objects [get_pins -hier -filter {NAME =~ */output_phy/forward_clock/C}]]
create_generated_clock -name tx_forward -source [get_pins -hier -filter {NAME =~ */output_phy/forward_clock/C}] -divide_by 1 [get_ports eth_tx_clk]
# Datasheet Table 60 TskewT: +/-0.5ns at transmitter pins. The virtual
# +2ns sample with 1.5ns setup/hold models that source requirement.
# PCB skew is a separate, unmeasured external margin; see ARCHITECTURE.md.
create_generated_clock -name phy_tx_sample -source [get_pins -hier -filter {NAME =~ */output_phy/forward_clock/C}] -edges {1 2 3} -edge_shift {2 2 2} -master_clock $core_clock -add [get_ports eth_tx_clk]
set_output_delay -clock phy_tx_sample -max 1.5 [get_ports {eth_txd[*] eth_tx_ctl}]
set_output_delay -clock phy_tx_sample -min -1.5 [get_ports {eth_txd[*] eth_tx_ctl}]
set_output_delay -clock phy_tx_sample -clock_fall -add_delay -max 1.5 [get_ports {eth_txd[*] eth_tx_ctl}]
set_output_delay -clock phy_tx_sample -clock_fall -add_delay -min -1.5 [get_ports {eth_txd[*] eth_tx_ctl}]
# <=100ns routing vs 504ns half-MDC period and 10ns PHY setup/hold.
set_max_delay 100 -datapath_only -from $core_clock -to [get_ports {eth_mdc eth_mdio}]
# Human LED and asynchronous PHY reset have no synchronous external receiver.
set_false_path -to [get_ports {led_n eth_reset_n}]
