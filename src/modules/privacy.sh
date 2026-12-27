#!/bin/sh
# privacy.sh — keep the router from recording who used it and when.
#
#   apply         put the settings into effect (runs early at every boot)
#   modem         apply the 3G block; needs a running modem
#   check         report each protection; exit 1 if one that is on is not working
#   purge [sms]   delete history that older firmware use left on flash
#   undo          give everything back to the firmware (used by the uninstaller)
HERE="$(cd "$(dirname "$0")" && pwd)"
. "${HERE}/common.sh"

on() { [ "$(norypt_cfg "$1")" = 1 ]; }
is_ram() { awk -v d="$1" '$2 == d && $3 == "tmpfs" { f = 1 } END { exit !f }' /proc/mounts; }
booted() { ubus list network >/dev/null 2>&1; }
svc() { # <service> <action>
  [ -x "/etc/init.d/$1" ] || return 0
  "/etc/init.d/$1" "$2" >/dev/null 2>&1
}

NGINX_LOG=/var/log/nginx/error.log
NGINX_FLASH_LOG=/etc/nginx/error.log
SMS_DIR=/etc/spool/sms
KEEP_D=/lib/upgrade/keep.d

# Folders that only hold history. dir|service writing to it|entries to keep
#   oui-tertf         every device that ever connected
#   gl_modem_traffic  data use per SIM
#   esim              eSIM app log and a stored IMEI
HISTORY="/etc/oui-tertf|gl_clients|
/etc/gl_modem_traffic||
/etc/vnstat|vnstat|
/root/esim|esim_lpa|ver db"

# ram_back <dir> <service> <keep> [mount option] — cover a folder with RAM. What is on flash
# below stays there, unseen, until 'purge'. Subfolders are recreated.
ram_back() {
  local dir="$1" service="$2" keep="$3" opt="${4:-noexec}" tmp k running=0
  [ -d "${dir}" ] || return 0
  is_ram "${dir}" && return 0
  if booted && [ -n "${service}" ] && svc "${service}" enabled; then
    running=1
    svc "${service}" stop
  fi
  tmp=$(mktemp -d) || return 1
  for k in ${keep}; do
    [ -e "${dir}/${k}" ] && cp -a "${dir}/${k}" "${tmp}/"
  done
  ( cd "${dir}" && find . -type d ) > "${tmp}.dirs"
  if mount -t tmpfs -o mode=0700,size=8m,nosuid,nodev,"${opt}" tmpfs "${dir}"; then
    ( cd "${dir}" && while IFS= read -r k; do mkdir -p "${k}"; done ) < "${tmp}.dirs"
    cp -a "${tmp}/." "${dir}/"
  else
    norypt_log "privacy: could not move ${dir} to RAM"
  fi
  rm -rf "${tmp:?}" "${tmp}.dirs"
  [ "${running}" = 1 ] && svc "${service}" start
  return 0
}

