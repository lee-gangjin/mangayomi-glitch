#!/bin/sh
set -eu
test_home=$(mktemp -d)
status=0
HOME="$test_home" XDG_RUNTIME_DIR="$test_home" \
  XDG_CONFIG_HOME="$test_home/config" XDG_DATA_HOME="$test_home/data" \
  XDG_CACHE_HOME="$test_home/cache" XDG_STATE_HOME="$test_home/state" \
  APPIMAGE_EXTRACT_AND_RUN=1 timeout -k 5 "${LINUX_START_SECONDS:-30}" dbus-run-session -- xvfb-run -a "$@" > "$test_home/log" 2>&1 || status=$?
cat "$test_home/log"
test "$status" = 124
