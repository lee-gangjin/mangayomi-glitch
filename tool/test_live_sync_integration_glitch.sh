#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -n "${LIVE_SYNC_URL:-}" ]; then
  PUBLIC_URL=$LIVE_SYNC_URL
  for attempt in {1..90}; do
    if curl -fsS "$PUBLIC_URL/health" > /dev/null 2>&1; then break; fi
    sleep 1
  done
else
  : "${LIVE_SYNC_SERVER_DIR:?Set an isolated LiveSync server checkout}"
  : "${DATABASE_URL:?Set an isolated PostgreSQL database}"
  check_dir=$(mktemp -d)
  server_pid=
  trap 'if [ -n "$server_pid" ]; then kill "$server_pid" 2>/dev/null || true; wait "$server_pid" 2>/dev/null || true; fi; rm -rf "$check_dir"' EXIT
  (cd "$LIVE_SYNC_SERVER_DIR" && cargo build --locked)
  cp "$LIVE_SYNC_SERVER_DIR/target/debug/mangayomi-livesync" "$check_dir/server"
  export LISTEN_ADDR=127.0.0.1:55447 PUBLIC_URL=http://127.0.0.1:55447
  "$check_dir/server" > live-sync-integration.log 2>&1 &
  server_pid=$!
  for attempt in {1..30}; do
    if curl -fsS "$PUBLIC_URL/health" > /dev/null 2>&1; then break; fi
    if ! kill -0 "$server_pid" 2>/dev/null; then cat live-sync-integration.log; exit 1; fi
    sleep 1
  done
fi
curl -fsS "$PUBLIC_URL/health" > /dev/null
flutter test --no-pub --concurrency=1 --dart-define="LIVE_SYNC_TEST_URL=$PUBLIC_URL" \
  test/glitch/services/live_sync/live_sync_engine_glitch_test.dart \
  test/glitch/services/live_sync/local_settings_glitch_test.dart \
  test/glitch/services/live_sync/live_sync_migration_glitch_test.dart \
  test/glitch/services/live_sync/live_sync_library_replace_glitch_test.dart \
  test/glitch/services/live_sync/live_sync_repo_twins_server_glitch_test.dart \
  test/glitch/services/live_sync/shared_source_server_glitch_test.dart \
  test/glitch/services/live_sync/shared_source_runtime_server_glitch_test.dart \
  test/glitch/services/live_sync/live_sync_settings_replace_glitch_test.dart \
  test/glitch/services/live_sync/live_sync_v3_upgrade_glitch_test.dart

flutter test --no-pub --concurrency=1 --dart-define="LIVE_SYNC_TEST_URL=$PUBLIC_URL" \
  --dart-define=LIVE_SYNC_SETTINGS=true --dart-define=LIVE_SYNC_CHAPTERS=100 \
  test/glitch/services/live_sync/live_sync_initial_glitch_test.dart

if [[ $PUBLIC_URL =~ ^http://127\.0\.0\.1:[0-9]+$ ]]; then
  flutter test --no-pub --dart-define="LIVE_SYNC_E2EE_TEST_URL=$PUBLIC_URL" \
    test/glitch/services/live_sync/e2ee_server_glitch_test.dart
fi