apply_ram() {
  local line
  mkdir -p /etc/oui-tertf /etc/gl_modem_traffic
  echo "${HISTORY}" | while IFS='|' read -r dir service keep; do
    ram_back "${dir}" "${service}" "${keep}" </dev/null
  done

  # A firmware upgrade would copy these back out of RAM into the new flash
  for line in /etc/oui-tertf /etc/gl_modem_traffic; do
    grep -rlF "${line}" "${KEEP_D}" 2>/dev/null | while IFS= read -r f; do
      sed -i "\|^${line}|d" "${f}"
    done
  done

  # GL.iNet copies the web server's error log (client addresses) to flash
  if [ -d /etc/nginx ] && [ ! -L "${NGINX_LOG}" ]; then
    mkdir -p "${NGINX_LOG%/*}"
    rm -f "${NGINX_LOG}"
    ln -s /dev/null "${NGINX_LOG}"
    booted && norypt_nginx_reload
  fi
  if [ -s "${NGINX_FLASH_LOG}" ]; then : > "${NGINX_FLASH_LOG}"; fi

  # Crash dumps: drop the last one and stop the recorder that writes to flash
  rm -f /sys/fs/pstore/* 2>/dev/null
  if grep -q '^mtdoops ' /proc/modules; then rmmod mtdoops 2>/dev/null; fi

  # DNS queries and leases
  if [ "$(uci -q get 'dhcp.@dnsmasq[0].logqueries')" = 1 ]; then
    uci set 'dhcp.@dnsmasq[0].logqueries=0' && uci commit dhcp
  fi
  case "$(uci -q get 'dhcp.@dnsmasq[0].leasefile')" in
    /tmp/*|/var/*|'') ;;
    *) uci set 'dhcp.@dnsmasq[0].leasefile=/tmp/dhcp.leases' && uci commit dhcp ;;
  esac
}

# The system log is RAM only already; this turns it off altogether.
apply_syslog() {
  local o changed=0
  for o in log_file log_ip; do
    if uci -q get "system.@system[0].${o}" >/dev/null; then
      uci delete "system.@system[0].${o}" && changed=1
    fi
  done
  [ "${changed}" = 1 ] && uci commit system
  svc log disable
  booted && svc log stop
  return 0
}

# Services that report this device to a vendor
stop_service() { svc "$1" disable; booted && svc "$1" stop; return 0; }

# Do not announce a hostname to upstream networks. A name set by hand is kept.
apply_hostname() {
  local i changed=0
  for i in wan wwan secondwan; do
    [ "$(uci -q get "network.${i}")" = interface ] || continue
    uci -q get "network.${i}.hostname" >/dev/null && continue
    uci set "network.${i}.hostname=*" && changed=1
  done
  [ "${changed}" = 1 ] && uci commit network
  return 0
}

cmd_apply() {
  if on ram_only; then apply_ram; fi
  if on ram_only && on ram_sms; then
    # Gone after a firmware upgrade; the service would create it on flash later
    if [ -x /etc/init.d/smstools3 ]; then mkdir -p "${SMS_DIR}"; fi
    ram_back "${SMS_DIR}" smstools3 "" exec
    # The SMS service runs a test script from this folder and stops if it cannot
    if grep -q " ${SMS_DIR} tmpfs [^ ]*noexec" /proc/mounts; then
      mount -o remount,exec "${SMS_DIR}"
      booted && svc smstools3 restart
    fi
  fi
  if on no_syslog; then
    apply_syslog
  elif [ -x /etc/init.d/log ] && ! svc log enabled; then
    svc log enable
    booted && svc log start
  fi
  if on block_cloud; then
    if [ "$(uci -q get 'gl-cloud.@cloud[0].enable')" = 1 ]; then
      uci set 'gl-cloud.@cloud[0].enable=0' && uci commit gl-cloud
    fi
    stop_service gl-cloud
    stop_service rtty
  fi
  if on block_esim; then
    stop_service esim_lpa
  elif [ -x /etc/init.d/esim_lpa ] && ! svc esim_lpa enabled; then
    svc esim_lpa enable
    booted && svc esim_lpa start
  fi
  if on hide_hostname; then apply_hostname; fi
  return 0
}

# --- modem: 4G/5G only -------------------------------------------------------
# 2G and 3G lack the protections that stop a fake cell tower
modem_mode() { _at '+QNWPREFCFG="mode_pref"' | grep -oE 'AUTO|[A-Z0-9]+(:[A-Z0-9]+)+|LTE|NR5G|WCDMA' | tail -n 1; }

cmd_modem() {
  local want=AUTO have
  # shellcheck disable=SC2034  # read by imei-random.sh
  NORYPT_SOURCE_ONLY=1
  . "${HERE}/imei-random.sh"
  _wait_for_modem || return 1
  have=$(modem_mode)
  [ -n "${have}" ] || return 1
  if on block_3g; then
    want=LTE:NR5G
  elif [ "${1:-}" != force ] && [ "${have}" != LTE:NR5G ]; then
    return 0   # a mode the owner picked in the router's own settings
  fi
  [ "${have}" = "${want}" ] && return 0
  _at "+QNWPREFCFG=\"mode_pref\",${want}" >/dev/null
  [ "$(modem_mode)" = "${want}" ]
}

# --- check ---------------------------------------------------------------------
# report <option> <ok 0|1> <text when fine> <text when not>
report() {
  if [ "$2" = 0 ]; then echo "PASS $3"
  elif on "$1"; then echo "FAIL $4"; BAD=1
  else echo "OFF $4"; fi
}
truth() { if "$@"; then echo 0; else echo 1; fi; }
stopped() { ! pgrep -f "$1" >/dev/null 2>&1; }

cmd_check() {
  local dir n mode name
  BAD=0
  while IFS='|' read -r dir _; do
    [ -d "${dir}" ] || continue
    case "${dir}" in
      */oui-tertf)        name="Connected-device list" ;;
      */gl_modem_traffic) name="Data use per SIM" ;;
      */vnstat)           name="Traffic statistics" ;;
      */esim)             name="eSIM app data" ;;
      *)                  name="${dir}" ;;
    esac
    report ram_only "$(truth is_ram "${dir}")" "${name}: in RAM" "${name}: on flash"
  done << LIST
