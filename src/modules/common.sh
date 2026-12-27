#!/bin/sh
# common.sh — shared helpers. Source this file; it runs nothing by itself.
# Everything here works with the BusyBox tools in a stock OpenWrt image.
# shellcheck disable=SC2034  # variables are used by the sourcing scripts

NORYPT_DIR="${NORYPT_MODULES_DIR:-/etc/norypt}"
# In RAM: when identifiers changed is nobody else's business
NORYPT_HISTORY="${NORYPT_HISTORY_FILE:-/var/run/norypt-history}"
NORYPT_LOCK="${NORYPT_LOCK_FILE:-/var/run/norypt.lock}"
NORYPT_PRIVACY_KEYS="ram_only ram_sms no_syslog hide_hostname block_cloud block_esim block_3g"
NORYPT_KEYS="enabled on_boot randomize_imei randomize_bssid randomize_wan \
${NORYPT_PRIVACY_KEYS} wipe_logs wipe_dhcp settle_delay cellular_timeout log_history \
imei_brand imei_region imei_default_region"

# Never pass identifiers (IMEI, IMSI, MAC) to this function: syslog can be
# forwarded or saved, and the point of the tool is not to leave a trail.
norypt_log() { logger -t norypt "$*" 2>/dev/null || true; }

# norypt_in_range <value> <min> <max> — plain decimal, no sign, no leading zero
norypt_in_range() {
  case "$1" in
    0) ;;
    ''|0*|*[!0-9]*|?????*) return 1 ;;
    *) ;;
  esac
  [ "$1" -ge "$2" ] && [ "$1" -le "$3" ]
}

# norypt_valid <key> <value> — the only place that knows which settings exist
norypt_valid() {
  case "$1" in
    enabled|randomize_imei|randomize_bssid|randomize_wan|wipe_logs|wipe_dhcp|on_boot|\
    ram_only|ram_sms|no_syslog|hide_hostname|block_cloud|block_esim|block_3g)
      case "$2" in 0|1) return 0 ;; *) return 1 ;; esac ;;
    settle_delay)     norypt_in_range "$2" 0 60 ;;
    cellular_timeout) norypt_in_range "$2" 0 600 ;;
    log_history)      norypt_in_range "$2" 1 100 ;;
    imei_brand)
      case "$2" in all|apple|samsung|xiaomi|motorola) return 0 ;; *) return 1 ;; esac ;;
    imei_region)
      case "$2" in auto|na|eu|asia|latam|global) return 0 ;; *) return 1 ;; esac ;;
    imei_default_region)
      case "$2" in na|eu|asia|latam|global) return 0 ;; *) return 1 ;; esac ;;
    *) return 1 ;;
  esac
}

# norypt_cfg <key> — stored value, or a safe default if missing or invalid.
# Switches default to off, so a lost config file never changes anything.
norypt_cfg() {
  local v
  v=$(uci -q get "norypt.settings.$1" 2>/dev/null)
  if norypt_valid "$1" "${v}"; then echo "${v}"; return 0; fi
  case "$1" in
    settle_delay)        echo 3 ;;
    cellular_timeout)    echo 60 ;;
    log_history)         echo 10 ;;
    imei_brand)          echo all ;;
    imei_region)         echo auto ;;
    imei_default_region) echo eu ;;
    *)                   echo 0 ;;
  esac
}

# norypt_cfg_set <key> <value>
norypt_cfg_set() {
  norypt_valid "$1" "$2" || return 1
  uci -q get norypt.settings >/dev/null 2>&1 || uci set norypt.settings=norypt || return 1
  uci set "norypt.settings.$1=$2" && uci commit norypt
}

# norypt_cfg_apply <key> — put a changed privacy setting into effect now
norypt_cfg_apply() {
  case " ${NORYPT_PRIVACY_KEYS} " in
    *" $1 "*) ;;
    *) return 0 ;;
  esac
  [ "$(norypt_cfg enabled)" = 1 ] || return 0
  if [ "$1" = block_3g ]; then
    sh "${NORYPT_DIR}/privacy.sh" modem force
  else
    sh "${NORYPT_DIR}/privacy.sh" apply
  fi
}

# norypt_history <text> — append one event, keep the newest 100
norypt_history() {
  local tmp="${NORYPT_HISTORY}.tmp"
  {
    [ -f "${NORYPT_HISTORY}" ] && tail -n 99 "${NORYPT_HISTORY}"
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
  } > "${tmp}" && mv "${tmp}" "${NORYPT_HISTORY}"
}

# norypt_busy — true while a run holds the lock
norypt_busy() {
  [ -e "${NORYPT_LOCK}" ] || return 1
  ! ( flock -s -n 8 ) 8<"${NORYPT_LOCK}"
}

# norypt_rand <n> — random integer from 0 to n-1, from the kernel CSPRNG
norypt_rand() {
  local r
  r=$(hexdump -v -n 4 -e '1/4 "%u"' /dev/urandom)
  [ -n "${r}" ] || return 1
  echo $(( r % $1 ))
}

# norypt_pick — print one random line of stdin
norypt_pick() {
  local lines count n
  lines=$(cat)
  [ -n "${lines}" ] || return 1
  count=$(printf '%s\n' "${lines}" | wc -l)
  n=$(norypt_rand "${count}") || return 1
  printf '%s\n' "${lines}" | sed -n "$(( n + 1 ))p"
}

# GL.iNet's nginx init script has no reload: it reports success and does nothing
norypt_nginx_reload() {
  nginx -s reload >/dev/null 2>&1 || /etc/init.d/nginx restart >/dev/null 2>&1
}

norypt_if_mac() { cat "/sys/class/net/$1/address" 2>/dev/null || echo unavailable; }
