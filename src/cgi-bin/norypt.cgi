#!/bin/sh
# norypt.cgi — web panel backend.
#
# Access rules, all enforced here and not in the web server config:
#   - every action needs a login with the router's admin (root) password,
#     checked by rpcd, which also owns the session and its expiry
#   - the session id is in an HttpOnly, SameSite=Strict cookie
#   - every request must be a POST with 'Authorization: Norypt <token>', which
#     another website cannot send (uhttpd drops non-standard headers)
HERE="${NORYPT_MODULES_DIR:-/etc/norypt}"
. "${HERE}/common.sh"

COOKIE=norypt_sid
SESSION_TIMEOUT=1800
FAIL_FILE="${NORYPT_FAIL_FILE:-/var/run/norypt-login-failures}"
FAIL_MAX=8      # wrong passwords allowed per FAIL_WINDOW seconds
FAIL_WINDOW=60

# reply <status> [extra header]
reply() {
  printf 'Status: %s\r\nContent-Type: text/plain; charset=utf-8\r\n' "$1"
  printf 'Cache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\n'
  [ -n "${2:-}" ] && printf '%s\r\n' "$2"
  printf '\r\n'
}
fail() { reply "$1"; printf 'error=%s\n' "$2"; exit 0; }

# Sets BODY. The trailing x keeps the shell from stripping final newlines.
read_body() {
  norypt_in_range "${CONTENT_LENGTH:-0}" 0 512 || fail '413 Payload Too Large' too_large
  BODY=$(head -c "${CONTENT_LENGTH:-0}"; printf x)
  BODY="${BODY%x}"
}

session_get() { # <sid> <key>
  ubus -S call session get "{\"ubus_rpc_session\":\"$1\"}" 2>/dev/null \
    | jsonfilter -e "@.values.$2" 2>/dev/null
}

cookie_sid() {
  printf '%s' "${HTTP_COOKIE:-}" | tr ';' '\n' \
    | sed -n "s/^ *${COOKIE}=\([0-9a-f]\{32\}\)\$/\1/p" | head -n 1
}

# Sets SID and TOKEN, or ends the request. rpcd always has a session for
# anonymous users, so a session only counts if root logged in through here.
require_session() {
  SID=$(cookie_sid)
  [ -n "${SID}" ] || fail '401 Unauthorized' login_required
  [ "$(session_get "${SID}" username)" = root ] || fail '401 Unauthorized' login_required
  TOKEN=$(session_get "${SID}" norypt_token)
  [ -n "${TOKEN}" ] || fail '401 Unauthorized' login_required
}

recent_failures() {
  local now
  now=$(date +%s)
  awk -v n="${now}" -v w="${FAIL_WINDOW}" '$1 <= n && $1 > n - w' "${FAIL_FILE}" 2>/dev/null
}

set_cookie() { # <sid> [attributes]
  local secure=""
  [ "${HTTPS:-}" = on ] && secure="; Secure"
  echo "Set-Cookie: ${COOKIE}=$1; Path=/cgi-bin/norypt.cgi; HttpOnly; SameSite=Strict${secure}${2:-}"
}

do_login() {
  local request sid token recent
  read_body

  recent=$(recent_failures)
  if [ "$(printf '%s' "${recent}" | grep -c .)" -ge "${FAIL_MAX}" ]; then
    fail '429 Too Many Requests' too_many_attempts
  fi

  . /usr/share/libubox/jshn.sh
  json_init
  json_add_string username root
  json_add_string password "${BODY}"
  json_add_int timeout "${SESSION_TIMEOUT}"
  request=$(json_dump)
  sid=$(ubus -S call session login "${request}" 2>/dev/null | jsonfilter -e '@.ubus_rpc_session' 2>/dev/null)

  if [ -z "${sid}" ]; then
    ( umask 077; { [ -n "${recent}" ] && echo "${recent}"; date +%s; } > "${FAIL_FILE}" )
    sleep 1
    fail '403 Forbidden' wrong_password
  fi

  token=$(hexdump -v -n 16 -e '1/1 "%02x"' /dev/urandom)
  if [ "${#token}" -ne 32 ] || ! ubus call session set \
      "{\"ubus_rpc_session\":\"${sid}\",\"values\":{\"norypt_token\":\"${token}\"}}" 2>/dev/null; then
    fail '500 Internal Server Error' session_failed
  fi
  reply '200 OK' "$(set_cookie "${sid}")"
  printf 'token=%s\n' "${token}"
}

