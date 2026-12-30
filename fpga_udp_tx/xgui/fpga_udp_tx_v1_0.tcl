# Definitional proc to organize widgets for parameters.
proc init_gui { IPINST } {
  ipgui::add_param $IPINST -name "Component_Name"

  set Page_0 [ipgui::add_page $IPINST -name "Configuration"]

  # Network Configuration Group
  set Net_Group [ipgui::add_group $IPINST -name "Network Configuration" -parent ${Page_0}]
  ipgui::add_param $IPINST -name "SRC_MAC" -parent ${Net_Group}
  ipgui::add_param $IPINST -name "SRC_IP" -parent ${Net_Group}
  ipgui::add_param $IPINST -name "SRC_PORT" -parent ${Net_Group}
  ipgui::add_param $IPINST -name "DST_PORT" -parent ${Net_Group}

  # Buffer & Optimization Group
  set Buf_Group [ipgui::add_group $IPINST -name "Buffer & Optimization" -parent ${Page_0}]
  ipgui::add_param $IPINST -name "MAX_WORDS" -parent ${Buf_Group}
  ipgui::add_param $IPINST -name "LOG2_SLOTS" -parent ${Buf_Group}
  ipgui::add_param $IPINST -name "SAFE_LIVE_RECFG" -parent ${Buf_Group} -widget checkBox
  ipgui::add_param $IPINST -name "ENABLE_UDP_CSUM" -parent ${Buf_Group} -widget checkBox
}

proc update_PARAM_VALUE.SRC_MAC { PARAM_VALUE.SRC_MAC } {}
proc validate_PARAM_VALUE.SRC_MAC { PARAM_VALUE.SRC_MAC } { return true }

proc update_PARAM_VALUE.SRC_IP { PARAM_VALUE.SRC_IP } {}
proc validate_PARAM_VALUE.SRC_IP { PARAM_VALUE.SRC_IP } { return true }

proc update_PARAM_VALUE.SRC_PORT { PARAM_VALUE.SRC_PORT } {}
proc validate_PARAM_VALUE.SRC_PORT { PARAM_VALUE.SRC_PORT } { return true }

proc update_PARAM_VALUE.DST_PORT { PARAM_VALUE.DST_PORT } {}
proc validate_PARAM_VALUE.DST_PORT { PARAM_VALUE.DST_PORT } { return true }

proc update_PARAM_VALUE.MAX_WORDS { PARAM_VALUE.MAX_WORDS } {}
proc validate_PARAM_VALUE.MAX_WORDS { PARAM_VALUE.MAX_WORDS } { return true }

proc update_PARAM_VALUE.LOG2_SLOTS { PARAM_VALUE.LOG2_SLOTS } {}
proc validate_PARAM_VALUE.LOG2_SLOTS { PARAM_VALUE.LOG2_SLOTS } { return true }

proc update_PARAM_VALUE.SAFE_LIVE_RECFG { PARAM_VALUE.SAFE_LIVE_RECFG } {}
proc validate_PARAM_VALUE.SAFE_LIVE_RECFG { PARAM_VALUE.SAFE_LIVE_RECFG } { return true }

proc update_PARAM_VALUE.ENABLE_UDP_CSUM { PARAM_VALUE.ENABLE_UDP_CSUM } {}
proc validate_PARAM_VALUE.ENABLE_UDP_CSUM { PARAM_VALUE.ENABLE_UDP_CSUM } { return true }

proc update_MODELPARAM_VALUE.SRC_MAC { MODELPARAM_VALUE.SRC_MAC PARAM_VALUE.SRC_MAC } {
  set_property value [get_property value ${PARAM_VALUE.SRC_MAC}] ${MODELPARAM_VALUE.SRC_MAC}
}

proc update_MODELPARAM_VALUE.SRC_IP { MODELPARAM_VALUE.SRC_IP PARAM_VALUE.SRC_IP } {
  set_property value [get_property value ${PARAM_VALUE.SRC_IP}] ${MODELPARAM_VALUE.SRC_IP}
}

proc update_MODELPARAM_VALUE.SRC_PORT { MODELPARAM_VALUE.SRC_PORT PARAM_VALUE.SRC_PORT } {
  set_property value [get_property value ${PARAM_VALUE.SRC_PORT}] ${MODELPARAM_VALUE.SRC_PORT}
}

proc update_MODELPARAM_VALUE.DST_PORT { MODELPARAM_VALUE.DST_PORT PARAM_VALUE.DST_PORT } {
  set_property value [get_property value ${PARAM_VALUE.DST_PORT}] ${MODELPARAM_VALUE.DST_PORT}
}

proc update_MODELPARAM_VALUE.MAX_WORDS { MODELPARAM_VALUE.MAX_WORDS PARAM_VALUE.MAX_WORDS } {
  set_property value [get_property value ${PARAM_VALUE.MAX_WORDS}] ${MODELPARAM_VALUE.MAX_WORDS}
}

proc update_MODELPARAM_VALUE.LOG2_SLOTS { MODELPARAM_VALUE.LOG2_SLOTS PARAM_VALUE.LOG2_SLOTS } {
  set_property value [get_property value ${PARAM_VALUE.LOG2_SLOTS}] ${MODELPARAM_VALUE.LOG2_SLOTS}
}

proc update_MODELPARAM_VALUE.SAFE_LIVE_RECFG { MODELPARAM_VALUE.SAFE_LIVE_RECFG PARAM_VALUE.SAFE_LIVE_RECFG } {
  set val [get_property value ${PARAM_VALUE.SAFE_LIVE_RECFG}]
  set_property value [expr {$val eq "true" ? 1 : 0}] ${MODELPARAM_VALUE.SAFE_LIVE_RECFG}
}

proc update_MODELPARAM_VALUE.ENABLE_UDP_CSUM { MODELPARAM_VALUE.ENABLE_UDP_CSUM PARAM_VALUE.ENABLE_UDP_CSUM } {
  set val [get_property value ${PARAM_VALUE.ENABLE_UDP_CSUM}]
  set_property value [expr {$val eq "true" ? 1 : 0}] ${MODELPARAM_VALUE.ENABLE_UDP_CSUM}
}