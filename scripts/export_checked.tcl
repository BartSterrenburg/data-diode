open_run impl_1
report_timing_summary -file $root/reports/timing.rpt
report_drc -file $root/reports/drc.rpt
report_utilization -file $root/reports/utilization.rpt
if {[llength [get_clocks phy_tx_sample]]!=1} {error "TX timing constraint missing"}
report_clock_interaction -file $root/reports/clocks.rpt
report_methodology -file $root/reports/methodology.rpt
source $root/scripts/audit_netlist.tcl
set setup [get_timing_paths -delay_type max -max_paths 1]
set hold [get_timing_paths -delay_type min -max_paths 1]
if {[llength $setup]==0 || [llength $hold]==0} {error "No timing paths"}
if {[get_property SLACK $setup]<0 || [get_property SLACK $hold]<0} {error "Timing failed"}
if {[llength [get_drc_violations -filter {SEVERITY == Error}]]>0} {error "DRC errors"}
file mkdir $root/release
set_property BITSTREAM.CONFIG.UNUSEDPIN Pullnone [current_design]
write_bitstream -force $root/build/vivado/tcp_led.runs/impl_1/system_wrapper.bit
write_hw_platform -fixed -include_bit -force -file $root/release/tcp_led.xsa
file copy -force $root/build/vivado/tcp_led.runs/impl_1/system_wrapper.bit $root/release/tcp_led.bit

file copy -force $root/build/vivado/tcp_led.gen/sources_1/bd/system/ip/system_ps7_0/ps7_init.tcl $root/release/ps7_init.tcl

puts "BUILD_PASS"
