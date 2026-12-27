#!/bin/sh
# imei-random.sh [--boot] — write a new IMEI to the router's own modem.
#
# Picks a TAC from tac.db by brand and region, adds a random serial and the
# Luhn check digit, writes it, and reads it back. Prints the new IMEI.
# --boot: wait longer for the modem to appear, then let it settle.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "${HERE}/common.sh"
. "${HERE}/luhn.sh"
. "${HERE}/detect_fw.sh"

TAC_DB="${TAC_DB:-${HERE}/tac.db}"
BOOT=0
[ "${1:-}" = "--boot" ] && BOOT=1

# On GL.iNet firmware the AT port belongs to a daemon reachable over ubus
_have_ubus_at() { ubus list AT >/dev/null 2>&1; }

_wait_for_modem() {
  local left=15
  [ "${BOOT}" = 1 ] && left=120
  while [ "${left}" -gt 0 ]; do
    _have_ubus_at && return 0
    # Without GL.iNet's daemon the port is ours to use directly
    if [ "${FW_VERSION}" = vanilla ]; then
      MODEM_PORT="${MODEM_PORT_OVERRIDE:-$(_modem_port)}"
      [ -n "${MODEM_PORT}" ] && return 0
    fi
    sleep 1
    left=$(( left - 1 ))
  done
  # Older GL.iNet firmware without that daemon: fall back to the port
  MODEM_PORT="${MODEM_PORT_OVERRIDE:-$(_modem_port)}"
  [ -n "${MODEM_PORT}" ]
}

# _at <command without the AT prefix> — prints the modem's reply
_at() {
  local out pid left=5
  if _have_ubus_at; then
    ubus call AT get_result \
      "{\"cmd\":\"AT$(printf '%s' "$1" | sed 's/"/\\"/g')\",\"timeout\":5000}" 2>/dev/null
    return
  fi
  [ -n "${MODEM_PORT}" ] || return 1
  out=$(mktemp) || return 1
  command -v stty >/dev/null 2>&1 && stty -F "${MODEM_PORT}" 115200 raw -echo 2>/dev/null
  if ! { exec 3<>"${MODEM_PORT}"; } 2>/dev/null; then rm -f "${out}"; return 1; fi
  cat <&3 > "${out}" &
  pid=$!
  printf 'AT%s\r' "$1" >&3
  while [ "${left}" -gt 0 ]; do
    sleep 1
    grep -qE '^(OK|ERROR|\+CM[ES] ERROR)' "${out}" && break
    left=$(( left - 1 ))
  done
  kill "${pid}" 2>/dev/null
  wait "${pid}" 2>/dev/null
  exec 3>&-
  cat "${out}"
  rm -f "${out}"
}

_mcc_to_region() {
  case "$1" in
    2[0-9][0-9]) echo eu ;;
    302|308|31[0-6]|33[048]|34[02468]|35[02468]|36[02-68]|37[0246]) echo na ;;
    70[68]|71[0246]|72[245]|73[02468]|74[0468]) echo latam ;;
    [45][0-9][0-9]) echo asia ;;
    *) ;;
  esac
}

_resolve_region() {
  local region
  region=$(norypt_cfg imei_region)
  if [ "${region}" = auto ]; then
    region=$(_mcc_to_region "$(_at '+CIMI' | grep -oE '[0-9]{14,15}' | head -n 1 | cut -c1-3)")
  fi
  echo "${region:-$(norypt_cfg imei_default_region)}"
}

# TACs for a brand and region; 'global' entries match every region
_tac_pool() {
  awk -v B="$1" -v R="$2" '
    /^#/ || NF < 3 { next }
    (B == "all" || $2 == B) && ($3 == R || $3 == "global") { print $1 }
  ' "${TAC_DB}"
}

# Reject placeholder-looking serials: palindromes (which covers repeated
# digits) and straight runs
_is_degenerate_serial() {
  case "$1" in
    012345|123456|234567|345678|456789) return 0 ;;
    543210|654321|765432|876543|987654) return 0 ;;
    *) ;;
  esac
  echo "$1" | grep -qE '^(.)(.)(.)\3\2\1$'
}

_generate_imei() {
  local tac serial
  tac=$(_tac_pool "$(norypt_cfg imei_brand)" "$(_resolve_region)" | norypt_pick) || return 1
  while :; do
    serial=$(printf '%06d' "$(norypt_rand 1000000)") || return 1
    _is_degenerate_serial "${serial}" || break
  done
  echo "${tac}${serial}$(luhn_digit "${tac}${serial}")"
}

main() {
  local imei current attempt=0
  if ! _wait_for_modem; then
    norypt_log "imei: modem not reachable, nothing changed"
    return 1
  fi
  [ "${BOOT}" = 1 ] && sleep "$(norypt_cfg settle_delay)"

  imei=$(_generate_imei)
  if [ "${#imei}" -ne 15 ]; then
    norypt_log "imei: could not generate a value, nothing changed"
    return 1
  fi

  _at '+QCFG="IMEI/LOCK",0' >/dev/null
  while [ "${attempt}" -lt 3 ]; do
    _at "+EGMR=1,7,\"${imei}\"" >/dev/null
    current=$(_at '+CGSN' | grep -oE '[0-9]{15}' | head -n 1)
    if [ "${current}" = "${imei}" ]; then
      norypt_log "imei: changed and verified"
      echo "${imei}"
      return 0
    fi
    attempt=$(( attempt + 1 ))
    sleep 1
  done
  norypt_log "imei: the modem did not accept the new value"
  return 1
}

[ -n "${NORYPT_SOURCE_ONLY:-}" ] || main
