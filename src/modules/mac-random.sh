#!/bin/sh
# mac-random.sh [--boot] — new BSSIDs for the main 2.4 and 5 GHz access points,
# and a new address for joining other Wi-Fi networks.
# --boot: runs before netifd, so only the config is written; Wi-Fi then comes
#         up with the new addresses. Otherwise Wi-Fi is restarted.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "${HERE}/common.sh"
. "${HERE}/random_mac.sh"
. "${HERE}/detect_fw.sh"

DB="${WIFI_DB:-${HERE}/oui-wifi.db}"
BOOT=0
[ "${1:-}" = "--boot" ] && BOOT=1

# _set_ap <uci section> <interface>
_set_ap() {
  local mac
  [ -n "$1" ] || return 1
  mac=$(random_mac_from_db "${DB}") || return 1
  uci set "wireless.$1.macaddr=${mac}" || return 1
  if [ "${BOOT}" = 0 ] && [ -n "$2" ]; then
    # Some vendor drivers only take the address from the link itself
    ip link set dev "$2" down 2>/dev/null
    ip link set dev "$2" address "${mac}" 2>/dev/null
    ip link set dev "$2" up 2>/dev/null
  fi
  return 0
}

done_count=0
_set_ap "${UCI_WIFI_2G}" "${IF_WIFI_2G}" && done_count=$(( done_count + 1 ))
_set_ap "${UCI_WIFI_5G}" "${IF_WIFI_5G}" && done_count=$(( done_count + 1 ))
if [ "${done_count}" -eq 0 ]; then
  norypt_log "bssid: no access point could be changed"
  exit 1
fi
uci commit wireless || exit 1

# The address used to join other Wi-Fi networks (GL.iNet repeater). A mode set
# in the router's own settings ("random,..." or "clone,...") is left alone.
case "$(uci -q get 'repeater.@main[0].macaddr')" in
  *,*) ;;
  *)
    if uci -q get 'repeater.@main[0]' >/dev/null && mac=$(random_mac_from_db "${DB}"); then
      uci set "repeater.@main[0].macaddr=${mac}" && uci commit repeater
    fi ;;
esac

if [ "${BOOT}" = 0 ]; then
  # A reload does not pick up address changes; a full down/up does
  wifi down
  wifi up || { norypt_log "bssid: wifi restart failed"; exit 1; }
fi
norypt_log "bssid: ${done_count} access point(s) changed"
