<div align="center">

<img src="logo/norypt-icon-512_No_background.png" alt="NORYPT" width="180" />

# NORYPT Privacy for Puli AX

**Network-identifier privacy for the GL.iNet Puli AX (GL-XE3000) travel router**

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Platform: OpenWrt](https://img.shields.io/badge/platform-OpenWrt%20%2F%20GL.iNet-1f6feb.svg)](#supported-hardware)
[![Hardware: GL-XE3000](https://img.shields.io/badge/hardware-GL--XE3000-3fb950.svg)](#supported-hardware)

</div>

---

> [!IMPORTANT]
> **Read the [Legal Notice](#legal-notice) before installing.** Changing a cellular modem's IMEI
> is restricted by law in some countries. You are responsible for checking and following the
> laws of the country you live in and every country you take the router to. If it is not clearly
> legal where you are, keep IMEI changes switched off (`norypt config set randomize_imei off`).

NORYPT Privacy is an open-source OpenWrt add-on for the GL.iNet Puli AX (GL-XE3000), a router
you own. It cuts down on long-term passive tracking of the router by giving it fresh network
identifiers. Public Wi-Fi operators, hotel and venue networks and other third parties often log
these identifiers to recognise the same device from one session to the next.

On each boot, or when you ask it to, NORYPT can:

- give the router's own Wi-Fi access points new **BSSIDs** (Wi-Fi MAC addresses)
- give the WAN port a new **MAC address**
- give the router's own built-in modem a new **IMEI**, only where that is lawful (see the [Legal Notice](#legal-notice))
- clear the router's **volatile logs and DHCP leases**

It also stops the router from keeping a record of who used it: the connected-device database,
SMS messages, web server log and eSIM app log stay in **RAM only** and are gone after a restart,
and the system log is off.

It installs as a normal OpenWrt service with a local web panel, a command-line tool and an
offline installer. Nothing runs in the cloud and it makes no outbound connections.

This is the same idea as the MAC-address randomization that iOS, Android, Windows and macOS
already do on Wi-Fi, applied to a travel router.

---

## Table of Contents

1. [Legal Notice](#legal-notice)
2. [Acceptable Use](#acceptable-use)
3. [Features](#features)
4. [Supported Hardware](#supported-hardware)
5. [Installation — Online](#installation--online)
6. [Installation — Offline](#installation--offline)
7. [Web Panel](#web-panel)
8. [CLI Reference](#cli-reference)
9. [Configuration](#configuration)
10. [How It Works](#how-it-works)
11. [Project Structure](#project-structure)
12. [Security Notes](#security-notes)
13. [Uninstall](#uninstall)
14. [Disclaimer and Trademarks](#disclaimer-and-trademarks)
15. [License](#license)

---

## Legal Notice

**IMEI changes.** Many jurisdictions regulate or restrict changing a mobile device's IMEI.
Examples include the United Kingdom (Mobile Telephones (Re-programming) Act 2002) and
India (Telecommunications Act 2023). Other countries have similar rules, and carriers' terms of
service often do not allow it. This feature is provided for **research, testing and personal
privacy only, and only where the law allows it**. If you are not sure, switch it off:

```sh
norypt config set randomize_imei off
```

**MAC address / BSSID changes.** Changing your own device's MAC address is legal in most places
and is built into all modern operating systems. Some networks' terms of use may still forbid it.

**Your responsibility.** By installing or using this software you confirm that:

- you own the router, or have the owner's permission, to change it;
- you will follow all laws and regulations that apply to you, and your mobile carrier's terms;
- you will use it only as described under [Acceptable Use](#acceptable-use).

The authors give no legal advice and accept no liability for how the software is used. If in doubt, talk to a
qualified lawyer in your jurisdiction.

---

## Acceptable Use

NORYPT is a **privacy** tool for hardware **you own**. Use it only:

- on a router you own, or are authorized to configure;
- in line with the laws that apply to you and the terms of your carrier and any network you use;
- with identifiers it generates for your own device, never another person's.

Contributions must follow the same rules. Issues or pull requests outside this scope will be
closed.

---

## Features

| Capability | Description |
|---|---|
| **Wi-Fi BSSID randomization** | Gives the router's 2.4 GHz and 5 GHz access points new unicast MAC addresses, using common chipset vendor prefixes (OUIs). Covers the main 2.4 and 5 GHz networks, not guest networks, and the address used to join other Wi-Fi networks. |
| **WAN MAC randomization** | Sets a new MAC on the WAN port before DHCP runs. A hotplug hook corrects it if other firmware components reset it. |
| **Modem IMEI change (opt-out)** | Builds a correctly formatted, Luhn-valid IMEI for the router's built-in modem. You can choose the device brand and region. **Only use it where it is lawful.** You can switch it off in the panel or the CLI. |
| **Log clearing** | Clears the router's own volatile logs (`/var/log`, `/tmp/log`), and DHCP leases, and restarts the syslog service to empty its memory buffer. |
| **RAM-only history** | Connected devices, data use per SIM, SMS, and eSIM app files are kept in RAM. The web server log, crash dumps and DNS query log are off. Firmware upgrades no longer copy the device database along. |
| **No system log** | The system log is off. It can be switched on for troubleshooting and is then in RAM only. |
| **No reporting** | GL.iNet cloud access and the eSIM app are off, and the hostname is not sent to networks the router joins. |
| **4G and 5G only** | Blocks the fallback to 3G, which protects less well against fake cell towers. Applied again after every cellular connection, which pauses data for about 20 seconds. |
| **New identity** | One action replaces the Wi-Fi names, hostname, SSH host keys and web certificate, then restarts with new addresses. The Wi-Fi password stays. |
| **Protection check** | `norypt check` and the panel test every protection on the running system. |
| **Runs at boot** | New Wi-Fi and WAN MACs are set at `START=13`, before the Wi-Fi and network services. The IMEI is changed in the background once the modem is ready, followed by a cellular reconnect. The modem may register with its previous IMEI before that. |
| **Local web panel** | `http://192.168.8.1/norypt/` shows status and lets you toggle features, randomize by hand and see recent events. Needs the router admin password. |
| **CLI tool** | `norypt status / randomize / wipe-logs / config / service / version`. |
| **Survives firmware upgrades** | Adds its files and boot links to `/etc/sysupgrade.conf`. It needs no extra packages, so nothing is missing after an upgrade. |
| **Online and offline install** | One-command install over SSH, or a fully offline install from a copy of this folder. |
| **Web server auto-detection** | Works with `uhttpd` (vanilla OpenWrt) and `nginx + fcgiwrap` (GL.iNet firmware 4.x). |

---

## Supported Hardware

| Device / firmware | Status |
|---|---|
| GL.iNet Puli AX (GL-XE3000) | Primary target |
| GL.iNet firmware 4.5+ (`nginx`) | Supported |
| GL.iNet firmware 4.x (< 4.5) | Supported |
| Vanilla OpenWrt (MediaTek Filogic 820) | Supported |

The built-in cellular modem is reached through `ubus` (GL.iNet firmware) or its AT serial port
(vanilla OpenWrt).

---

## Installation — Online

Use this method when the router has internet access.

1. Connect your computer to the router (Wi-Fi or LAN cable).
2. Open an SSH session to the router (the default GL.iNet LAN address is `192.168.8.1`; the
   password is the admin password you set in the GL.iNet web UI):

   ```sh
   ssh root@192.168.8.1
   ```

3. Run the installer on the router:

   ```sh
   wget -O - https://raw.githubusercontent.com/norypt-website/Puli-AX-GL-XE3000/main/install.sh | sh
   ```

   If you'd like to read the script before running it:

   ```sh
   wget -O /tmp/install.sh https://raw.githubusercontent.com/norypt-website/Puli-AX-GL-XE3000/main/install.sh
   less /tmp/install.sh
   sh /tmp/install.sh
   ```

4. Open **http://192.168.8.1/norypt/** in your browser.

The installer:

1. Downloads all files first. If any download fails, nothing is installed.
2. Copies the modules, databases, web panel, CGI, init script, hotplug hook and CLI into place.
   Your existing `/etc/config/norypt` is kept.
3. Enables the `norypt` service and sets up the panel.
4. Adds the NORYPT files to `/etc/sysupgrade.conf`.

RAM-only storage starts right away. Identifiers do not change until the next boot, or until you
run `norypt randomize`, so you can switch IMEI changes off first. To delete history that was stored
earlier, run `norypt purge`.

**Upgrading from 1.0:** run the installer again. The panel will then ask for the router admin
password.

---

## Installation — Offline

Use this method when the router has **no internet access**. NORYPT uses only tools that are part of
the stock firmware, so no packages are needed.

**1. Get the project onto your computer** (do this while you have internet):

- with git:

  ```sh
  git clone https://github.com/norypt-website/Puli-AX-GL-XE3000.git
  ```

- or without git: on the repository page click **Code → Download ZIP**, then unzip it. Rename
  the unzipped folder `Puli-AX-GL-XE3000-main` to `Puli-AX-GL-XE3000`.

**2. Copy the whole folder to the router.** Copy the full folder, not just `offline/`:

```sh
scp -O -r Puli-AX-GL-XE3000 root@192.168.8.1:/tmp/
```

> `-O` makes scp use the classic protocol. GL.iNet firmware uses Dropbear SSH, which doesn't
> support the SFTP mode that newer OpenSSH (Windows 10/11, macOS, Linux) uses by default.
> On Windows you can also use WinSCP with the **SCP** protocol.

**3. Run the offline installer on the router:**

```sh
ssh root@192.168.8.1
sh /tmp/Puli-AX-GL-XE3000/offline/install-offline.sh
```

**4. Open http://192.168.8.1/norypt/** in your browser.

`/tmp` is RAM, so the copied folder disappears on reboot. The installed files live in
`/etc/norypt` and stay.

### Build as an OpenWrt package (optional)

```sh
git clone https://github.com/norypt-website/Puli-AX-GL-XE3000.git /path/to/openwrt/package/norypt-privacy
cd /path/to/openwrt
make package/norypt-privacy/compile V=s
# then copy the resulting norypt-privacy_2.0.0-1_all.ipk to the router and:
opkg install /tmp/norypt-privacy_2.0.0-1_all.ipk
```

> OpenWrt starts a service as soon as its package is installed, so the enabled features, including
> the IMEI change, run right away with this method.

---

## Web Panel

Open `http://192.168.8.1/norypt/` from a device on the router's LAN and log in with
the router admin password.

- **Status**: whether every protection is working, and the *New identity* button.
- **Identity**: IMEI, Wi-Fi and WAN addresses, each with a button to change it.
- **Protection**: the result of every check, and a button to delete old history from flash.
- **At every boot** and **No history**: switches for each feature.
- **IMEI options**: brand and region of the generated identifier.
- **Since the last restart**: what ran, including any step that failed. Kept in RAM.

---

## CLI Reference

```
norypt status                          Show identifiers, cellular status, config
norypt randomize [imei|bssid|wan|all]  Randomize identifiers (default: all enabled)
norypt new-identity                    New Wi-Fi name, keys and identifiers, then restart
norypt check                           Test every protection
norypt purge [sms]                     Delete old history (and SMS) left on flash
norypt wipe-logs                       Clear the router's volatile logs
norypt config show                     Show current UCI config
norypt config set <key> <value>        Change a setting
norypt service <start|stop|restart|status>
norypt version                         Show version and firmware info
norypt help                            Show help
```

Examples:

```sh
norypt status
norypt randomize bssid
norypt config set randomize_imei off
```

---

## Configuration

Settings are stored in UCI at `/etc/config/norypt`:

| Key | Default | Description |
|---|---|---|
| `enabled` | `1` | Master on/off switch |
| `randomize_imei` | `1` | Change the modem IMEI on boot. **Set to `0` unless it is lawful where you are.** |
| `randomize_bssid` | `1` | Randomize Wi-Fi BSSIDs on boot |
| `randomize_wan` | `1` | Randomize WAN MAC on boot |
| `wipe_logs` | `1` | Clear logs on boot and on "randomize all" |
| `wipe_dhcp` | `1` | Clear DHCP leases whenever logs are cleared |
| `on_boot` | `1` | Run automatically at boot |
| `ram_only` | `1` | Keep device history in RAM. Switching it off takes effect at the next restart |
| `ram_sms` | `1` | Keep SMS messages in RAM. **They are lost at every restart** |
| `no_syslog` | `1` | Switch the system log off |
| `hide_hostname` | `1` | Do not send a hostname to networks the router joins |
| `block_cloud` | `1` | Keep GL.iNet cloud access and its remote terminal off |
| `block_esim` | `1` | Keep the eSIM app off. Switch it off (`0`) to add or change eSIM profiles |
| `block_3g` | `1` | Use 4G and 5G only. Switch it off where only 3G is available |
| `settle_delay` | `3` | Seconds to wait after the modem starts (0–60) |
| `cellular_timeout` | `60` | Seconds to wait for a cellular IP (0–600) |
| `log_history` | `10` | Number of events shown in the panel (1–100) |
| `imei_brand` | `all` | Brand used for the IMEI: `all`, `apple`, `samsung`, `xiaomi`, `motorola` |
| `imei_region` | `auto` | Region: `auto` (from the SIM), `na`, `eu`, `asia`, `latam`, `global` |
| `imei_default_region` | `eu` | Region to use when `auto` can't work it out |

---

## How It Works

1. **BSSID**: picks a vendor prefix from `oui-wifi.db` (47 entries) and adds 3 random bytes,
   with the multicast and locally-administered bits cleared. It is saved to UCI, and the Wi-Fi is
   restarted if it is already running.
2. **WAN MAC**: the same method with `oui-wan.db` (45 entries), saved to `network.wan.macaddr`
   and to the port's own `device` section if there is one.
3. **IMEI** (only if enabled): picks a type-allocation code (TAC) from `tac.db` (92 entries,
   filtered by your brand and region settings), adds a random 6-digit serial and calculates the
   Luhn check digit. It writes the IMEI to the router's own modem with standard AT commands,
   then reads it back to check it. A generated number could match one already in use, which is
   one more reason to use this only where it is lawful. The original IMEI is not saved: write it
   down first (it is usually on the device label).
4. **Log clearing**: empties the files in `/var/log` and `/tmp/log`, removes the DHCP leases and
   restarts the log service to empty the in-memory buffer.
5. **Independent steps**: if one step fails, for example because the modem does not answer, the
   others still run and the failure is shown in the history.

6. **RAM-only storage**: `START=09` mounts RAM over the folders that hold history, before any
   service writes to them. Files that were on flash before stay there, covered, until you run
   `norypt purge`.

All randomness comes from the kernel (`/dev/urandom`). Everything runs on the
router; nothing is sent anywhere.

---

## Project Structure

```
Puli-AX-GL-XE3000/
├── src/
│   ├── modules/        # boot orchestrator and one script per feature
│   ├── db/             # OUI and TAC prefix databases
│   ├── bin/norypt      # CLI (/usr/bin/norypt)
│   ├── cgi-bin/        # web panel backend (login and token checks)
│   ├── www/            # web panel frontend
│   ├── init.d/         # RAM storage (START=09) and identifiers (START=13)
│   ├── hotplug.d/      # WAN MAC hook
│   └── config/norypt   # default UCI config
├── offline/
│   └── install-offline.sh
├── tests/              # test suite, runs in an OpenWrt container
├── logo/
├── install.sh          # online installer
├── uninstall.sh
├── Makefile            # OpenWrt SDK package definition
└── LICENSE
```

---

## Security Notes

- Every panel action needs a login with the router admin password. Sessions end after 30 minutes
  without use, and repeated wrong passwords are blocked for a minute.
- Requests also need a per-session token that other websites cannot read or send.
- The panel is not opened to WAN or cellular; that is up to the router's firewall, so keep it on.
- `http://` sends the password unencrypted over your LAN. Use `https://` if your firmware offers it.
- Settings are checked against a server-side list of allowed keys and values.
- Identifiers are never written to the system log.

**What it cannot hide:** the SIM itself (its IMSI identifies the subscriber whatever the IMEI is),
your location and habits, and your internet traffic, for which you need a VPN or Tor. The current
Wi-Fi and WAN addresses, saved Wi-Fi networks and your settings are stored on flash. Flash memory
can keep traces of deleted files.
- It makes **no outbound connections** at runtime.
- Found a security issue? Please open a GitHub issue without technical details, and we will
  arrange a private channel.

---

## Uninstall

Online:

```sh
wget -O - https://raw.githubusercontent.com/norypt-website/Puli-AX-GL-XE3000/main/uninstall.sh | sh
```

Offline (with the folder copied to the router as above):

```sh
sh /tmp/Puli-AX-GL-XE3000/uninstall.sh
```

The uninstaller stops the service and removes all NORYPT files, the web server config and the
sysupgrade entries. The last Wi-Fi and WAN MAC addresses stay in the router config until you
reset them in the GL.iNet UI, and the modem keeps its current IMEI.

---

## Disclaimer and Trademarks

This software is provided **"as is", without warranty of any kind**. Changing router and modem
settings can cause loss of connectivity, may void your warranty, and in rare cases may need a
firmware reset to recover. Use it at your own risk.

NORYPT is an independent project. It is **not affiliated with, endorsed by or sponsored by**
GL.iNet, Quectel, MediaTek, the OpenWrt project or any mobile carrier or device manufacturer.
All product names and trademarks belong to their respective owners and are used here only to
describe compatibility.

---

## License

[MIT](LICENSE)

Issues and pull requests are welcome; please keep them within the [Acceptable Use](#acceptable-use) policy.
