set root [file normalize [file join [file dirname [info script]] ..]]
open_checkpoint $root/build/vivado/tcp_led.runs/impl_1/system_wrapper_routed.dcp
foreach drive {8 12 16} {
 set_property DRIVE $drive [get_ports {eth_tx_clk eth_txd[*] eth_tx_ctl}]
 set setup [get_property SLACK [get_timing_paths -to [get_ports {eth_txd[*] eth_tx_ctl}] -delay_type max -max_paths 1]]
 set hold [get_property SLACK [get_timing_paths -to [get_ports {eth_txd[*] eth_tx_ctl}] -delay_type min -max_paths 1]]
 puts "DRIVE_SWEEP $drive SETUP $setup HOLD $hold"
}
