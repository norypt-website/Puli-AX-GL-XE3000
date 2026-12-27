#!/bin/sh
# Tests, run inside a booted OpenWrt container (never on a real router):
#   docker run -d --rm --name norypt-test --privileged openwrt/rootfs:x86-64-23.05.5 /sbin/init
#   tar c --exclude=.git . | docker exec -i norypt-test sh -c "mkdir -p /tmp/proj; tar x -C /tmp/proj"
#   docker exec norypt-test sh /tmp/proj/tests/run.sh
# A fake modem is provided through rpcd; everything else is the real thing.
[ -f /.dockerenv ] || { echo "Refusing to run outside a container." >&2; exit 1; }
cd "$(dirname "$0")/.." || exit 1
PASS=0 FAIL=0
check() { # <name> <actual> <expected pattern>
  # shellcheck disable=SC2254
  case "$2" in
    $3) PASS=$(( PASS + 1 )); echo "ok    $1" ;;
    *)  FAIL=$(( FAIL + 1 )); echo "FAIL  $1: got '$2', wanted '$3'" ;;
  esac
}
wait_idle() { sleep 1; n=60; while norypt_busy && [ $n -gt 0 ]; do sleep 1; n=$(( n - 1 )); done; }

# --- environment: fake modem, WAN port, radios' config -----------------------
printf 'secret "1\\\nsecret "1\\\n' | passwd root >/dev/null 2>&1
mkdir -p /usr/libexec/rpcd
cat > /usr/libexec/rpcd/AT << 'MODEM'
#!/bin/sh
F=/tmp/fake-imei
[ -f $F ] || echo 490154203237518 > $F
case "$1" in
  list) echo '{"get_result":{"cmd":"x","timeout":1}}' ;;
  call)
    read -r in; cmd=$(jsonfilter -s "$in" -e '@.cmd')
    [ -e /tmp/modem-dead ] && { echo '{}'; exit 0; }
    case "$cmd" in
      'AT+EGMR=1,7,"'*) echo "$cmd" | grep -oE '[0-9]{15}' > $F; r=OK ;;
      AT+CGSN) r="$(cat $F) OK" ;;
      'AT+QNWPREFCFG="mode_pref"') r="+QNWPREFCFG: \\\"mode_pref\\\",$(cat /tmp/fake-mode 2>/dev/null || echo AUTO) OK" ;;
      'AT+QNWPREFCFG="mode_pref",'*) echo "${cmd##*,}" > /tmp/fake-mode; r=OK ;;
      AT+CIMI) r="262011234567890 OK" ;;
      *) r=OK ;;
    esac
    echo "{\"result\":\"$r\"}" ;;
esac
MODEM
chmod 755 /usr/libexec/rpcd/AT; /etc/init.d/rpcd restart; sleep 2
ip link add wantest type dummy 2>/dev/null
uci -q batch << 'UCI'
set network.wandev=device
set network.wandev.name=wantest
set network.wandev.macaddr=02:00:00:00:00:dd
set network.wan=interface
set network.wan.device=wantest
set network.wan.proto=static
set network.wan.ipaddr=10.9.9.1
set network.wan.netmask=255.255.255.0
commit network
UCI
mkdir -p /etc/oui-tertf /etc/spool/sms/incoming/bus /root/esim/db /etc/nginx/gl-conf.d /var/log/nginx /lib/upgrade/keep.d
echo oldclient > /etc/oui-tertf/client.db; echo hello > /etc/spool/sms/incoming/bus/GSM1.a
echo 490154203237518 > /root/esim/imei; echo 1.5 > /root/esim/ver; echo x > /root/esim/log.txt
echo 'client 10.0.0.2' > /etc/nginx/error.log
printf '/etc/oui-tertf/client.db\n/etc/keepme\n' > /lib/upgrade/keep.d/gl-test
printf "config main\n\toption macaddr '02:11:22:33:44:55'\n" > /etc/config/repeater
cat > /etc/init.d/esim_lpa << 'L'
#!/bin/sh /etc/rc.common
START=99
start() { :; }
stop() { :; }
L
chmod 755 /etc/init.d/esim_lpa; /etc/init.d/esim_lpa enable
cat > /etc/config/wireless << 'W'
config wifi-device 'radio0'
	option type 'mac80211'
	option band '5g'
