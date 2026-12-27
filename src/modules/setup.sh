#!/bin/sh
# setup.sh — router integration shared by both installers and the package.
# Safe to run again; it also replaces what older versions set up.
. /etc/norypt/common.sh

# 1. Web server. The panel is static files plus a CGI that does its own access
#    control, so a stock server needs nothing; nginx gets headers and a cache rule.
if [ -d /etc/nginx/gl-conf.d ]; then
  # GL.iNet's own check: it applies the "force HTTPS" setting, not a login
  access=/usr/share/gl-ngx/oui-access.lua
  if [ -f "${access}" ]; then access="access_by_lua_file ${access};"; else access=""; fi
  # ^~ is needed: GL.iNet has a rule for all .html files that would win otherwise
  sed "s|@ACCESS@|${access}|" > /etc/nginx/gl-conf.d/norypt.conf << 'NGINX'
location ^~ /norypt/ {
    @ACCESS@
    root /www;
    index index.html;
    add_header X-Frame-Options DENY;
    add_header X-Content-Type-Options nosniff;
    add_header Cache-Control no-cache;
    add_header Content-Security-Policy "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'";
}
NGINX
  if nginx -t >/dev/null 2>&1; then
    norypt_nginx_reload
  else
    echo "WARNING: nginx rejected the panel config, removing it" >&2
    rm -f /etc/nginx/gl-conf.d/norypt.conf
  fi
  if [ ! -S /var/run/fcgiwrap.socket ]; then
    /etc/init.d/fcgiwrap enable 2>/dev/null
    /etc/init.d/fcgiwrap start 2>/dev/null
    [ -S /var/run/fcgiwrap.socket ] || echo "WARNING: fcgiwrap is not running, the panel will not work" >&2
  fi
fi

# 2. Leftovers of version 1.0: a uhttpd section type that never existed,
#    guessable token files, and its later boot link
rm -f /etc/rc.d/S19norypt
old=$(uci -q show uhttpd | sed -n "s/^\(uhttpd\.[^.]*\)\.name='norypt_redirect'\$/\1/p" | head -n 1)
if [ -n "${old}" ]; then uci delete "${old}" && uci commit uhttpd; fi
rm -f /tmp/norypt_csrf_* /etc/uci-defaults/99-norypt

# 3. Settings added by newer versions, for a config file from an older one
while read -r _ key value; do
  value="${value#\'}"; value="${value%\'}"
  uci -q get "norypt.settings.${key}" >/dev/null || uci set "norypt.settings.${key}=${value}"
done << DEFAULTS
$(grep '^[[:space:]]*option ' /etc/norypt/defaults)
DEFAULTS
uci commit norypt

# 4. Keep everything, including the boot symlinks, across firmware upgrades
touch /etc/sysupgrade.conf
sed -i '/norypt/d' /etc/sysupgrade.conf
cat >> /etc/sysupgrade.conf << 'KEEP'
/etc/norypt/
/etc/config/norypt
/etc/init.d/norypt
/etc/init.d/norypt-ram
/etc/rc.d/S09norypt-ram
/etc/rc.d/S13norypt
/etc/rc.d/K81norypt
/etc/hotplug.d/iface/99-norypt-wan
/etc/nginx/gl-conf.d/norypt.conf
/usr/bin/norypt
/www/cgi-bin/norypt.cgi
/www/norypt/
KEEP
exit 0
