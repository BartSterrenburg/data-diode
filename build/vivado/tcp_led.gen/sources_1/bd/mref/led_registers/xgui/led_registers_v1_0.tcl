# Definitional proc to organize widgets for parameters.
proc init_gui { IPINST } {
  ipgui::add_param $IPINST -name "Component_Name"
  #Adding Page
  set Page_0 [ipgui::add_page $IPINST -name "Page 0"]
  ipgui::add_param $IPINST -name "FIFO_DEPTH" -parent ${Page_0}
  ipgui::add_param $IPINST -name "HEARTBEAT_CYCLES" -parent ${Page_0}
  ipgui::add_param $IPINST -name "PHY_RESET_CYCLES" -parent ${Page_0}
  ipgui::add_param $IPINST -name "PHY_WAIT_CYCLES" -parent ${Page_0}


}

proc update_PARAM_VALUE.FIFO_DEPTH { PARAM_VALUE.FIFO_DEPTH } {
	# Procedure called to update FIFO_DEPTH when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.FIFO_DEPTH { PARAM_VALUE.FIFO_DEPTH } {
	# Procedure called to validate FIFO_DEPTH
	return true
}

proc update_PARAM_VALUE.HEARTBEAT_CYCLES { PARAM_VALUE.HEARTBEAT_CYCLES } {
	# Procedure called to update HEARTBEAT_CYCLES when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.HEARTBEAT_CYCLES { PARAM_VALUE.HEARTBEAT_CYCLES } {
	# Procedure called to validate HEARTBEAT_CYCLES
	return true
}

proc update_PARAM_VALUE.PHY_RESET_CYCLES { PARAM_VALUE.PHY_RESET_CYCLES } {
	# Procedure called to update PHY_RESET_CYCLES when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.PHY_RESET_CYCLES { PARAM_VALUE.PHY_RESET_CYCLES } {
	# Procedure called to validate PHY_RESET_CYCLES
	return true
}

proc update_PARAM_VALUE.PHY_WAIT_CYCLES { PARAM_VALUE.PHY_WAIT_CYCLES } {
	# Procedure called to update PHY_WAIT_CYCLES when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.PHY_WAIT_CYCLES { PARAM_VALUE.PHY_WAIT_CYCLES } {
	# Procedure called to validate PHY_WAIT_CYCLES
	return true
}


proc update_MODELPARAM_VALUE.FIFO_DEPTH { MODELPARAM_VALUE.FIFO_DEPTH PARAM_VALUE.FIFO_DEPTH } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.FIFO_DEPTH}] ${MODELPARAM_VALUE.FIFO_DEPTH}
}

proc update_MODELPARAM_VALUE.HEARTBEAT_CYCLES { MODELPARAM_VALUE.HEARTBEAT_CYCLES PARAM_VALUE.HEARTBEAT_CYCLES } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.HEARTBEAT_CYCLES}] ${MODELPARAM_VALUE.HEARTBEAT_CYCLES}
}

proc update_MODELPARAM_VALUE.PHY_RESET_CYCLES { MODELPARAM_VALUE.PHY_RESET_CYCLES PARAM_VALUE.PHY_RESET_CYCLES } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.PHY_RESET_CYCLES}] ${MODELPARAM_VALUE.PHY_RESET_CYCLES}
}

proc update_MODELPARAM_VALUE.PHY_WAIT_CYCLES { MODELPARAM_VALUE.PHY_WAIT_CYCLES PARAM_VALUE.PHY_WAIT_CYCLES } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.PHY_WAIT_CYCLES}] ${MODELPARAM_VALUE.PHY_WAIT_CYCLES}
}