config wifi-device 'radio1'
	option type 'mac80211'
	option band '2g'
config wifi-iface 'default_radio0'
	option device 'radio0'
	option mode 'ap'
config wifi-iface 'default_radio1'
	option device 'radio1'
	option mode 'ap'
W
ubus call network reload; sleep 1

# --- installer ----------------------------------------------------------------
rm -rf /etc/norypt /etc/config/norypt
ln -s ../init.d/norypt /etc/rc.d/S19norypt   # as left by version 1.0
sh offline/install-offline.sh > /tmp/install.log 2>&1; check "installer exits 0" $? 0
check "install changes nothing by itself" "$(cat /tmp/fake-imei)" 490154203237518
check "only one boot link" "$(ls /etc/rc.d | grep -c '^S..norypt$')" 1
check "installer is repeatable" $? 0
check "sysupgrade entries are not duplicated" "$(grep -c '/usr/bin/norypt' /etc/sysupgrade.conf)" 1
check "sysupgrade keeps both boot symlinks" "$(sysupgrade -l | grep -c 'rc.d/S.*norypt')" 2
P=/etc/norypt/privacy.sh
check "history folders in RAM" "$(grep -cE ' (/etc/oui-tertf|/etc/gl_modem_traffic|/root/esim|/etc/spool/sms) tmpfs ' /proc/mounts)" 4
printf '#!/bin/sh\n' > /etc/spool/sms/x; chmod 755 /etc/spool/sms/x; /etc/spool/sms/x
check "SMS service can run its test script" $? 0; rm -f /etc/spool/sms/x
check "old client database hidden" "$(ls /etc/oui-tertf)" ""
check "SMS folders recreated" "$(ls /etc/spool/sms/incoming)" bus
check "needed eSIM file kept, IMEI not" "$(ls /root/esim | tr '\n' ' ')" "db ver "
check "upgrade list keeps only the rest" "$(cat /lib/upgrade/keep.d/gl-test)" /etc/keepme
check "web server log discarded" "$(readlink /var/log/nginx/error.log)$(cat /etc/nginx/error.log)" /dev/null
check "system log off" "$(pgrep logd)$(ls /etc/rc.d | grep S12log)" ""
check "eSIM app off" "$(ls /etc/rc.d | grep esim_lpa)" ""
check "hostname not sent" "$(uci get network.wan.hostname)" '\*'
check "before a restart only the 3G block is missing" "$(norypt check | grep FAIL)" "FAIL Modem may fall back to 3G"
sh $P modem; norypt check > /tmp/check.txt; check "check passes" "$?$(grep FAIL /tmp/check.txt)" 0
check "check reports old files" "$(grep WARN /tmp/check.txt)" "WARN 4 old*"
norypt purge > /dev/null
check "purge deletes history, not SMS" "$(norypt check | grep WARN)" "WARN 1 old*"
norypt purge sms > /dev/null
check "purge sms" "$(norypt check | grep -c 'No old history')" 1
check "purge leaves no mounts behind" "$(grep -c '/tmp/tmp' /proc/mounts)" 0
check "purge keeps needed files" "$(cat /root/esim/ver)" 1.5
# A firmware upgrade leaves no SMS folder; the SMS service creates it later in boot
umount /etc/spool/sms; rm -rf /etc/spool/sms
printf '#!/bin/sh\n' > /etc/init.d/smstools3; chmod 755 /etc/init.d/smstools3
sh $P apply
check "SMS in RAM on the first boot after an upgrade" "$(grep -c ' /etc/spool/sms tmpfs ' /proc/mounts)" 1
rm -f /etc/init.d/smstools3
uci delete norypt.settings.block_cloud; uci commit norypt; sh /etc/norypt/setup.sh
check "upgrade adds missing settings" "$(uci get norypt.settings.block_cloud)" 1
norypt config set no_syslog off >/dev/null; sleep 1
check "system log can be switched on" "$(pgrep logd | wc -l)" 1
mkdir -p /tmp/fakebin
cat > /tmp/fakebin/wget << W
#!/bin/sh
[ "\$NORYPT_BREAK" = 1 ] && case "\$4" in *run.sh) exit 1 ;; esac
cp "$(pwd)/\${4#*/main/}" "\$3"
W
chmod 755 /tmp/fakebin/wget
rm -rf /etc/norypt
NORYPT_BREAK=1 PATH="/tmp/fakebin:$PATH" sh install.sh >/dev/null 2>&1; check "online: failed download reported" $? 1
check "online: failed download installs nothing" "$(ls /etc/norypt 2>/dev/null)" ""
PATH="/tmp/fakebin:$PATH" sh install.sh >/dev/null 2>&1; check "online installer exits 0" $? 0

