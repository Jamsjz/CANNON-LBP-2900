# Diagnosis log — Canon LBP2900

Device: `Bus 003 Device 004: ID 04a9:2676 Canon, Inc. LBP2900`
(serial `0000D29BGCdM`, interface class 7 / subclass 1 / protocol 2,
bulk OUT `0x01`, bulk IN `0x82`).

## 1. Canon CAPT (AUR `capt-src` + `ccpd`) — never printed

`capt-src` 2.71 built only after patching stale dependencies: `libglade`
(no longer in the repos, built from AUR), `gtk2`, `lib32-libcups`, and
`lib32-popt` — the 32-bit `captfilter` binary links `libpopt.so.0` directly.
`lib32-libxml2-legacy` no longer exists; `lib32-libxml2` satisfies it.

With the queue on `ccp://localhost:59687` and `ccpdadmin` registered, CUPS
reported contradictory outcomes:

```
[Job 5] Job completed.          # CUPS: success
                                 dmesg: no paper movement, no printer activity
```

and once `usblp` was blacklisted, transparently:

```
[Job 6] ccp send_data error, exit
[Job 6] Backend ccp returned status 1 (failed)
```

The CAPT daemon path was abandoned rather than debugged further.

## 2. rastertocapt — works, until the host reboots

Queue repointed at the device directly:

```
lpadmin -p LBP2900 -E -v "usb://Canon/LBP2900?serial=0000D29BGCdM" \
  -P /usr/share/cups/model/Canon-LBP-2900.ppd
```

Three pages printed. After a **computer** reboot (printer left powered on) it
stopped working:

```
E [Job 19] CAPT: printer did not become ready
```

## 3. Raw USB probe — the printer, not the driver

CUPS debug logging showed no back-channel traffic while the printer still
enumerated. Speaking the CAPT frame format directly
(`[cmd_lo cmd_hi size_lo size_hi]` + payload, little-endian 16-bit words):

```
$ captcmd /dev/bus/usb/003/004 E0A0      # CHKSTATUS
rx 6: A0 E0 06 00 88 00    → status 0x0088, bit 7 (BUSY) set
```

The printer answered, so the driver was not at fault — the printer reported
itself busy indefinitely. It ignored everything software could send:

| Command | Sent | Result |
|---|---|---|
| `E0A6` CAPT_RESET | ✓ | status unchanged |
| `E0A9` JOB_END | ✓ | status unchanged |
| `E0A7` FIRE | ✓ | status unchanged |
| `USBDEVFS_RESET` | ✓ | status unchanged |
| `authorized 0/1` re-enumeration | ✓ | status unchanged |

`dmesg` explained why resets were useless:

```
usb 3-2: Process (usb) called USBDEVFS_CLEAR_HALT for active endpoint 0x82
usb 3-2: EP not empty, refuse reset
```

A job had been cut off at shutdown, leaving the firmware holding a partially
received job. **Only a physical power cycle cleared it**; the same page then
printed twice in a row.

## 4. Fixes that remove the reboot trap

1. **Shutdown guard** (`canon-lbp-stop.service`) — `cupsdisable` +
   `cancel -a` before `shutdown.target`, so the printer never receives half a
   job. Ordered with `DefaultDependencies=no` + `Before=shutdown.target`
   only; adding `After=cups.service` creates an unresolvable ordering cycle
   (`systemd-analyze verify` catches it).
2. **Boot repair** (`canon-lbp2900.service`) — rebuilds/reinstalls the filter
   and PPD if missing (a CUPS upgrade or `/tmp` cleanup would otherwise break
   printing), re-creates the queue if deleted, re-enables it, and keeps
   `usblp` unloaded.
3. **Source outside `/tmp`** — the first build lived in `/tmp/opencode` and
   vanished, so the boot unit would have had nothing to reinstall from.

## 5. Known remaining flakiness

Roughly one job in three failed once with:

```
E [Job 24] CAPT: response failed for command A1A1     # IDENT handshake
```

The driver treats a dropped handshake as fatal and CUPS does not retry the
job. Resending works. A retry wrapper (or a retry inside the filter) is the
obvious next improvement.

## Useful commands during diagnosis

```bash
lpstat -t                       # queue state and last job
sudo cupsctl --debug-logging    # verbose /var/log/cups/error_log
sudo tail -f /var/log/cups/error_log
lsusb -v -d 04a9:2676           # endpoint layout
sudo dmesg | grep -i 'usb 3-2'  # endpoint reset refusals
lpstat -v LBP2900               # must be usb://, never ccp://
```