${HISTORY}
LIST
  if [ -d "${SMS_DIR}" ]; then
    report ram_sms "$(truth is_ram "${SMS_DIR}")" "SMS messages: in RAM" "SMS messages: on flash"
  fi
  if [ -d /etc/nginx ]; then
    report ram_only "$(truth test -L "${NGINX_LOG}" -a ! -s "${NGINX_FLASH_LOG}")" \
      "Web server log is off" "Web server log is kept"
  fi
  report ram_only "$(truth test "$(uci -q get 'dhcp.@dnsmasq[0].logqueries')" != 1)" \
    "DNS queries are not logged" "DNS queries are logged"
  report ram_only "$(if grep -q '^mtdoops ' /proc/modules; then echo 1; else echo 0; fi)" \
    "Crash recorder is off" "Crash recorder writes to flash"
  report no_syslog "$(truth stopped '^/sbin/logd')" "System log is off" "System log is on (in RAM)"
  if [ -f /etc/config/gl-cloud ]; then
    report block_cloud "$(truth stopped '/usr/bin/gl-cloud|/usr/sbin/rtty')" \
      "Vendor cloud access is off" "Vendor cloud access is running"
  fi
  if [ -f /etc/init.d/esim_lpa ]; then
    report block_esim "$(truth stopped '/usr/bin/lpa_')" "eSIM app is off" "eSIM app is running"
  fi
  if [ "$(uci -q get network.wan)" = interface ]; then
    report hide_hostname "$(truth test "$(uci -q get network.wan.hostname)" = '*')" \
      "Hostname is not sent to networks" "Hostname is sent to networks"
  fi
  # shellcheck disable=SC2034
  NORYPT_SOURCE_ONLY=1
  . "${HERE}/imei-random.sh"
  if _have_ubus_at && ! norypt_busy; then
    mode=$(modem_mode)
    case "${mode}" in
      '') ;;
      LTE:NR5G|LTE|NR5G) echo "PASS Modem uses 4G and 5G only" ;;
      *) report block_3g 1 "" "Modem may fall back to 3G" ;;
    esac
  fi
  n=$(leftovers | grep -c .)
  if [ "${n}" -gt 0 ]; then
    echo "WARN ${n} old history files still on flash: run 'norypt purge'"
  else
    echo "PASS No old history on flash"
  fi
  return "${BAD}"
}

# --- purge ---------------------------------------------------------------------
# A plain bind mount of / shows what the RAM folders are covering
below() { # <command> [args] — runs it with ROOT set
  ROOT=$(mktemp -d) || return 1
  if ! mount -o bind / "${ROOT}"; then rmdir "${ROOT}"; return 1; fi
  "$@"
  umount "${ROOT}" && rmdir "${ROOT}"
}
list_history() {
  local dir keep k f
  while IFS='|' read -r dir _ keep; do
    # Only below RAM: anything else is in use by a service
    is_ram "${dir}" && [ -d "${ROOT}${dir}" ] || continue
    find "${ROOT}${dir}" -type f | while IFS= read -r f; do
      k="${f#"${ROOT}${dir}"/}"
      case " ${keep} " in *" ${k%%/*} "*) ;; *) echo "${f}" ;; esac
    done
  done << LIST
${HISTORY}
LIST
  for f in /root/.ash_history /root/.bash_history /root/.lua_history "${NORYPT_DIR}/history.log"; do
    if [ -f "${ROOT}${f}" ]; then echo "${ROOT}${f}"; fi
  done
}
list_sms() { if is_ram "${SMS_DIR}" && [ -d "${ROOT}${SMS_DIR}" ]; then find "${ROOT}${SMS_DIR}" -type f; fi; }
list_all() { list_history; list_sms; }
leftovers() { below list_all; }

delete_listed() { # <lister>
  "$1" | while IFS= read -r f; do rm -f "${f}" && echo x; done | grep -c x
}
cmd_purge() {
  echo "$(below delete_listed list_history) history file(s) deleted"
  if [ "${1:-}" = sms ]; then
    echo "$(below delete_listed list_sms) SMS file(s) deleted"
  fi
  sync
}

cmd_undo() {
  local f i
  svc log enable; svc log start
  if [ -x /etc/init.d/esim_lpa ]; then svc esim_lpa enable; fi
  if [ -x /etc/init.d/gl-cloud ]; then svc gl-cloud enable; fi
  if [ -L "${NGINX_LOG}" ]; then rm -f "${NGINX_LOG}"; norypt_nginx_reload; fi
  for f in "${KEEP_D}"/*; do
    if [ -f "/rom${f}" ]; then cp "/rom${f}" "${f}"; fi
  done
  for i in wan wwan secondwan; do
    if [ "$(uci -q get "network.${i}.hostname")" = '*' ]; then uci delete "network.${i}.hostname"; fi
  done
  uci commit network
  norypt_cfg_set block_3g 0 && cmd_modem force
}

case "${1:-}" in
  apply) cmd_apply ;;
  modem) cmd_modem "${2:-}" ;;
  check) cmd_check ;;
  purge) cmd_purge "${2:-}" ;;
  undo)  cmd_undo ;;
  *) echo "Usage: privacy.sh apply|modem|check|purge [sms]|undo" >&2; exit 2 ;;
esac