. /etc/norypt/common.sh
. /etc/norypt/random_mac.sh
. /etc/norypt/luhn.sh

# --- units ---------------------------------------------------------------------
check "luhn known value" "$(luhn_digit 49015420323751)" 8
bad=0; i=0
while [ $i -lt 100 ]; do
  random_mac_from_db /etc/norypt/oui-wifi.db | grep -qE '^[0-9A-F][048C](:[0-9A-F]{2}){5}$' || bad=1
  i=$(( i + 1 ))
done
check "100 MACs well-formed, unicast, global" $bad 0
for pair in 'settle_delay=99999' 'settle_delay=-1' 'settle_delay=08' 'enabled=yes' 'imei_brand=x' 'foo=1' 'enabled=' 'on_boot=1;reboot'; do
  norypt_valid "${pair%%=*}" "${pair#*=}"; check "rejects ${pair}" $? 1
done
norypt_valid settle_delay 60; check "accepts settle_delay=60" $? 0
for v in 4.4.9=v4 4.5.0=v4.5+ 4.8.1=v4.5+ 5.0.0=v4.5+; do
  check "firmware ${v%=*}" "$(MOCK_GLVERSION=${v%=*}; . /etc/norypt/detect_fw.sh; echo "$FW_VERSION")" "${v#*=}"
done
check "cellular found by protocol, not the repeater" "$(uci -q batch << 'UCI'
set network.wwan=interface
set network.wwan.proto=dhcp
set network.modem_0001=interface
set network.modem_0001.proto=qcm
UCI
. /etc/norypt/detect_fw.sh; echo "$NET_WWAN")" modem_0001
uci revert network
check "2G section found by band" "$(. /etc/norypt/detect_fw.sh; echo "$UCI_WIFI_2G")" default_radio1

# --- runs ------------------------------------------------------------------------
norypt config set randomize_bssid off >/dev/null   # no radios in a container
norypt randomize all >/dev/null; check "randomize all" $? 0
new=$(cat /tmp/fake-imei)
check "IMEI written" "$new" "???????????????"
check "IMEI check digit" "$(luhn_digit "${new%?}")" "${new#??????????????}"
check "WAN MAC live matches config" "$(cat /sys/class/net/wantest/address)" "$(uci get network.wan.macaddr | tr A-F a-f)"
norypt randomize wan >/dev/null
check "identifiers are not in the system log" "$(logread | grep norypt | grep -cE '[0-9]{15}|([0-9A-Fa-f]{2}:){5}')" 0
touch /tmp/modem-dead
mac=$(uci get network.wan.macaddr)
norypt randomize all >/dev/null; check "dead modem: failure reported" $? 1
check "dead modem: WAN still changed" "$([ "$mac" != "$(uci get network.wan.macaddr)" ] && echo yes)" yes
check "dead modem: in history" "$(tail -n 1 /var/run/norypt-history)" "*FAILED: imei*"
rm /tmp/modem-dead
norypt config set enabled off >/dev/null
norypt randomize all 2>/dev/null; check "switched off" $? 3
norypt config set enabled on >/dev/null
norypt config set imei_brand 'x y' 2>/dev/null; check "CLI rejects bad value" $? 1
( flock -n 7; sleep 6 ) 7>/var/run/norypt.lock &
sleep 1; norypt randomize wan 2>/dev/null; check "second run refused" $? 75; wait

