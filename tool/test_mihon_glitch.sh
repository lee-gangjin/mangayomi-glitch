#!/usr/bin/env bash
# Local TestFlight checks. Full Flutter, catalogue and server suites run separately.
set -euo pipefail
cd "$(dirname "$0")/.."
for file in "${MIHON_TEST_LIBRARY:?}" "${MIHON_TEST_APK:?}" "${SYNC_XKCD_APK:?}"; do
  [[ -s "$file" ]] || { echo "Missing Mihon test input: $file" >&2; exit 1; }
done
python3 tool/mihon_snapshot_glitch.py
flutter test --no-pub --reporter expanded \
  test/core/architecture \
  test/glitch/eval/mihon \
  test/glitch/services/{extension_repositories,metadata_navigation,mihon_install}_glitch_test.dart \
  test/glitch/services/http/sni_*_glitch_test.dart \
  test/glitch/services/live_sync/{live_sync_extension_preferences,settings_runtime,shared_source}_glitch_test.dart \
  test/glitch/modules/browse/extension/source_preference_glitch_test.dart \
  test/glitch/modules/mass_migration/services/migration_glitch_test.dart \
  test/glitch/modules/manga/detail/{manga_detail_refresh_on_open,providers/update_manga_detail_providers}_glitch_test.dart \
  test/glitch/modules/anime/utils/{playback_network,subtitle_sync,subtitle_startup,subtitle_tracks}_glitch_test.dart
