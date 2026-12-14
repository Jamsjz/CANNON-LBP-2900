#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Jamsjz
# Install the Canon LBP2900 rastertocapt setup on Arch Linux.
# Run from the repository root: sudo ./install.sh
set -euo pipefail
REPO="$(cd "$(dirname "$0")" && pwd)"
SRC="${CANON_LBP_SRC:-/home/j/.local/src/Canon-LBP2900B}"

[ "$(id -u)" -eq 0 ] || { echo "run as root: sudo $0" >&2; exit 1; }
[ -d "$SRC" ] || {
  echo "driver source not found at $SRC" >&2
  echo "clone it:  git clone https://github.com/gauravyad69/Canon-LBP2900B.git $SRC" >&2
  exit 1
}

install -m755 "$REPO/bin/canon-lbp2900-setup" "${PREFIX:-/usr/local/bin}/canon-lbp2900-setup"
install -m644 "$REPO/systemd/canon-lbp2900.service" /etc/systemd/system/
install -m644 "$REPO/systemd/canon-lbp-stop.service" /etc/systemd/system/
systemctl daemon-reload
systemctl enable canon-lbp2900.service canon-lbp-stop.service

CANON_LBP_SRC="$SRC" "${PREFIX:-/usr/local/bin}/canon-lbp2900-setup"

echo "done. test with: lp -d LBP2900 /etc/hostname"
