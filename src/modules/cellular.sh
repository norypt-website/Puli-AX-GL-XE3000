#!/bin/sh
# cellular.sh — reconnect the cellular interface and wait for an address.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "${HERE}/common.sh"
. "${HERE}/detect_fw.sh"

if [ -z "${NET_WWAN}" ]; then
  norypt_log "cellular: no cellular interface configured"
  exit 1
fi
ifdown "${NET_WWAN}"
sleep 2
ifup "${NET_WWAN}" || exit 1

left=$(norypt_cfg cellular_timeout)
while [ "${left}" -gt 0 ]; do
  dev="${IF_WWAN:-$(_first_if rmnet_mhi0 wwan0 wwan1)}"
  if [ -n "${dev}" ] && ip addr show "${dev}" 2>/dev/null | grep -q 'inet6\{0,1\} '; then
    norypt_log "cellular: reconnected"
    exit 0
  fi
  sleep 1
  left=$(( left - 1 ))
done
norypt_log "cellular: no address before the timeout"
exit 1
