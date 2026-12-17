set root [file normalize [file join [file dirname [info script]] ..]]
create_project sim_diode $root/build/sim -part xc7z020clg400-2 -force
add_files [glob $root/rtl/*.vhd]
add_files -fileset sim_1 [glob $root/sim/*.vhd]
set_property file_type {VHDL 2008} [get_files *.vhd]
foreach top {tb_udp_tx tb_message_source tb_led_registers tb_queue tb_text_source} {
 set_property top $top [get_filesets sim_1]
 launch_simulation
 run all
 close_sim
 set f [open $root/build/sim/sim_diode.sim/sim_1/behav/xsim/simulate.log r]
 set result [read $f];close $f
 set marker [dict get {tb_udp_tx UDP_SIM_PASS tb_message_source SOURCE_SIM_PASS tb_led_registers AXI_SIM_PASS tb_queue QUEUE_SIM_PASS tb_text_source TEXT_SIM_PASS} $top]
 if {[string first $marker $result]<0 || [string first "Failure:" $result]>=0} {error "Simulation failed: $top"}
}
puts "SIMULATIONS_FINISHED"
