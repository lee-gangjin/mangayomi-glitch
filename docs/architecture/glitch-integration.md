# Glitch implementation integration

Base: `11c1842d5`, fetched `origin/glitch`, version `0.9.693+13447`.
Work is local. No upstream changes, pushes, releases, external extension edits,
FFmpeg edits, production service access, or user data were used.

## Read-only audit

What this repo does: Mangayomi reads manga and novels, plays video, and keeps a
library across devices. The assumed load is one user with a large local library,
several simultaneous downloads, and multiple synchronized devices.

The baseline contained **421 files and 76,185 lines** under `lib/glitch`, including
two generated Isar files. Eighteen files had a same-role path outside that tree.
Every file had at least one import, export, or part caller. The complete baseline
inventory, original counterpart, directives, callers, tests, generated-file flag,
tool/document references, and final location are in
[`glitch-integration-map.json`](glitch-integration-map.json).

The Glitch wiki's 2026-12-30 integration policy and Shiori instructions were read
before editing. Related records checked include #511 (direct Shiori ownership),
#509 (JavaScript DOM methods), #518 (sync setting compatibility), #778 (architecture
guard coverage), and the wiki's #621 and #783 compatibility/test guidance.

Should fix:

1. **Dead update and JavaScript branches.** An early return selected Glitch while
   the original implementation remained below it. Merge the selected behavior
   into the original library and delete the unreachable branch. Otherwise the
   unused code falsely suggests there are two supported behaviors.
2. **Two tracker token implementations.** A second mixin replaced the base token
   refresh method. Put the concurrent refresh and account-change check in the
   base implementation. Otherwise callers can accidentally select stale behavior.
3. **Reader state split solely by fork ownership.** Novel view extensions and
   TTS mixins accessed one concrete state/session. Merge those methods and fields
   into their actual owners. Keep the shared reader engine and viewport lifecycle.
4. **A discarded image widget.** Vertical reader construction created a
   `MinSubsamplingImage` only to copy its fields through an extension. Construct
   the enhanced page directly and retain identity, cropping, callbacks, and scale.
5. **Repeated database calls in bulk deletion.** Every queued chapter read its
   download, chapter, and parent separately. Batch these lookups while keeping the
   write queue, transaction, and subsequent novel-translation cleanup.
6. **Path-dependent guards.** Moving files alone would remove them from fork-only
   scans. Make the original architecture scans cover the actual module tree and
   use the checked file map for the stricter design/tooltip checks. Extend option
   copy scanning to all `lib`, preserving exact existing original descriptions.

Verdict: integrate the selected behavior and preserve its existing data contracts.
Not checked by the audit: every statement in native libraries, external extension
implementations, real devices, and production synchronization. The inventory is
exhaustive; manual control-flow review concentrated on the duplicate implementations,
storage boundaries, reader lifetime, and changed operations.

## Implementation and compatibility

| Area | Integration |
| --- | --- |
| JavaScript | DOM additions and preference error conversion now live in the original libraries; source progress methods are actual `JsExtensionService` members; dead fallback returns are gone. |
| Tracker/update/security | One token refresh implementation; one update feed implementation; OS secure-storage selection and its adapter share the original library. |
| Readers | Novel view and TTS state are members of the existing classes; vertical image enhancement constructs one image widget; manga rendering remains a part of the reader library in `reader_surface.dart`. |
| Shared UI | Cover title shadow, cover flight clipping, overscroll, and reader chrome helpers are in their original component libraries. |
| Settings | Section definitions and search entries share their original libraries; existing route names and aliases remain. Detail visibility state moved below presentation into `lib/providers/detail_visibility.dart`. |
| Downloads | Queue removal uses batched reads and one deletion transaction; translation deletion still happens afterward, serially, inside the same write queue. |
| Independent features | LiveSync, E2EE, translation, OCR, upscale, cast, networking, extension adapters, models, and providers live under their actual `services`, `eval`, `models`, `providers`, `repositories`, or presentation modules. Atomic file writes and enum serialization are in `utils`. |
| Checks/tools | Import/export/part callers, source-inspecting tests, native build dependency tools, documentation, and architecture/design scans follow the new locations. |

