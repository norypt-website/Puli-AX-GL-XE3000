#!/bin/sh
# new-identity.sh — replace what stays the same across reboots: Wi-Fi names,
# hostname, SSH host keys and the web server certificate. The MAC addresses
# and the IMEI follow at the reboot. Prints the new Wi-Fi name. The Wi-Fi
# password is not broadcast, so it stays and you can still get in.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "${HERE}/common.sh"

new_name() { hexdump -v -n 2 -e '1/1 "%02X"' /dev/urandom; }

main="WiFi-$(new_name)" guest="WiFi-$(new_name)"
[ "${#main}" -eq 9 ] || exit 1

for s in $(uci -q show wireless | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
  [ "$(uci -q get "wireless.${s}.mode")" = ap ] || continue
  case "${s}" in
    *guest*) uci set "wireless.${s}.ssid=${guest}" ;;
    *)       uci set "wireless.${s}.ssid=${main}" ;;
  esac
done
uci commit wireless || exit 1
uci set 'system.@system[0].hostname=router' && uci commit system

# Dropbear creates missing host keys when it starts
rm -f /etc/dropbear/dropbear_*_host_key

if [ -f /etc/nginx/nginx.key ] && command -v openssl >/dev/null 2>&1; then
  d=$(mktemp -d)
  # Same subject as the stock certificate, so it does not stand out
  if openssl req -x509 -newkey rsa:2048 -nodes -days 730 -keyout "${d}/key" -out "${d}/cer" \
      -subj "/C=HK/ST=Hong Kong/L=Hong Kong/O=GLiNet/CN=console.gl-inet.com" 2>/dev/null \
      && [ -s "${d}/key" ] && [ -s "${d}/cer" ]; then
    chmod 600 "${d}/key"
    mv "${d}/key" /etc/nginx/nginx.key
    mv "${d}/cer" /etc/nginx/nginx.cer
  fi
  rm -rf "${d:?}"
fi
# uhttpd (LuCI) creates a new pair at its next start
if [ -x /usr/sbin/px5g ] || command -v openssl >/dev/null 2>&1; then
  rm -f /etc/uhttpd.crt /etc/uhttpd.key
fi
sync
echo "${main}"
