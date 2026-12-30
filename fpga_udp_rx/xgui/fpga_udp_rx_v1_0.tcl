# Definitional proc to organize widgets for parameters.
proc init_gui { IPINST } {
  ipgui::add_param $IPINST -name "Component_Name"

  set Page_0 [ipgui::add_page $IPINST -name "Configuration"]

  # Network Configuration Group
  set Net_Group [ipgui::add_group $IPINST -name "Network Configuration" -parent ${Page_0}]
  ipgui::add_param $IPINST -name "LOCAL_MAC" -parent ${Net_Group}
  ipgui::add_param $IPINST -name "LOCAL_IP" -parent ${Net_Group}
  ipgui::add_param $IPINST -name "LOCAL_PORT" -parent ${Net_Group}
  ipgui::add_param $IPINST -name "SRC_PORT" -parent ${Net_Group}

  # Filtering & Optimization Group
  set Filt_Group [ipgui::add_group $IPINST -name "Filtering & Optimization" -parent ${Page_0}]
  ipgui::add_param $IPINST -name "CHECK_DST_MAC" -parent ${Filt_Group} -widget checkBox
  ipgui::add_param $IPINST -name "CHECK_DST_IP" -parent ${Filt_Group} -widget checkBox
  ipgui::add_param $IPINST -name "CHECK_SRC_PORT" -parent ${Filt_Group} -widget checkBox
  ipgui::add_param $IPINST -name "CHECK_IPV4_CSUM" -parent ${Filt_Group} -widget checkBox
  ipgui::add_param $IPINST -name "SAFE_LIVE_RECFG" -parent ${Filt_Group} -widget checkBox
}

proc update_PARAM_VALUE.LOCAL_MAC { PARAM_VALUE.LOCAL_MAC } {}
proc validate_PARAM_VALUE.LOCAL_MAC { PARAM_VALUE.LOCAL_MAC } { return true }

proc update_PARAM_VALUE.LOCAL_IP { PARAM_VALUE.LOCAL_IP } {}
proc validate_PARAM_VALUE.LOCAL_IP { PARAM_VALUE.LOCAL_IP } { return true }

proc update_PARAM_VALUE.LOCAL_PORT { PARAM_VALUE.LOCAL_PORT } {}
proc validate_PARAM_VALUE.LOCAL_PORT { PARAM_VALUE.LOCAL_PORT } { return true }

proc update_PARAM_VALUE.SRC_PORT { PARAM_VALUE.SRC_PORT } {}
proc validate_PARAM_VALUE.SRC_PORT { PARAM_VALUE.SRC_PORT } { return true }

proc update_PARAM_VALUE.CHECK_DST_MAC { PARAM_VALUE.CHECK_DST_MAC } {}
proc validate_PARAM_VALUE.CHECK_DST_MAC { PARAM_VALUE.CHECK_DST_MAC } { return true }

proc update_PARAM_VALUE.CHECK_DST_IP { PARAM_VALUE.CHECK_DST_IP } {}
proc validate_PARAM_VALUE.CHECK_DST_IP { PARAM_VALUE.CHECK_DST_IP } { return true }

proc update_PARAM_VALUE.CHECK_SRC_PORT { PARAM_VALUE.CHECK_SRC_PORT } {}
proc validate_PARAM_VALUE.CHECK_SRC_PORT { PARAM_VALUE.CHECK_SRC_PORT } { return true }

proc update_PARAM_VALUE.CHECK_IPV4_CSUM { PARAM_VALUE.CHECK_IPV4_CSUM } {}
proc validate_PARAM_VALUE.CHECK_IPV4_CSUM { PARAM_VALUE.CHECK_IPV4_CSUM } { return true }

proc update_PARAM_VALUE.SAFE_LIVE_RECFG { PARAM_VALUE.SAFE_LIVE_RECFG } {}
proc validate_PARAM_VALUE.SAFE_LIVE_RECFG { PARAM_VALUE.SAFE_LIVE_RECFG } { return true }

proc update_MODELPARAM_VALUE.LOCAL_MAC { MODELPARAM_VALUE.LOCAL_MAC PARAM_VALUE.LOCAL_MAC } {
  set_property value [get_property value ${PARAM_VALUE.LOCAL_MAC}] ${MODELPARAM_VALUE.LOCAL_MAC}
}

proc update_MODELPARAM_VALUE.LOCAL_IP { MODELPARAM_VALUE.LOCAL_IP PARAM_VALUE.LOCAL_IP } {
  set_property value [get_property value ${PARAM_VALUE.LOCAL_IP}] ${MODELPARAM_VALUE.LOCAL_IP}
}

proc update_MODELPARAM_VALUE.LOCAL_PORT { MODELPARAM_VALUE.LOCAL_PORT PARAM_VALUE.LOCAL_PORT } {
  set_property value [get_property value ${PARAM_VALUE.LOCAL_PORT}] ${MODELPARAM_VALUE.LOCAL_PORT}
}

proc update_MODELPARAM_VALUE.SRC_PORT { MODELPARAM_VALUE.SRC_PORT PARAM_VALUE.SRC_PORT } {
  set_property value [get_property value ${PARAM_VALUE.SRC_PORT}] ${MODELPARAM_VALUE.SRC_PORT}
}

proc update_MODELPARAM_VALUE.CHECK_DST_MAC { MODELPARAM_VALUE.CHECK_DST_MAC PARAM_VALUE.CHECK_DST_MAC } {
  set val [get_property value ${PARAM_VALUE.CHECK_DST_MAC}]
  set_property value [expr {$val eq "true" ? 1 : 0}] ${MODELPARAM_VALUE.CHECK_DST_MAC}
}

proc update_MODELPARAM_VALUE.CHECK_DST_IP { MODELPARAM_VALUE.CHECK_DST_IP PARAM_VALUE.CHECK_DST_IP } {
  set val [get_property value ${PARAM_VALUE.CHECK_DST_IP}]
  set_property value [expr {$val eq "true" ? 1 : 0}] ${MODELPARAM_VALUE.CHECK_DST_IP}
}

proc update_MODELPARAM_VALUE.CHECK_SRC_PORT { MODELPARAM_VALUE.CHECK_SRC_PORT PARAM_VALUE.CHECK_SRC_PORT } {
  set val [get_property value ${PARAM_VALUE.CHECK_SRC_PORT}]
  set_property value [expr {$val eq "true" ? 1 : 0}] ${MODELPARAM_VALUE.CHECK_SRC_PORT}
}

proc update_MODELPARAM_VALUE.CHECK_IPV4_CSUM { MODELPARAM_VALUE.CHECK_IPV4_CSUM PARAM_VALUE.CHECK_IPV4_CSUM } {
  set val [get_property value ${PARAM_VALUE.CHECK_IPV4_CSUM}]
  set_property value [expr {$val eq "true" ? 1 : 0}] ${MODELPARAM_VALUE.CHECK_IPV4_CSUM}
}

proc update_MODELPARAM_VALUE.SAFE_LIVE_RECFG { MODELPARAM_VALUE.SAFE_LIVE_RECFG PARAM_VALUE.SAFE_LIVE_RECFG } {
  set val [get_property value ${PARAM_VALUE.SAFE_LIVE_RECFG}]
  set_property value [expr {$val eq "true" ? 1 : 0}] ${MODELPARAM_VALUE.SAFE_LIVE_RECFG}
}