Both generated Isar files were byte-identical to the base after relocation.
Collection names, IDs, stored keys, defaults, native channel names, backup formats,
E2EE algorithms, wire messages, old routes, and extension-facing APIs were retained.
No dependency versions or Shiori visual tokens were changed.

Remaining boundaries have a concrete responsibility:

- `reader_surface.dart` separates rendering from a large reader state while staying
  in the same Dart library. Folding both files together would exceed the existing
  module size ceiling; no ceiling was raised.
- LiveSync runtime parts separate protocol, settings, and replacement workflows
  inside one runtime library. They are not alternate implementations.
- `SecureStorageGlitch` chooses the existing macOS native bundle versus the package
  implementation on other platforms. Removing that adapter would change keychain
  behavior.
- QuickJS, Flutter TTS, and Mihon value subtypes implement actual runtime/platform
  contracts; they do not duplicate an app implementation.
- Shared reader mixins and serial-write mixins retain lifecycle/concurrency roles.
- Existing architecture exceptions remain explicitly enumerated. Atomic-file and
  detail-state layer exceptions were removed; the obsolete manga size allowance
  was removed. None were broadened.
- Historical `Glitch` symbols, persistent names, and native channel identifiers
  remain where renaming would add compatibility risk without removing a layer.

The file map is also an executable coverage contract. Missing mapped destinations
fail the integration and design checks. Original option descriptions are retained
in `test/core/design/legacy_option_copy.json` as exact per-file values; new copy is
not grandfathered by directory. This fixture was captured before settings merging.

## Validation and measurements

Tests and benchmarks use Flutter 3.50.1, the same checkout and host, temporary HOME,
and synthetic data. A separate temporary keychain was created. The local isolated
LiveSync service is published version 0.7.30 with a disposable PostgreSQL database
and a loopback-only port; no real account is involved.

Before editing: full analyze passed; architecture/design and selected performance
and token regressions passed (43 tests). After original-library integration:
69 regressions and full analyze passed. After reader integration: 125 regressions
passed. After relocation: architecture/design, option copy, search/navigation,
settings coverage and library scans passed (65 tests).

The deterministic bulk-removal workload has 4,000 queued manga chapters, one
parent, a missing ID, and a duplicate ID. It checks that downloads are removed and
all chapter rows remain. Five passes run in one isolated process; pass zero warms
the runtime. Baseline microseconds: `44171, 23289, 21113, 17915, 18216`.
Final bounded-batch microseconds: `24070, 13179, 10983, 11086, 10180`. The four
warm passes' median fell from 19,664.5 to 11,034.5 microseconds: **43.9% less time**.
The old path made three individual lookups per present download and one delete
per ID. The new path makes three collection lookups per batch and one collection
deletion; each batch holds at most 512 download/chapter/parent results. Novel
cleanup retains compact ID pairs and preserves its original serial order.

Timing of this local synthetic workload is not a promise about user-device frame
rate or storage speed. Resident-memory and physical-device frame timings have not
been measured; structural allocation changes are distinguished from those claims.

## Final review

What this change does: The fork's selected behavior now lives in the app's normal
modules. Duplicate implementations and forwarding layers have been removed;
independent services keep their own responsibilities.

The following review findings were fixed under the implementation workflow after
read-only review. The assumed load is a large personal library and simultaneous
reader, download, and synchronization work.

Should fix:

1. **Bulk removal retains every loaded model** (`lib/repositories/download_repository.dart`).
   What this is: Removing thousands of downloads reads their related chapters.
   Problem: The first batch implementation kept all download and chapter objects
   until cleanup finished. Fix: Read at most 512 IDs per batch and retain only two
   integer IDs per novel cleanup. If skipped: Large queues consume avoidable memory.
2. **Novel entry creates a forwarding widget** (`lib/modules/novel/novel_reader_view.dart`).
   What this is: The public entry forwarded its chapter ID into another stateful
   widget. Problem: This added an element without a distinct lifecycle or behavior.
   Fix: Put that state on the public entry. If skipped: Every reader entry builds
   and maintains an unnecessary element.