# --- boot path (before netifd: 'ubus list network' fails) ----------------------
norypt config set randomize_bssid on >/dev/null
mac=$(uci get network.wan.macaddr)
sh /etc/norypt/run.sh --boot; check "boot phase without radios" $? 0
mv /etc/hotplug.d/iface/99-norypt-wan /tmp/hook   # it would hide a failure
ubus call network reload; ifdown wan; sleep 1; ifup wan; sleep 2
check "boot: netifd itself uses the new WAN MAC" "$(cat /sys/class/net/wantest/address)" "$(uci get network.wan.macaddr | tr A-F a-f)"
mv /tmp/hook /etc/hotplug.d/iface/99-norypt-wan
check "boot: WAN MAC in config" "$([ "$mac" != "$(uci get network.wan.macaddr)" ] && echo yes)" yes
check "boot: BSSIDs on AP sections" "$(uci get wireless.default_radio0.macaddr)" "??:??:??:??:??:??"
check "boot: radio section untouched" "$(uci -q get wireless.radio0.macaddr)" ""
norypt config set randomize_bssid off >/dev/null

check "boot: repeater address changed" "$(uci get repeater.@main[0].macaddr | grep -v 02:11)" "??:??:??:??:??:??"
sh $P modem; check "3G block" "$?-$(cat /tmp/fake-mode)" 0-LTE:NR5G
norypt config set block_3g off >/dev/null; check "3G block can be lifted" "$(cat /tmp/fake-mode)" AUTO
norypt config set block_3g on >/dev/null
echo AUTO > /tmp/fake-mode; uci set network.celltest=interface; uci set network.celltest.proto=qcm
ACTION=ifup INTERFACE=celltest sh /etc/hotplug.d/iface/99-norypt-wan; sleep 3
check "3G block returns after a reconnect" "$(cat /tmp/fake-mode)" LTE:NR5G
norypt config set block_3g off >/dev/null; echo AUTO > /tmp/fake-mode
ACTION=ifup INTERFACE=celltest sh /etc/hotplug.d/iface/99-norypt-wan; sleep 2
check "reconnect leaves the mode alone when switched off" "$(cat /tmp/fake-mode)" AUTO
norypt config set block_3g on >/dev/null; uci revert network.celltest

# --- new identity (without the reboot) -----------------------------------------
echo key > /etc/dropbear/dropbear_rsa_host_key
name=$(sh /etc/norypt/new-identity.sh)
check "new Wi-Fi name" "$name=$(uci get wireless.default_radio1.ssid)" "WiFi-????=$name"
check "SSH host keys removed" "$(ls /etc/dropbear | grep -c host_key)" 0

# --- wipe -------------------------------------------------------------------------
mkdir -p /var/log/nginx; echo secret > /var/log/nginx/access.log
echo "1 aa:bb:cc:dd:ee:ff 10.0.0.2 phone *" > /tmp/dhcp.leases
uci set system.@system[0].hostname=pending
norypt wipe-logs; check "wipe" $? 0
check "nested log emptied" "$(cat /var/log/nginx/access.log)" ""
check "leases removed" "$(cat /tmp/dhcp.leases 2>/dev/null)" ""
check "other apps' pending config kept" "$(uci changes system | wc -l)" 1
uci revert system

