#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
PUBLIC_URL=${LIVE_SYNC_URL:?Set LIVE_SYNC_URL to an isolated LiveSync test server}
for attempt in {1..90}; do
  if curl -fsS "$PUBLIC_URL/health" > /dev/null 2>&1; then break; fi
  sleep 1
done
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
  flutter test --no-pub --dart-define="LIVE_SYNC_E2EE_TEST_URL=${LIVE_SYNC_E2EE_TEST_URL:-$PUBLIC_URL}" \
    test/glitch/services/live_sync/e2ee_server_glitch_test.dart
fi