3. **Disabled reporting code remains reachable only in source** (`lib/modules/more/about/error_reports_screen.dart`).
   What this is: A constant false flag guarded upstream reporting.
   Problem: The callback, imports, and forwarding notification could never run.
   Fix: Delete the disabled path and retain report copying and classification.
   If skipped: Future maintainers must still review a nonexistent user flow.
4. **An extension only supplies a nullable scale fallback** (`lib/modules/manga/reader/widgets/double_page_view.dart`).
   What this is: Two callers obtained `scale ?? 1.0` through a separate extension.
   Problem: A separate file and public helper had no additional behavior.
   Fix: Use the fallback directly at both callers. If skipped: This trivial
   indirection remains part of the reader API surface.

Review also checked token refresh coalescing, account changes during refresh,
missing and duplicate download IDs, serialized translation cleanup, reader state
lifetime, retained option descriptions, schema bytes, and coverage after relocation.

Final verification after review fixes:

| Check | Result |
| --- | --- |
| Full application analyze | Passed, no issues |
| Full generated test bundles, concurrency 4 | 3,339 passed, 50 skipped |
| Shiori tests and analyze | 176 passed; analyze clean |
| Isolated LiveSync integration | 31 server cases and initial-sync case passed |
| Isolated E2EE server scenario | Passed against a separate disposable database |
| Final standalone bulk-deletion benchmark | Passed, five measured passes |
| Existing performance regression suite | Five tests passed |
| Build dependency / source archive / desktop update Python tests | 8 / 1 / 2 passed |
| Generated Isar files | Both byte-identical to base |
| Protected native/platform/Shiori paths | No source changes |
| macOS ARM64 release build, signing disabled | Passed; 192.4 MB app bundle |
| Android Glitch ARM64 debug APK build | Passed |

The first E2EE run at the end of the combined server suite hit `rate_limited`
instead of `invalid_credentials`. The integration guide says server limits persist
in PostgreSQL and long suites need separate databases. Repeating the unchanged
scenario against a new local database passed. No limits or assertions were weakened.
The normal test suite's 50 skips include opt-in server/device cases; the isolated
server runs above exercise their enabled server scenarios.

The pre-existing query/link/count/apply performance guards also passed after the
move. Their run times are diagnostic, not attributed to this refactor: those
algorithms were moved unchanged and their baseline ran with other regression
files. The bulk-delete comparison above used the same standalone command, host,
SDK, synthetic dataset, and warm-pass rule on both revisions.

Local commits:

- `34ba3d049`: JavaScript, tracker, update, secure storage, and shared UI integration.
- `cf0bc6c17`: reader-state integration and batched download deletion.
- `e18d3e15d`: independent-feature placement, caller/tool updates, coverage guards,
  and the full before/after map.
- `0e70da6c5`: review fixes for dead UI, forwarding widgets, scale indirection,
  and bounded deletion memory.

Detailed command logs and raw measurements are retained in
`/tmp/paddlefish-glitch-c531d297`. The temporary server containers and network have
been removed. No app was launched against the normal user HOME or login keychain.

The macOS build reports existing plugin deprecations and a linker warning that
`libmtorrentserver_arm64.dylib` targets macOS 26 while the app target is macOS 12.
That native dependency was not changed. A successful build does not establish
runtime compatibility on older macOS releases; this remains unverified.

The Android build passed with existing Gradle/AGP/Kotlin future-support warnings.
Build-generated localization delegate changes were restored to the repository's
original Material UI delegates. Final analyze passed again after restoration.
The task's Gradle daemon, temporary Kotlin session directories, and temporary
keychain were cleaned up. Build artifacts and verification logs remain available.

Verdict: Ship.
No unresolved code findings remain from this review. The net application-source
change is **334 fewer lines**, excluding tests, documentation, and the inventory.
Not checked: physical devices, signed distribution, iOS/Windows/Linux builds,
older macOS runtime behavior, resident-memory peaks, and device frame timings.
