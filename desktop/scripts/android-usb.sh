#!/usr/bin/env bash
# Usage: android-usb.sh [desktop LAN port] [phone USB port]
set -euo pipefail
desktop_port="${1:-19420}"
phone_port="${2:-19421}"
for port in "$desktop_port" "$phone_port"; do
  if ! [[ "$port" =~ ^[1-9][0-9]{0,4}$ ]] || ((port > 65535)); then
    echo "Invalid port: $port" >&2
    exit 2
  fi
done
adb reverse "tcp:$phone_port" "tcp:$desktop_port"
echo "USB ready: phone $phone_port -> desktop $desktop_port. Select Auto or USB in LazyDeck."
