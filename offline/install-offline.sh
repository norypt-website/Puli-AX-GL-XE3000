#!/bin/sh
# NORYPT Privacy — installer for a local copy of the project.
# Run it on the router, from the full project folder:
#   sh /tmp/Puli-AX-GL-XE3000/offline/install-offline.sh
# It needs no internet access and installs no extra packages.
set -eu

SRC="$(cd "$(dirname "$0")/.." && pwd)/src"
MODULES="common.sh detect_fw.sh luhn.sh random_mac.sh imei-random.sh mac-random.sh \
wan-mac.sh log-wipe.sh cellular.sh run.sh setup.sh privacy.sh new-identity.sh"

put() { # <source> <destination> <mode>
  mkdir -p "$(dirname "$2")"
  cp "${SRC}/$1" "$2.new"
  chmod "$3" "$2.new"
  mv "$2.new" "$2"
}

main() {
  if [ "$(id -u)" != 0 ] || ! command -v uci >/dev/null 2>&1; then
    echo "ERROR: run this as root on the router." >&2; exit 1
  fi
  if [ ! -f "${SRC}/modules/run.sh" ]; then
    echo "ERROR: ${SRC} is missing. Copy the full project folder, not just offline/." >&2; exit 1
  fi

  echo "=== NORYPT Privacy 2.0.0 ==="
  for f in ${MODULES}; do put "modules/${f}" "/etc/norypt/${f}" 755; done
  for f in tac.db oui-wifi.db oui-wan.db; do put "db/${f}" "/etc/norypt/${f}" 644; done
  for f in index.html style.css app.js logo.png; do put "www/${f}" "/www/norypt/${f}" 644; done
  put init.d/norypt /etc/init.d/norypt 755
  put init.d/norypt-ram /etc/init.d/norypt-ram 755
  put config/norypt /etc/norypt/defaults 644
  put bin/norypt /usr/bin/norypt 755
  put hotplug.d/99-norypt-wan /etc/hotplug.d/iface/99-norypt-wan 755
  put cgi-bin/norypt.cgi /www/cgi-bin/norypt.cgi 755
  if [ ! -f /etc/config/norypt ]; then put config/norypt /etc/config/norypt 644; fi

  /etc/init.d/norypt enable
  /etc/init.d/norypt-ram enable
  sh /etc/norypt/setup.sh
  /etc/init.d/norypt-ram start

  ip=$(uci -q get network.lan.ipaddr || echo 192.168.8.1)
  echo ""
  echo "Installed. History is now kept in RAM only. Identifiers have not changed yet:"
  echo "that happens at every boot, or now with 'norypt randomize'."
  echo "Restart the router once to finish: the 3G block needs the modem to reconnect."
  echo "Older history may still be on flash. See 'norypt check' and 'norypt purge'."
  if [ "$(uci -q get norypt.settings.randomize_imei)" = 1 ]; then
    echo ""
    echo "IMEI changes are ON. If they are not clearly legal where you are, run:"
    echo "  norypt config set randomize_imei off"
  fi
  echo ""
  echo "Panel : http://${ip%%/*}/norypt/  (log in with the router admin password)"
  echo "CLI   : norypt status"
}

main "$@"