do_status() {
  local imei="" cell=disconnected busy=0
  . "${HERE}/detect_fw.sh"
  if norypt_busy; then
    busy=1   # leave the modem alone while a run is using it
  else
    imei=$(ubus call AT get_result '{"cmd":"AT+CGSN","timeout":3000}' 2>/dev/null \
      | grep -oE '[0-9]{15}' | head -n 1)
  fi
  [ -n "${IF_WWAN}" ] && ip addr show "${IF_WWAN}" 2>/dev/null | grep -q 'inet6\{0,1\} ' && cell=connected
  reply '200 OK'
  printf 'busy=%s\nimei=%s\nbssid_2g=%s\nbssid_5g=%s\nwan_mac=%s\ncellular=%s\nfw=%s\n' \
    "${busy}" "${imei:-unavailable}" \
    "$(norypt_if_mac "${IF_WIFI_2G:-none}")" "$(norypt_if_mac "${IF_WIFI_5G:-none}")" \
    "$(norypt_if_mac "${IF_WAN}")" "${cell}" "${FW_VERSION}"
}

# Runs detached: a change can restart the Wi-Fi this very request came in on,
# and must not be cut short by that. The panel follows it through 'status'.
do_run() {
  if norypt_busy; then fail '409 Conflict' busy; fi
  if [ "$1" = all ] && [ "$(norypt_cfg enabled)" != 1 ]; then
    fail '409 Conflict' switched_off
  fi
  ( trap '' HUP PIPE; exec sh "${HERE}/run.sh" "$1" ) </dev/null >/dev/null 2>&1 &
  reply '200 OK'
  printf 'ok=started\n'
}

do_set_config() {
  read_body
  norypt_valid "${BODY%%=*}" "${BODY#*=}" || fail '400 Bad Request' invalid_setting
  norypt_cfg_set "${BODY%%=*}" "${BODY#*=}" || fail '500 Internal Server Error' not_saved
  ( trap '' HUP PIPE; norypt_cfg_apply "${BODY%%=*}" ) </dev/null >/dev/null 2>&1 &
  reply '200 OK'
  printf 'ok=saved\n'
}

action="${QUERY_STRING:-}"
action="${action#action=}"
action="${action%%&*}"

# Older web server configs send /norypt/ here. The page holds no secrets.
if [ "${action}" = serve_index ]; then
  printf 'Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\nX-Frame-Options: DENY\r\n\r\n'
  cat "${NORYPT_WWW_DIR:-/www/norypt}/index.html"
  exit 0
fi

[ "${REQUEST_METHOD:-}" = POST ] || fail '405 Method Not Allowed' post_only
# A plain HTML form on another site cannot set this header
case "${HTTP_AUTHORIZATION:-}" in
  'Norypt '?*) GIVEN="${HTTP_AUTHORIZATION#Norypt }" ;;
  *) fail '403 Forbidden' bad_token ;;
esac

if [ "${action}" = login ]; then do_login; exit 0; fi

require_session
# After a page reload the cookie is still valid but the page needs the token
if [ "${action}" = token ]; then
  reply '200 OK'
  printf 'token=%s\n' "${TOKEN}"
  exit 0
fi
[ "${GIVEN}" = "${TOKEN}" ] || fail '403 Forbidden' bad_token

case "${action}" in
  logout)
    ubus call session destroy "{\"ubus_rpc_session\":\"${SID}\"}" 2>/dev/null
    reply '200 OK' "$(set_cookie x '; Max-Age=0')"
    printf 'ok=logged_out\n' ;;
  status)          do_status ;;
  randomize)       do_run all ;;
  randomize_imei)  do_run imei ;;
  randomize_mac)   do_run bssid ;;
  randomize_wan)   do_run wan ;;
  wipe_logs)       do_run wipe ;;
  set_config)      do_set_config ;;
  check)           reply '200 OK'; sh "${HERE}/privacy.sh" check ;;
  purge)
    read_body
    result=$(sh "${HERE}/privacy.sh" purge "${BODY}")
    reply '200 OK'
    echo "ok=${result}" | tr '\n' ' ' ;;
  new_identity)
    if norypt_busy; then fail '409 Conflict' busy; fi
    name=$(sh "${HERE}/new-identity.sh") || fail '500 Internal Server Error' identity_failed
    ( trap '' HUP PIPE; sleep 5; reboot ) </dev/null >/dev/null 2>&1 &
    reply '200 OK'
    printf 'ssid=%s\n' "${name}" ;;
  get_history)
    reply '200 OK'
    tail -n "$(norypt_cfg log_history)" "${NORYPT_HISTORY}" 2>/dev/null ;;
  get_config)
    reply '200 OK'
    for k in ${NORYPT_KEYS}; do printf '%s=%s\n' "${k}" "$(norypt_cfg "${k}")"; done ;;
  *) fail '400 Bad Request' unknown_action ;;
esac
