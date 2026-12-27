#!/bin/sh
# run.sh — the one entry point for every change (init script, CLI and panel).
#
#   run.sh --boot                    before network starts: wipe, BSSID, WAN MAC
#   run.sh --late                    background, after boot: modem IMEI, 3G block
#   run.sh [all|imei|bssid|wan|wipe] on demand
#
# Each step runs on its own: one that fails is recorded and the rest still run.
# Exit codes: 0 ok, 1 a step failed, 2 usage, 3 switched off, 75 already running
HERE="$(cd "$(dirname "$0")" && pwd)"
. "${HERE}/common.sh"

MODE="${1:-all}"
case "${MODE}" in
  --boot|--late|all|imei|bssid|wan|wipe) ;;
  *) echo "Unknown target: ${MODE}" >&2; exit 2 ;;
esac

case "${MODE}" in
  --boot|--late|all)
    if [ "$(norypt_cfg enabled)" != 1 ]; then
      echo "NORYPT is switched off (enabled=0)" >&2
      exit 3
    fi ;;
  *) ;;
esac

exec 9>"${NORYPT_LOCK}" || exit 1
tries=3
until flock -n 9; do
  tries=$(( tries - 1 ))
  if [ "${tries}" -le 0 ]; then echo "Another NORYPT run is in progress" >&2; exit 75; fi
  sleep 1
done

ran="" failed=""
# step <name> <script> [args] — children do not inherit the lock
step() {
  local name="$1" script="$2"
  shift 2
  if sh "${HERE}/${script}" "$@" 9>&-; then
    ran="${ran} ${name}"
  else
    failed="${failed} ${name}"
    return 1
  fi
}
on() { [ "$(norypt_cfg "$1")" = 1 ]; }

wipe_enabled() {
  if on wipe_logs; then step logs log-wipe.sh logs; fi
  if on wipe_dhcp; then step dhcp log-wipe.sh dhcp; fi
}

case "${MODE}" in
  --boot)
    wipe_enabled
    if on randomize_bssid; then step bssid mac-random.sh --boot; fi
    if on randomize_wan; then step wan wan-mac.sh --boot; fi
    ;;
  --late)
    reconnect=0
    if on randomize_imei && step imei imei-random.sh --boot >/dev/null; then reconnect=1; fi
    if [ "${reconnect}" = 1 ]; then step cellular cellular.sh; fi
    # After the reconnect, which resets it on GL.iNet firmware
    if on block_3g; then step 4g5g privacy.sh modem; fi
    ;;
  all)
    if on randomize_imei; then step imei imei-random.sh; fi
    if on randomize_bssid; then step bssid mac-random.sh; fi
    if on randomize_wan; then step wan wan-mac.sh; fi
    # Last, so log lines about the previous identifiers go too
    wipe_enabled
    ;;
  imei)  step imei imei-random.sh ;;
  bssid) step bssid mac-random.sh ;;
  wan)   step wan wan-mac.sh ;;
  wipe)
    step logs log-wipe.sh logs
    if on wipe_dhcp; then step dhcp log-wipe.sh dhcp; fi
    ;;
  *) ;;
esac

label="manual"
case "${MODE}" in --*) label="boot" ;; *) ;; esac
if [ -n "${ran}${failed}" ]; then
  norypt_history "${label}${ran:+ ok:${ran}}${failed:+ FAILED:${failed}}"
fi
[ -z "${failed}" ]
