#!/bin/sh
# detect_fw.sh — source this file (after common.sh) to populate FW_VERSION,
# IF_WAN, IF_WIFI_2G, IF_WIFI_5G, IF_WWAN, NET_WWAN, UCI_WIFI_2G, UCI_WIFI_5G
# and MODEM_PORT. Each value can be preset with <NAME>_OVERRIDE.
# shellcheck disable=SC2034  # variables are used by the sourcing scripts

_detect_fw() {
  local ver major minor
  ver="${MOCK_GLVERSION:-$(cat /etc/glversion 2>/dev/null)}"
  if [ -z "${ver}" ]; then echo vanilla; return; fi
  major=$(echo "${ver}" | cut -d. -f1 | tr -dc '0-9')
  minor=$(echo "${ver}" | cut -d. -f2 | tr -dc '0-9')
  if [ "${major:-0}" -gt 4 ] || { [ "${major:-0}" -eq 4 ] && [ "${minor:-0}" -ge 5 ]; }; then
    echo "v4.5+"
  else
    echo "v4"
  fi
}

# First existing network device from the list, else nothing
_first_if() {
  local i
  for i in "$@"; do
    if [ -e "/sys/class/net/${i}" ]; then echo "${i}"; return; fi
  done
}

# The access-point section (never the radio: macaddr on a wifi-device section
# selects which hardware it binds to, so writing it there disables the radio).
# $1 = GL.iNet section name, $2 = band, $3 = legacy hwmode pattern
_ap_section() {
  local s dev band
  if [ "$(uci -q get "wireless.$1")" = "wifi-iface" ]; then echo "$1"; return; fi
  for s in $(uci -q show wireless | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
    [ "$(uci -q get "wireless.${s}.mode")" = "ap" ] || continue
    dev=$(uci -q get "wireless.${s}.device")
    band=$(uci -q get "wireless.${dev}.band" || uci -q get "wireless.${dev}.hwmode")
    # shellcheck disable=SC2254  # $3 is a pattern on purpose
    case "${band}" in "$2"|$3) echo "${s}"; return ;; *) ;; esac
  done
}

# Logical cellular interface, found by protocol. The name says nothing: on
# GL.iNet firmware the modem is modem_0001 and "wwan" is the Wi-Fi repeater.
_wwan_section() {
  uci -q show network | sed -n \
    "s/^network\.\([^.=]*\)\.proto='\(qcm\|qmi\|mbim\|ncm\|3g\|modemmanager\|quectel\)'\$/\1/p" \
    | head -n 1
}

_modem_port() {
  local p
  # PCIe MHI modem (GL-XE3000 built-in Quectel) exposes AT via mhi_DUN
  for p in /dev/mhi_DUN /dev/ttyUSB2 /dev/ttyUSB1 /dev/ttyUSB0 /dev/ttyUSB3; do
    if [ -c "${p}" ]; then echo "${p}"; return; fi
  done
}

FW_VERSION=$(_detect_fw)
IF_WAN="${IF_WAN_OVERRIDE:-$(uci -q get network.wan.device || uci -q get network.wan.ifname || echo eth0)}"
# MediaTek SDK: ra0/rax0 | OpenWrt 23.05+: phyN-ap0 | older: wlanN, athN
IF_WIFI_2G="${IF_WIFI_2G_OVERRIDE:-$(_first_if ra0 phy0-ap0 wlan0 ath0)}"
IF_WIFI_5G="${IF_WIFI_5G_OVERRIDE:-$(_first_if rax0 phy1-ap0 wlan1 ath1)}"
IF_WWAN="${IF_WWAN_OVERRIDE:-$(_first_if rmnet_mhi0 wwan0 wwan1)}"
NET_WWAN="${NET_WWAN_OVERRIDE:-$(_wwan_section)}"
UCI_WIFI_2G="${UCI_WIFI_2G_OVERRIDE:-$(_ap_section wifi2g 2g '11[bgn]*')}"
UCI_WIFI_5G="${UCI_WIFI_5G_OVERRIDE:-$(_ap_section wifi5g 5g '11a*')}"
MODEM_PORT="${MODEM_PORT_OVERRIDE:-$(_modem_port)}"
