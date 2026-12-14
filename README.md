# Canon LBP2900 on Arch / Omarchy Linux

Getting a **Canon LBP2900** (USB `04a9:2676`) to print reliably on Arch Linux,
and keeping it working after reboots.

The stock Canon CAPT driver (AUR `capt-src` + `ccpd` daemon) never produced a
page here: `ccpd` silently failed against the device and CUPS reported
"job completed" with no output. The setup that works is the open-source
[`rastertocapt`](https://github.com/gauravyad69/Canon-LBP2900B) driver talking
to the printer directly over libusb — no daemon in the path.

## Contents

| Path | Purpose |
|---|---|
| `bin/canon-lbp2900-setup` | Install/repair: builds the driver if needed, installs filter + PPD, unloads `usblp`, creates/repairs the CUPS queue |
| `systemd/canon-lbp2900.service` | Boot oneshot, runs the setup script after `cups.service` |
| `systemd/canon-lbp-stop.service` | Shutdown oneshot: cancels jobs + disables the queue so the printer is never left holding half a job |
| `install.sh` | Copies everything into place and enables both units |
| `docs/diagnosis.md` | How the failure was diagnosed, with raw USB evidence |

## Install

```bash
git clone https://github.com/Jamsjz/CANNON-LBP-2900.git
cd CANNON-LBP-2900
sudo ./install.sh
lp -d LBP2900 /etc/hostname    # test page
```

## Requirements

```bash
sudo pacman -S --needed cups base-devel git
git clone https://github.com/gauravyad69/Canon-LBP2900B.git ~/.local/src/Canon-LBP2900B
```

The setup script expects the driver source at `/home/j/.local/src/Canon-LBP2900B`
by default; override with `CANON_LBP_SRC=/path/to/Canon-LBP2900B`.

## How it works

```
application → CUPS queue "LBP2900"
            → gs / pdftops (raster)
            → /usr/lib/cups/filter/rastertocapt
            → usb://Canon/LBP2900?serial=0000D29BGCdM
            → printer
```

Three details decide whether this works:

1. **`usblp` must not load.** If the kernel's `usblp` driver claims the
   printer interface, the filter fails with
   `CAPT: unable to communicate with printer`. Hence
   `/etc/modprobe.d/blacklist-usblp.conf`.
2. **The queue must point at USB directly**, not at `ccp://localhost:59687`
   (the Canon CAPT daemon) — that path is what never worked.
3. **The printer must not be mid-job at shutdown.** Firmware left holding a
   partial job reports BUSY and ignores every software reset; only a power
   cycle clears it. `canon-lbp-stop.service` prevents that.

## Reboot behaviour

| Event | What happens |
|---|---|
| Boot | `canon-lbp2900.service` runs the setup script: unloads `usblp`, reinstalls filter/PPD if missing, re-creates the queue if deleted, re-enables it |
| Shutdown | `canon-lbp-stop.service` disables the queue and cancels pending jobs |
| CUPS upgrade wiping the filter | Next boot reinstalls it automatically |
| `/tmp` cleanup | Harmless — source lives in `~/.local/src`, not `/tmp` |

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `CAPT: unable to communicate with printer` | `usblp` loaded or wrong device URI | `sudo modprobe -r usblp`; check `lpstat -v LBP2900` |
| `CAPT: printer did not become ready` (persists after retry) | printer firmware stranded in BUSY by an interrupted job | power the printer off, wait 10 s, switch on |
| `CAPT: response failed for command A1A1` | dropped IDENT handshake; the driver treats it as fatal | resend the job (auto-retry is not implemented) |
| Job says completed, nothing printed | old `ccp://` queue or `ccpd` still owning the device | `lpstat -v LBP2900` should show `usb://Canon/...`; `systemctl disable --now ccpd` |
| `EP not empty, refuse reset` in `dmesg` | kernel refuses to reset a stalled IN endpoint | power cycle the printer |

Logs: `journalctl -u canon-lbp2900` and `/var/log/cups/error_log`
(`sudo cupsctl --debug-logging` for detail, `--no-debug-logging` to stop).

## License

Copyright (C) 2026 Jamsjz

This project is free software: you can redistribute it and/or modify it under
the terms of the **GNU General Public License, version 3 or later**, as
published by the Free Software Foundation. See [LICENSE](LICENSE) for the full
text. It is distributed in the hope that it will be useful, but **without any
warranty**; without even the implied warranty of merchantability or fitness for
a particular purpose.

The `rastertocapt` driver itself is upstream
[gauravyad69/Canon-LBP2900B](https://github.com/gauravyad69/Canon-LBP2900B),
also GPL-3.0, and is not vendored in this repo.
