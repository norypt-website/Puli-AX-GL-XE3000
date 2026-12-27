#!/bin/sh
# NORYPT Privacy — uninstaller. Run on the router.
set -u

main() {
  echo "=== NORYPT Privacy uninstaller ==="
  /etc/init.d/norypt stop    2>/dev/null
  /etc/init.d/norypt disable 2>/dev/null
  /etc/init.d/norypt-ram disable 2>/dev/null
  [ -f /etc/norypt/privacy.sh ] && sh /etc/norypt/privacy.sh undo

  rm -rf /etc/norypt /www/norypt
  rm -f /etc/init.d/norypt /etc/init.d/norypt-ram /etc/rc.d/S??norypt /etc/rc.d/S09norypt-ram /etc/rc.d/K81norypt \
        /usr/bin/norypt /www/cgi-bin/norypt.cgi /etc/config/norypt \
        /etc/uci-defaults/99-norypt /etc/hotplug.d/iface/99-norypt-wan \
        /var/run/norypt.lock /var/run/norypt-history /var/run/norypt-login-failures /tmp/norypt_csrf_*

  # Written by version 1.0
  old=$(uci -q show uhttpd | sed -n "s/^\(uhttpd\.[^.]*\)\.name='norypt_redirect'\$/\1/p" | head -n 1)
  if [ -n "${old}" ]; then uci delete "${old}" && uci commit uhttpd; fi

  if [ -f /etc/nginx/gl-conf.d/norypt.conf ] || [ -f /etc/nginx/conf.d/norypt.conf ]; then
    rm -f /etc/nginx/gl-conf.d/norypt.conf /etc/nginx/conf.d/norypt.conf
    if nginx -t >/dev/null 2>&1; then
      nginx -s reload
    fi
  fi

  [ -f /etc/sysupgrade.conf ] && sed -i '/norypt/d' /etc/sysupgrade.conf

  echo "Removed. Restart the router to end RAM-only storage."
  echo "The last Wi-Fi and WAN MAC addresses stay in the router config"
  echo "until you reset them in the GL.iNet UI. The modem keeps its current IMEI."
}

main "$@"
