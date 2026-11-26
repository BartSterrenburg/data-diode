# Runs against the implemented design. Fail closed on external PL inputs.
set f [open $root/reports/isolation.rpt w]
foreach p [get_ports] {
 set n [get_property NAME $p]
 if {[regexp {^(DDR_|FIXED_IO_)} $n]} {continue}
 set d [get_property DIRECTION $p]
 puts $f "$n $d"
 if {$d ne "OUT" && $n ne "eth_mdio"} {error "Unexpected PL input: $n"}
}
# MDIO must implement a tri-state output, with no input path.
set mdio_net [get_nets -segments -of_objects [get_ports eth_mdio]]
set loads [get_pins -quiet -leaf -of_objects $mdio_net -filter {DIRECTION == IN}]
if {[llength $loads]>0} {error "MDIO input loads found: $loads"}
set drivers [get_cells -of_objects [get_pins -quiet -leaf -of_objects $mdio_net -filter {DIRECTION == OUT}]]
if {[llength $drivers]!=1 || [get_property REF_NAME $drivers] ne "OBUFT"} {error "MDIO must use one output-only tri-state buffer: $drivers"}
puts $f "MDIO driver: $drivers ([get_property REF_NAME $drivers]), no input buffer."
set rx_pins {K17 K18 J14 K14 M18 M17}
foreach p [get_ports] {
 if {[lsearch -exact $rx_pins [get_property PACKAGE_PIN $p]]>=0} {error "RX pad is connected: $p"}
}
puts $f "PASS: no PL RX ports/pads; MDIO no input loads. DDR/FIXED_IO excluded (PS domain)."
puts $f "Scope: digital connectivity only; no claim about PHY analog/covert paths or reconfiguration."
close $f
puts "ISOLATION_PASS"
