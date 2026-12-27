#!/bin/sh
# NORYPT Privacy — online installer. Run on the router via SSH.
# Downloads everything first, then installs, so a dropped connection cannot
# leave a half-installed system. Everything is inside main() so that a
# truncated download of this script does nothing.
set -eu

REF="${NORYPT_REF:-main}"
REPO="https://raw.githubusercontent.com/norypt-website/Puli-AX-GL-XE3000/${REF}"
FILES="offline/install-offline.sh src/config/norypt src/bin/norypt src/init.d/norypt src/init.d/norypt-ram
src/hotplug.d/99-norypt-wan src/cgi-bin/norypt.cgi
src/www/index.html src/www/style.css src/www/app.js src/www/logo.png
src/db/tac.db src/db/oui-wifi.db src/db/oui-wan.db
src/modules/common.sh src/modules/detect_fw.sh src/modules/luhn.sh
src/modules/random_mac.sh src/modules/imei-random.sh src/modules/mac-random.sh
src/modules/wan-mac.sh src/modules/log-wipe.sh src/modules/cellular.sh
src/modules/run.sh src/modules/setup.sh
src/modules/privacy.sh src/modules/new-identity.sh"

fetch() {
  if command -v curl >/dev/null 2>&1; then curl -fsSL "$1" -o "$2"; else wget -q -O "$2" "$1"; fi
}

main() {
  tmp=$(mktemp -d)
  trap 'rm -rf "${tmp}"' EXIT
  echo "Downloading..."
  for f in ${FILES}; do
    mkdir -p "${tmp}/$(dirname "${f}")"
    if ! fetch "${REPO}/${f}" "${tmp}/${f}" || [ ! -s "${tmp}/${f}" ]; then
      echo "ERROR: could not download ${f}. Nothing was installed." >&2
      exit 1
    fi
  done
  sh "${tmp}/offline/install-offline.sh"
}

main "$@"
