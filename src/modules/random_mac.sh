#!/bin/sh
# random_mac.sh — MAC address generation from an OUI database.
# Source this file after common.sh to use random_mac_from_db().

random_mac_from_db() {
  local oui first nic
  oui=$(awk '!/^#/ && NF { print $1 }' "$1" | norypt_pick) || return 1
  # Clear the multicast and locally-administered bits of the first byte
  first=$(printf '%02X' $(( 0x${oui%%:*} & 0xFC )))
  nic=$(hexdump -v -n 3 -e '1/1 ":%02X"' /dev/urandom)
  [ "${#nic}" -eq 9 ] || return 1
  echo "${first}:${oui#*:}${nic}"
}
