#!/bin/sh
# log-wipe.sh [logs|dhcp|all] — clear volatile logs and/or DHCP leases.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "${HERE}/common.sh"

_wipe_logs() {
  local d
  for d in "${NORYPT_VARLOG:-/var/log}" "${NORYPT_TMPLOG:-/tmp/log}"; do
    [ -d "${d}" ] || continue
    # Truncate instead of delete: daemons keep their log files open, and would
    # go on filling a deleted file that nobody can see or clear.
    find "${d}/" -type f -exec sh -c 'for f; do : > "$f"; done' _ {} +
  done
  # logd keeps the system log in memory; restarting it empties the buffer
  d="${NORYPT_LOG_INIT:-/etc/init.d/log}"
  if "${d}" enabled 2>/dev/null; then "${d}" restart >/dev/null 2>&1; fi
  return 0
}

_wipe_dhcp() {
  local f init="${NORYPT_DNSMASQ_INIT:-/etc/init.d/dnsmasq}"
  f=$(uci -q get 'dhcp.@dnsmasq[0].leasefile' || echo /tmp/dhcp.leases)
  [ -s "${f}" ] || return 0
  # dnsmasq holds the leases in memory and would write them straight back
  "${init}" stop >/dev/null 2>&1
  rm -f "${f}"
  "${init}" start >/dev/null 2>&1
}

rc=0
case "${1:-all}" in logs|all) _wipe_logs || rc=1 ;; *) ;; esac
case "${1:-all}" in dhcp|all) _wipe_dhcp || rc=1 ;; *) ;; esac
exit "${rc}"
