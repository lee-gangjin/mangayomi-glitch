# Manga extension reading progress, revision 1

This optional API synchronizes manga reading with an extension's own service.
It is independent of trackers and LiveSync. Existing extensions need no changes.
It is not a novel ratio or video timestamp API.

## Runtime support and discovery

| Runtime | Receive through `getDetail` | Send |
| --- | --- | --- |
| JavaScript | Optional chapter fields below | Optional `async setReadProgress` |
| Dart | The same fields on bridged `MChapter` | Not implemented |
| Mihon, Aidoku, LNReader | No reading-state adapter | Not implemented |

There is no required capability flag. An extension can supply only the chapter
fields, only the method, both, or neither. Do not add an empty method unless you
intend to consume reading updates. No source name, URL or server API is special.
This revision is available in Glitch 0.9.681 and later. Older apps ignore these
fields and never call the new method. The API revision is separate from app versions.

## App to extension

```js
async setReadProgress(chapterUrl, progress) {
  // Use chapterUrl exactly as returned by getDetail.
  // Implement the service's own authenticated request here.
}
```

| Property | Type | Meaning |
| --- | --- | --- |
| `read` | boolean | Completion state; a completed chapter stays true during rereading |
| `page` | safe integer ≥ 0 | Last viewed page, starting at 1; 0 means unknown |
| `pages` | safe integer ≥ 0 | Total pages; 0 means unknown |
| `reset` | optional literal `true` | Explicit manual mark-unread, never ordinary partial reading |

Known positions cannot exceed a known total. A partial read has `read:false`
without `reset`. Manual completion is `{read:true,page:0,pages:0}`. Manual unread
is `{read:false,page:0,pages:0,reset:true}`. Unknown positions must not produce a
fake page PATCH. A completion-only service should use its completion operation;
a deletion-based reset must only run when `reset:true`. Validate inputs and chapter
identities inside the extension before issuing service-specific requests.

The method returns a Promise; its resolved value is ignored, including `undefined`.
Reject on failure. The app isolates failure from local DB saves and reader UI.
Missing methods do nothing. Requests have the existing extension-worker timeout.

Calls follow successful reader DB saves, coalesced to the newest value in roughly
two-second windows. On page movement the reader checks for the optional method
once per source/settings context. Supporting sources save partial progress even
without a LiveSync account; unsupported sources retain their existing save cadence.
Closing the reader flushes the final saved value, including a
save still waiting for its DB transaction. A chapter's requests are serialized;
intermediate waiting values are replaced and successful duplicate values suppressed.
Manual chapter, below-selection, library and TV read/unread operations also send.
Automatic duplicate-chapter completion sends completion without inventing a page.

No calls originate from downloads, page-list retrieval, preloading, incoming
extension state or LiveSync application. Incognito mode suppresses sending and
incoming application. Incoming state uses the normal existing DB/LiveSync path;
it never calls this extension method back. LiveSync's 750 ms schedule is unchanged.

## Extension to app

Add any supported state to each `getDetail` chapter:

```js
{name: "Chapter 1", url: "/book/1",
 isRead: false, lastPageRead: "3", readAt: "1798524000000"}
```

`isRead` must be a boolean. `lastPageRead` is a decimal integer string starting
at 1, or `"0"` for unknown. `readAt` is a positive epoch-millisecond integer string
representing the service's actual reading-change time, not metadata fetch time.
All numbers must fit JavaScript's safe integer range. Do not convert unknown
times into now, or multiply already-millisecond values again. Second-precision
timestamps expressed in milliseconds (ending in `000`) are valid.

Omit all three fields if there is no reading record. Missing/null fields mean
absence; `false` and `"0"` are explicit values. Malformed types, negative values,
fractional strings and invalid timestamps are ignored for reading-state application.
An `isRead` value is required to apply a state. A missing position means unknown.
New chapters may take valid initial state without a clock. Existing chapters only
accept a strictly newer `readAt`; equal, old and absent clocks preserve local state.
Consequently a service that deletes reading progress without a tombstone timestamp
cannot propagate that deletion onto an existing local chapter. Do not fabricate one.

The app persists a separate nullable reading-change timestamp. Metadata and bookmark
updates do not advance it. Legacy records conservatively use their previous
`updatedAt` until the separate value is saved. Existing DB records and old JSON
backups remain readable. New JSON includes the optional timestamp.

## Conflicts, account boundaries and privacy

Pending updates are discarded if the persisted chapter has changed, its source or
URL no longer matches, the source code/settings context has changed, or incognito
mode is enabled. Context hashes remain in memory; they are not an upload or a log
of credentials. Extensions must keep account/server selection in declared source
preferences and must not change account identity during a request. An already
running remote write cannot be retracted when settings change.

There is no persistent offline outbox or automatic replay after restart. Failed
values are eligible only on another reader save or manual action. A new incoming
value invalidates an older queued send. This avoids replaying stale offline state.
The contract has no server revision or conditional-write token: simultaneous writes
from another client can still race a request already in flight. Clock skew can also
affect timestamp comparison. Server-side atomic conflict resolution requires a
future negotiated contract; do not claim it from this API.

## Executable example and verification

The [minimal JS extension](../../test/glitch/eval/javascript/fixtures/source_read_progress_glitch.js)
uses only memory and makes no external requests. It demonstrates partial reading,
completion with unknown pages, reset without a server deletion timestamp, and
input validation. It is executed by the real `JsExtensionService`, not a JS mock.

```sh
flutter test --no-pub test/glitch/eval/javascript/service_glitch_test.dart \
  test/glitch/models/source_read_progress_glitch_test.dart \
  test/glitch/models/chapter_upgrade_glitch_test.dart \
  test/glitch/services/source_read_progress_glitch_test.dart
```

The DB tests cover coalescing, close during a DB save, ordered asynchronous writes,
failure isolation, context changes, incognito, incoming echo suppression and legacy
timestamps. The JS tests also exercise an unchanged extension with no method.

`test/glitch/services/komga_read_integration_glitch_test.dart` is opt-in and refuses
ports other than 25620/25621/25622 on loopback. Set `READ_PROGRESS_TEST_LEGACY_SOURCE`
to an unchanged older extension to check its page retrieval and lack of sending.
Set `READ_PROGRESS_TEST_PORTS` to a
comma-separated subset, `READ_PROGRESS_TEST_SOURCE` to a locally supplied expanded
Komga extension, and `READ_PROGRESS_TEST_OUTPUT` to an existing results directory.
Use disposable servers containing only synthetic five-page books and the test
account `test@example.com` / `testpass123`; the test resets those books' progress.
It drives the actual reader controller, DB merge and JS worker request handler,
records request counts, and checks server and local values. It does not launch a
native Mac app; its secure-storage channel rejects native keychain calls. Run with
an isolated temporary HOME and a shared read-only dependency cache as appropriate.
