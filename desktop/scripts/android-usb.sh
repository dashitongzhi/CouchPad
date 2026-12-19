#!/usr/bin/env bash
# Phase 3 helper: Connect Android phone to CouchPad desktop daemon over USB (<1ms, bypasses AP isolation)
set -euo pipefail
PORT="${1:-19420}"
adb reverse "tcp:${PORT}" "tcp:${PORT}"
echo "OK: Android USB tunnel active -> set CouchPad host to 127.0.0.1:${PORT}"
