set root [file normalize [file join [file dirname [info script]] ..]]
open_project $root/build/vivado/tcp_led.xpr
source $root/scripts/export_checked.tcl
