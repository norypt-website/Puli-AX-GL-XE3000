#!/bin/sh
# wan-mac.sh [--boot] — new MAC for the WAN port.
# --boot: runs before netifd, which then brings WAN up with the new address.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "${HERE}/common.sh"
. "${HERE}/random_mac.sh"
. "${HERE}/detect_fw.sh"

mac=$(random_mac_from_db "${WAN_DB:-${HERE}/oui-wan.db}") || exit 1

if ! uci -q get network.wan >/dev/null; then
  norypt_log "wan: no wan interface configured"
  exit 1
fi
uci set "network.wan.macaddr=${mac}" || exit 1
# If the port has its own device section, netifd takes the address from there
# and ignores the one above. GL.iNet firmware ships one with the factory MAC.
for s in $(uci -q show network | sed -n "s/^network\.\([^=]*\)\.name='${IF_WAN}'\$/\1/p"); do
  if [ "$(uci -q get "network.${s}")" = device ]; then
    uci set "network.${s}.macaddr=${mac}" || exit 1
  fi
done
uci commit network || exit 1

if [ "${1:-}" != "--boot" ]; then
  # Only WAN is restarted; a full network restart would drop cellular too
  ubus call network reload
  ifdown wan
  ip link set dev "${IF_WAN}" down 2>/dev/null
  ip link set dev "${IF_WAN}" address "${mac}" 2>/dev/null
  ip link set dev "${IF_WAN}" up 2>/dev/null
  ifup wan || { norypt_log "wan: restart failed"; exit 1; }
fi
norypt_log "wan: address changed"
