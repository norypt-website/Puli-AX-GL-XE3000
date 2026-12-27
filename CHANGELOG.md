# Changelog

## Unreleased

### Fixed
- SMS messages were stored on flash, not in RAM, from the first boot after a firmware upgrade
  until the next restart.

## 2.0.0

### Added
- RAM-only storage for the connected-device database, data use, SMS and eSIM app files.
- The system log, web server log, DNS query log and crash recorder are off.
- GL.iNet cloud access and the eSIM app are off, the hostname is not sent to networks, and the
  modem uses 4G and 5G only, also after a reconnect. Each has its own switch.
- `norypt new-identity`, `norypt check` and `norypt purge`, also in the new panel.
- A new address for joining other Wi-Fi networks at every boot.

### Security
- The panel now needs the router admin password. In 1.0 anyone on the network could read the
  identifiers, change settings and trigger changes without logging in, and a malicious website
  could do the same through DNS rebinding.
- Guessable token files in `/tmp` are gone; sessions are kept by `rpcd`.
- All setting values are validated. In 1.0 a bad `settle_delay` could hang the boot.
- The IMEI and MAC addresses are no longer written to the system log.

### Fixed
- One failing step (modem not ready, no Wi-Fi interface, missing log folder) no longer stops all
  the others.
- Boot no longer waits for cellular, which could not connect until boot had continued.
- Vanilla OpenWrt: every run ended immediately, and the panel could not work with `uhttpd`.
- The IMEI write was not retried, and the SIM region was read before the modem was ready.
- GL.iNet firmware: WAN connected with the factory MAC and only switched to the random one
  afterwards, so networks still saw the real address.
- "Randomize All" now restarts WAN so the new MAC is used.
- Boot start and dependencies survive firmware upgrades. `bash`, `shuf` and other extra packages
  are no longer needed.
- DHCP leases are really cleared, nested log files are included, and pending config changes of
  other apps are left alone.
- A radio section is never given a `macaddr`, which could disable that radio.
- `wipe_dhcp`, `cellular_timeout` and `log_history` now have an effect.
- Firmware 5.x is detected correctly.
- The panel shows errors, and boot runs appear in its history.
- The cellular reconnect restarted GL.iNet's Wi-Fi repeater instead of the modem.
- Vendor names in the OUI lists corrected from the IEEE registry; one shared prefix removed.

### Removed
- The bundled `.ipk` packages in `offline/deps/` and the first-boot hook. Nothing needs them.

### Changed
- Installing no longer triggers a run, which could cut the SSH connection halfway through.
- The package keeps `/etc/config/norypt` on upgrade and no longer edits the build host's
  `/etc/sysupgrade.conf`.
