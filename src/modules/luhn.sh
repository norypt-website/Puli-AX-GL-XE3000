#!/bin/sh
# luhn.sh — Luhn check digit. Source this file to use luhn_digit().
# Usage: check=$(luhn_digit 49015420323751)  -> 8

luhn_digit() {
  local rest="$1" sum=0 double=1 d
  while [ -n "${rest}" ]; do
    d="${rest#"${rest%?}"}"
    rest="${rest%?}"
    if [ "${double}" = 1 ]; then
      d=$(( d * 2 ))
      if [ "${d}" -gt 9 ]; then d=$(( d - 9 )); fi
      double=0
    else
      double=1
    fi
    sum=$(( sum + d ))
  done
  echo $(( (10 - sum % 10) % 10 ))
}
