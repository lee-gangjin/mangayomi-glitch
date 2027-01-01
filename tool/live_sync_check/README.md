# LiveSync isolated checks

These checks use synthetic data and loopback servers. Do not point them at a real account or production server. The Android entry point runs the real extension installer and worker in a dedicated emulator; it does not change the normal application entry point.

## Android extension worker

Build `tool/live_sync_check/android_extensions.dart` with the Glitch debug flavor and ARM64 target. Use a newly created Android emulator, a temporary host HOME, and a separate emulator data directory. Run a disposable LiveSync server on host loopback port 18766 and use `adb -s <test-emulator> reverse tcp:18766 tcp:18766`.

The entry point uses two synthetic device sessions. Its test-only HTTP client routes the synthetic HTTPS origin to the loopback test server. Session tokens are stored in Android secure storage. It serves its own harmless extension catalog on emulator loopback port 18767.

Launch the APK three times, using `am force-stop` between launches. Require these log markers, in order:

1. `PHASE_0_RESTART`: settings are queued before installation, and an unregistered repository cannot install.
2. `PHASE_1_RESTART`: the registered repository installs through the real worker, the worker reads the synced choice, and version 2 preserves it.
3. `ALL_PHASES_PASSED`: the new process reads version 2 and the saved choice without another download.

This tests the repository registration gate. It does not automate the normal settings-screen confirmation dialog or any external extension.

## Protocol and application tests

Run only one server at a time against a given disposable PostgreSQL database. Use the swap-script fixtures below for rollback and keep the database and URL unchanged. Pass only loopback URLs.

```sh
flutter test --no-pub test/glitch/services/live_sync/field_delta_socket_server_glitch_test.dart --dart-define=LIVE_SYNC_TEST_URL=http://127.0.0.1:18770
flutter test --no-pub test/glitch/services/live_sync/e2ee_server_glitch_test.dart test/glitch/services/live_sync/e2ee_devices_glitch_test.dart --dart-define=LIVE_SYNC_E2EE_TEST_URL=http://127.0.0.1:18770
```

Run Flutter commands sequentially within each checkout. Concurrent native-asset builds in one checkout can race. Use separate test databases for long suites: registration rate limits persist in PostgreSQL and do not disappear when the server restarts.

The initial-sync test supports these opt-in checks:

```sh
flutter test --no-pub test/glitch/services/live_sync/live_sync_initial_glitch_test.dart --dart-define=LIVE_SYNC_TEST_URL=http://127.0.0.1:18770 --dart-define=LIVE_SYNC_CHAPTERS=1100 --dart-define=LIVE_SYNC_MULTIPAGE=true
```

Add `--dart-define=LIVE_SYNC_FIRST_ACTIVATION=true` to remove the fixture's activation marker before catch-up and assert that both pull pages omit all delta features.

For a real mid-page server replacement, add `--dart-define=LIVE_SYNC_SWAP_COMMAND=/absolute/path/to/local-swap.sh`. That script must replace only the disposable server container, keep its URL and database, and wait for health before returning. The test blocks requests after the first page, waits for its cursor to be stored, disposes the runtime, runs the script, and creates a new runtime. Run both 0.7.30→candidate and candidate→0.7.30. Run the same test file against an unchanged 0.9.692 production-code checkout to document its limitations. A failing bookmark assertion on the old app is an expected compatibility finding, not a passing test.

The test prints aggregate metrics and feature names. It does not print session tokens, cookies, vault contents, or user data. A completed cursor with an earlier missing bookmark is a separate state; the standard cursor checks do not force a snapshot or overwrite it to claim recovery. The explicit synthetic recovery fixtures below are separate.

For cursor-transition trials, add `--dart-define=LIVE_SYNC_PENDING_SWAP=true` to queue a local bookmark before the server swap and require that it survives and drains after recovery. Add `--dart-define=LIVE_SYNC_SNAPSHOT_SWAP_COMMAND=/absolute/path/to/second-swap.sh` to interrupt the recovery snapshot after its first page is stored, dispose the runtime, switch the server again, and resume from persisted snapshot state. These options require `LIVE_SYNC_MULTIPAGE=true` and `LIVE_SYNC_SWAP_COMMAND`.

Add `--dart-define=LIVE_SYNC_PREPARED_SWAP=true` with `LIVE_SYNC_PENDING_SWAP` to seal a push batch before the swap while its transport fails. This retains the old cursor in the stored request and checks the push-side expiration recovery as well as pull recovery. Confirm HTTP 410 `cursor_expired` and the later accepted push in the isolated server log.

Snapshot interruption checks also require the saved snapshot control row and staging rows to be cleared. A target bookmark alone does not prove that the interrupted snapshot resumed: a replacement server can accept the old cursor and let a normal pull finish while leaving the snapshot behind. The unchanged 0.9.692 checkout fails this stronger check when switching back to a server that accepts the cursor.

## Final-candidate recovery boundaries

- LIVE_SYNC_PULL_RETURN_COMMAND=/absolute/path/to/return.sh, with 2,100 chapters, stops after the second pull cursor is saved and switches back.
- LIVE_SYNC_COMPARE_RECORDS=true compares every saved server record with a fresh complete server snapshot, and every chapter's synchronized values. Validation reads are included in request counters.
- LIVE_SYNC_PAST_GAP=true, with 1,500 chapters, leaves 400 chapters unchanged and seeds one missing local bookmark that predates the cursor and lies outside snapshot page one. It creates no outgoing edit for that seeded gap.
- LIVE_SYNC_PROMOTE_CUT=true stages the remaining snapshot through the real worker, then calls production database promotion with an injected write failure after its first committed transaction. LIVE_SYNC_PROMOTE_BATCHES=1 moves one additional batch before failing. This is a persisted-write boundary test, not an OS process-kill test.
- The promotion fixture measures chapter mismatches before recovery and after one and two adoptServer() calls, verifies backups, and requires final convergence. LIVE_SYNC_EXPECT_AUTO_RECOVERY=true requires convergence before manual recovery. Run these recovery exercises only against synthetic local data.

## Android passkey page

android_passkey.dart runs the unchanged product Live Sync screen with an HTTP client restricted to localhost:18782. Build a Glitch debug APK and install it only in a dedicated disposable emulator. Set FLUTTER_TEST=true in that debuggable process to use the existing debug-only loopback transport allowance; the entry point prints whether the flag is present. Production HTTPS checks and TLS certificate verification stay unchanged. Reverse emulator port 18782 to the isolated server, enter http://localhost:18782, and tap the product passkey button. Verify the browser page, device name, confirmation text, button, and JS/CSS responses. Page rendering does not establish successful WebAuthn authentication.

Use a temporary host HOME, Android user/AVD directories, and debug keystore. Do not apply the process environment to a real device or release APK. If native artifacts are reused, first verify matching native sources and lockfiles and compare packaged library hashes. Record that this is a source-built debug fixture, not the public signed APK.