# --- panel ------------------------------------------------------------------------
/etc/init.d/uhttpd restart; sleep 1
# req <action> <token> <cookie> <body> [method] — calls the CGI like a web server
req() {
  printf '%s' "$4" | env QUERY_STRING="action=$1" HTTP_AUTHORIZATION="Norypt $2" HTTP_COOKIE="$3" \
    CONTENT_LENGTH="${#4}" REQUEST_METHOD="${5:-POST}" sh /www/cgi-bin/norypt.cgi | tr -d '\r'
}
# http <action> <token> <cookie> <body> — the same through uhttpd
http() {
  { printf 'POST /cgi-bin/norypt.cgi?action=%s HTTP/1.0\r\nHost: r\r\nAuthorization: Norypt %s\r\nCookie: %s\r\nContent-Length: %s\r\n\r\n%s' \
    "$1" "$2" "$3" "${#4}" "$4"; sleep 2; } | nc 127.0.0.1 80 | tr -d '\r'
}
code() { sed -n 's/^Status: \([0-9]*\).*/\1/p' | head -n 1; }
hcode() { head -n 1 | cut -d' ' -f2; }
check "page has no token" "$(wget -qO- http://127.0.0.1/norypt/ | grep -c -i 'csrf\|norypt-token')" 0
for a in check purge new_identity status get_config set_config randomize randomize_imei wipe_logs get_history token; do
  check "no login: $a refused" "$(req $a none '' 'enabled=0' | code)" 401
done
check "anonymous rpcd session refused" "$(req status x norypt_sid=00000000000000000000000000000000 | code)" 401
check "wrong password" "$(req login none '' nope | code)" 403
res=$(req login none '' 'secret "1\')
check "right password (with quote and backslash)" "$(echo "$res" | code)" 200
check "cookie flags" "$(echo "$res" | grep -i '^set-cookie')" "*HttpOnly; SameSite=Strict*"
C=$(echo "$res" | sed -n 's/^[Ss]et-[Cc]ookie: \([^;]*\).*/\1/p'); T=$(echo "$res" | sed -n 's/^token=//p')
check "over HTTP: no login refused" "$(http status none '' '' | hcode)" 401
check "over HTTP: status with login" "$(http status "$T" "$C" '' | grep '^imei=')" "imei=???????????????"
check "over HTTP: login" "$(http login none '' 'secret "1\' | hcode)" 200
check "status" "$(req status "$T" "$C" | grep '^imei=')" "imei=???????????????"
check "panel check" "$(req check "$T" "$C" | grep -c "^PASS")" "[1-9]*"
check "wrong token refused" "$(req status nope "$C" | code)" 403
check "no Authorization header refused" "$(printf '' | env QUERY_STRING=action=status HTTP_COOKIE="$C" REQUEST_METHOD=POST sh /www/cgi-bin/norypt.cgi | code)" 403
check "GET refused" "$(req status "$T" "$C" '' GET | code)" 405
check "token after reload" "$(req token none "$C" | sed -n 's/^token=//p')" "$T"
check "set_config" "$(req set_config "$T" "$C" settle_delay=5 | code)-$(norypt_cfg settle_delay)" 200-5
check "set_config rejects bad value" "$(req set_config "$T" "$C" settle_delay=999999 | code)-$(norypt_cfg settle_delay)" 400-5
check "oversized body refused" "$(req set_config "$T" "$C" "$(head -c 600 /dev/zero | tr '\0' a)" | code)" 413
old=$(cat /tmp/fake-imei)
check "panel run starts" "$(req randomize_imei "$T" "$C" | code)" 200
check "panel reports busy" "$(req status "$T" "$C" | grep '^busy=')" busy=1
wait_idle; check "panel run finished" "$([ "$old" != "$(cat /tmp/fake-imei)" ] && echo changed)" changed
check "logout" "$(req logout "$T" "$C" | code)" 200
check "session dead after logout" "$(req status "$T" "$C" | code)" 401
i=0; while [ $i -lt 8 ]; do req login none '' nope >/dev/null; i=$(( i + 1 )); done
check "password guessing limited" "$(req login none '' 'secret "1\' | code)" 429

# --- service and uninstall -----------------------------------------------------------
/etc/init.d/norypt start; wait_idle
check "service start runs once" "$(tail -n 1 /var/run/norypt-history)" "*manual ok:*imei*"
sh uninstall.sh >/dev/null; check "uninstall" $? 0
check "uninstall restores log and eSIM app" "$(ls /etc/rc.d | grep -cE 'S12log|S99esim_lpa')" 2
check "nothing left" "$(find /etc /www /usr/bin /var/run -name '*norypt*'; grep norypt /etc/sysupgrade.conf)" ""

echo; echo "${PASS} passed, ${FAIL} failed"
[ "$FAIL" -eq 0 ]
