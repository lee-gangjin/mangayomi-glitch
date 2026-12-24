#!/bin/sh
set -eu
home=$(mktemp -d)
status=0
HOME="$home" XDG_RUNTIME_DIR="$home" APPIMAGE_EXTRACT_AND_RUN=1 timeout -k 5 "${LINUX_START_SECONDS:-30}" dbus-run-session -- xvfb-run -a "$@" > "$home/log" 2>&1 || status=$?
cat "$home/log"
test "$status" = 124
