# Research: PGN Training Reader

**Feature**: `001-pgn-training-reader`  
**Decision date**: 2026-09-15  
**Scope completed**: T002-T009

## T002 — Flutter and Dart versions

### Decision

Use the stable Flutter SDK. At the initial T002 decision, the available
checkout was:

- Flutter `3.47.5` (stable; latest stable release checked 2026-09-28)
- Dart `3.13.4` (the Dart SDK bundled with Flutter 3.47.5)
- Android-first application target

The project pins Flutter `3.47.5` with FVM in `.fvmrc` (configured in T014).
Dart must not be installed or managed independently for the Flutter
application; it is supplied by the pinned Flutter SDK.

Flutter 3.47 is the current stable feature release recorded by the official
Flutter release documentation, and Dart 3.13 is the corresponding stable Dart
release. The local checkout is on the `stable` branch and is tagged
`3.47.4`; its bundled SDK reports `3.13.3` in
`bin/cache/dart-sdk/version`.

The pin was refreshed for T014 on 2026-09-28 after checking the Flutter stable
release archive and current stable release metadata. Flutter `3.47.5` (Dart
`3.13.4`) is the current stable patch release; use the exact patch version so
local development and CI are reproducible. FVM reads the project pin from
`.fvmrc` and provides `fvm flutter`/`fvm dart` commands.

### Verification commands

Commands run from the repository root:

```text
git -C /Users/lberrios/Source/flutter describe --tags --always --dirty
git -C /Users/lberrios/Source/flutter show -s --format='%D' HEAD
git -C /Users/lberrios/Source/flutter rev-parse --abbrev-ref HEAD
sed -n '1,40p' /Users/lberrios/Source/flutter/bin/cache/dart-sdk/version
```

Observed values:

```text
3.47.4-dirty
HEAD -> stable, tag: 3.47.4, origin/stable
stable
3.13.3
```

`flutter --version` and `dart --version` were also attempted. The sandbox
prevented the SDK wrapper from updating files under
`/Users/lberrios/Source/flutter/bin/cache`, so the version files and Git
metadata above are the authoritative local verification for this research
task. The dirty marker belongs to the pre-existing SDK checkout and is not a
change to this repository.

Evidence:

- [Flutter stable release notes](https://docs.flutter.dev/release/release-notes)
- [Flutter 3.47 release documentation](https://docs.flutter.dev/release/whats-new)
- [Dart 3.13 changelog](https://dart.dev/changelog)
- [Dart SDK installation guidance](https://dart.dev/get-dart)

## T003 — Dependency compatibility matrix

The following are the candidate pins for the initial `pubspec.yaml`. Exact
versions are recorded here so dependency resolution in T017 can verify the
matrix instead of silently selecting a newer major release. The generated
`pubspec.lock` remains the final resolved record.

| Package | Pin | Role | License | Repository | Maintenance and platform evidence |
| --- | --- | --- | --- | --- | --- |
| `dartchess` | `0.13.1` | Chess rules, FEN/SAN, PGN read/write, move-tree parsing | GPL-3.0 | [lichess-org/dartchess](https://github.com/lichess-org/dartchess) | Pub.dev marks it active; published three months before this decision; Android, iOS, Linux, macOS, and Windows; native-only, no web support. |
| `chessground` | `10.1.1` | Flutter board rendering and interaction | GPL-3.0 | [lichess-org/flutter-chessground](https://github.com/lichess-org/flutter-chessground) | Pub.dev marks it active; published two months before this decision; Android, iOS, Linux, macOS, and Windows. It deliberately contains no chess rules, which keeps evaluation in the domain adapter. |
| `drift` | `2.35.0` | Typed SQLite persistence, queries, transactions, migrations | MIT | [simolus3/drift](https://github.com/simolus3/drift) | Pub.dev marks it active; published six days before this decision; Android, iOS, Linux, macOS, Windows, and web. |
| `drift_flutter` | `0.3.1` | Flutter database opening and native storage integration | MIT | [simolus3/drift](https://github.com/simolus3/drift) | Pub.dev marks it active; published two months before this decision; Android, iOS, Linux, macOS, Windows, and web. It uses `path_provider` for the native application-documents location by default. |
| `drift_dev` | `2.35.0` | Drift code generation and schema tooling | MIT | [simolus3/drift](https://github.com/simolus3/drift) | Pub.dev marks it active; published five days before this decision; Dart/Flutter development dependency. Keep the version aligned with `drift`. |
| `sqlite3` | `3.6.0` | Bundled SQLite bindings used by Drift | MIT | [simolus3/sqlite3.dart](https://github.com/simolus3/sqlite3.dart) | Pub.dev marks it active; published two days before this decision; prebuilt native support for Android armv7a, arm64, x86, and x64, plus iOS, macOS, Linux, Windows, and web. |
| `file_picker` | `13.1.0` | Native file selection with extension filtering and byte-stream access | MIT | [vicajilau/flutter_file_picker](https://github.com/vicajilau/flutter_file_picker) | Pub.dev marks it active; published within a day of this decision; Android, iOS, Linux, macOS, Windows, and web. The v13 API exposes `readAsByteStream()` and moves length lookup to an async method, which fits managed-copy import. Verify the new maintainer/repository history before release. |
| `path_provider` | `2.1.6` | Application-controlled database and managed-copy directories | BSD-3-Clause | [flutter/packages path_provider](https://github.com/flutter/packages/tree/main/packages/path_provider/path_provider) | Flutter-owned and active; published three months before this decision; Android SDK 24+, iOS 13+, Linux, macOS 10.15+, and Windows 10+. |
| `path` | `1.9.1` | Cross-platform path joining and normalization | BSD-3-Clause | [dart-lang/path](https://github.com/dart-lang/path) | Dart SDK-owned and intentionally low-churn; active/stable; Android, iOS, Linux, macOS, Windows, and web. |

Compatibility conclusion:

- Flutter 3.47.4/Dart 3.13.3 is newer than the minimum Dart SDK advertised
  by `dartchess` (Dart 3.3) and is suitable for the selected package line.
- Drift 2.35.0, `drift_flutter` 0.3.1, and `drift_dev` 2.35.0 are selected as
  one aligned family. `sqlite3_flutter_libs` is intentionally excluded:
  version 0.6.0 is obsolete and the package documentation directs users of
  SQLite 3.x to use `sqlite3` directly.
- `file_picker` is suitable for selection and streaming, but the Android
  adapter must still be tested for persistent document permissions, seek, and
  range-read behavior in T008. The MVP must copy selected content into
  app-controlled storage before indexing.
- `dartchess` and `chessground` are reciprocal-license dependencies. Their
  GPL-3.0 terms must be reviewed before distributing a closed-source or
  proprietary build. The current plan may use them for development, but a
  distribution decision is required before release; this is not silently
  treated as an MIT/BSD-compatible dependency set.

Package evidence:

- [dartchess](https://pub.dev/packages/dartchess)
- [chessground](https://pub.dev/packages/chessground)
- [drift](https://pub.dev/packages/drift)
- [drift_flutter](https://pub.dev/packages/drift_flutter)
- [drift_dev](https://pub.dev/packages/drift_dev)
- [sqlite3](https://pub.dev/packages/sqlite3)
- [sqlite3_flutter_libs deprecation notice](https://pub.dev/packages/sqlite3_flutter_libs)
- [file_picker](https://pub.dev/packages/file_picker)
- [path_provider](https://pub.dev/packages/path_provider)
- [path](https://pub.dev/packages/path)

## T004 — Minimum supported Android API

### Decision

Set `minSdk` to Android API **24** (Android 7.0), and use the Flutter
3.47.4-generated Android project defaults for compile and target SDK values.

### Reasoning

1. Flutter 3.47.4's Android Gradle utility defines the generated minimum as
   API 24. This keeps the app on the supported default rather than overriding
   the framework with an older compatibility target.
2. The selected `path_provider` 2.1.6 explicitly supports Android SDK 24+.
   It is required for durable application-controlled database and managed-copy
   directories.
3. `file_picker` historically supports API 21+, so it does not force a
   higher minimum, but it does not remove the API 24 constraint established by
   Flutter and `path_provider`.
4. API 24 provides the Android document/storage behavior needed for the
   managed-copy MVP without granting broad filesystem permissions. The picker
   returns an opaque provider reference; the adapter reads it and copies the
   bytes into the app's private documents directory. T008 must still verify
   persistent URI access, stream length, seek/range support, and behavior across
   at least two document providers.
5. The app does not need broad external-storage access for the MVP. App-private
   storage avoids legacy storage permissions and makes database/source recovery
   behavior more predictable. Any future index-in-place mode remains
   conditional on provider capabilities and will not lower `minSdk`.

Local framework evidence:

```text
rg -n "minSdkVersionInt|minSdkVersion" \
  /Users/lberrios/Source/flutter/packages/flutter_tools/lib/src/android/gradle_utils.dart
```

This located `minSdkVersionInt = 24` and `minSdkVersion = '24'` in the
Flutter 3.47.4 checkout.

Additional evidence:

- [Flutter breaking-change index](https://docs.flutter.dev/release/breaking-changes)
- [path_provider Android support matrix](https://pub.dev/packages/path_provider)
- [file_picker compatibility chart](https://pub.dev/packages/file_picker)
- [Android Storage Access Framework overview](https://developer.android.com/guide/topics/providers/document-provider)

### T002-T004 exit status

Complete. These decisions do not require a change to the architecture in
`plan.md`. T008 remains the required empirical check for provider-specific
seek and persistent-permission behavior before implementation of file access.

## T005 — `dartchess` parser probe

### Probe and command

The disposable project is under
`research/prototypes/dartchess_probe/`. It pins `dartchess: 0.13.1` and runs
without Flutter:

```text
cd /Users/lberrios/Source/pgn-training-reader/research/prototypes/dartchess_probe
/Users/lberrios/Source/flutter/bin/cache/dart-sdk/bin/dart pub get
/Users/lberrios/Source/flutter/bin/cache/dart-sdk/bin/dart format bin
/Users/lberrios/Source/flutter/bin/cache/dart-sdk/bin/dart run bin/probe.dart
```

### Observed result

The probe passed for all requested inputs:

- A conventional game parses with standard headers and result.
- `SetUp` plus `FEN` produces the expected initial position and white
  side-to-move from the FEN active-color field.
- Brace comments are retained on the move node.
- `$1` is retained as NAG 1.
- A single variation is represented as an additional child of the relevant
  tree node.
- A variation nested inside another variation is represented by another child
  subtree; the parser does not flatten it.

The observed API is `PgnGame.parsePgn`, `PgnGame.startingPosition`, and the
`PgnNode`/`PgnChildNode` tree. Full move-tree parsing is therefore viable for
the on-demand content adapter, while the lazy/header-only API remains useful
for indexing.

### Null moves in variations (2026-12-23)

`dartchess 0.13.1` parses `Z0`, `--`, `0000`, and `@@@@` into a node whose SAN
is `--`, and `parseSan('--')` returns null. Books use them in side lines to show
a threat. The adapter handles them as follows (FR-012a):

- The innermost variation whose own line contains the null move becomes a
  parenthesized starting comment on the first sibling, the move it replaces. The
  text keeps move numbers, NAGs, comments, and nested variations. All four
  spellings are written as `--`; the source bytes keep the original.
- Keeping the line up to the null move was rejected. Its last move would become
  a terminal node, which puzzle evaluation scores as a completed answer. If the
  null move had alternatives, one of them would also become the main reply.
- The text is a starting comment because completion markers are searched only in
  ordinary comments, so a sign quoted from the variation marks nothing.
- Moves in the variation are still checked for legality, with the turn passed
  and any en passant right cleared. Passing while in check is illegal.
- Consequence: a learner who plays the first move of such a variation gets an
  ordinary wrong move, because the move is no longer in the tree.

## T006 — Custom-tag retention and export

### Probe and command

`bin/export_probe.dart` parses a PGN containing `X-ContentType`,
`X-ExerciseId`, and an otherwise unknown `X-Uncatalogued` tag, exports it with
`PgnGame.makePgn()`, and parses the export again:

```text
/Users/lberrios/Source/flutter/bin/cache/dart-sdk/bin/dart run bin/export_probe.dart
```

### Observed result and adapter decision

The unknown `X-Uncatalogued` key and value survived parse → `makePgn()` →
parse. `makePgn()` also added the library's default standard headers (`Site`,
`Date`, `Round`, `White`, and `Black`) when they were absent. No custom-tag
preservation adapter is required for `X-` tags with `dartchess 0.13.1`.

The production adapter must still treat the original source bytes as
canonical and must not use a parse/export round trip during import, because
export normalizes header presence and formatting. Unknown standard tags and
provider-specific encoding behavior remain separate preservation tests.

## T007 — Chunked PGN boundary scanner probe

The disposable experiment is under
`research/prototypes/pgn_scanner_probe/`. It carries state across chunks for
tag strings, escaped tag quotes, brace comments, semicolon comments, and
recursive variation depth. It only discovers top-level `[Event ...]` starts;
it is not production code.

Command:

```text
cd /Users/lberrios/Source/pgn-training-reader/research/prototypes/pgn_scanner_probe
/Users/lberrios/Source/flutter/bin/cache/dart-sdk/bin/dart format bin
/Users/lberrios/Source/flutter/bin/cache/dart-sdk/bin/dart run bin/probe.dart
```

The experiment passed with identical ranges for chunk sizes 1, 2, 7, 64, and
4096 bytes, plus explicit splits inside a tag, brace comment, semicolon
comment, move token, and recursive variation. The three fixture blocks emitted
these byte ranges:

```text
0..243, 243..309, 309..373
```

An `[Event ...]` string inside either comment type and an `[Event ...]` line
inside a variation did not create a false boundary. The final block ends at
EOF. The production scanner must retain equivalent lexical state and must
add malformed-block diagnostics; neither behavior is implemented by this
research-only experiment.

## T008 — Android document-provider probe

The manual spike is under
`research/prototypes/android_file_probe/`. `ProbeActivity.java` uses
`ACTION_OPEN_DOCUMENT`, attempts persistable read permission, reads the
provider-reported length, seeks with `FileChannel.position`, and requests two
non-overlapping ranges. The procedure requires running the same PGN through at
least two providers and recording authority, persistence, length, seek, range,
and post-restart results.

The intended baseline providers are Android Downloads and Media/Documents;
Google Drive should be added when available. A provider that cannot offer
stable length, seek, and repeatable range reads is classified as stream-only
and must use managed-copy import.

The probe was built and installed on the Pixel 9 emulator (`emulator-5554`).
The same 235-byte UTF-8 PGN fixture was placed in Downloads and shared-storage
Documents and selected through `ACTION_OPEN_DOCUMENT`.

| Provider-backed location | URI authority | Persistable permission | Reported length | Seek | Range reads |
| --- | --- | ---: | ---: | ---: | --- |
| Downloads | `com.android.providers.downloads.documents` | true | 235 | true | offset 0: 32/32; offset 203: 32/32 |
| Shared storage/Documents | `com.android.externalstorage.documents` | true | 235 | true | offset 0: 32/32; offset 203: 32/32 |

The selected URIs were:

```text
content://com.android.providers.downloads.documents/document/raw%3A%2Fstorage%2Femulated%2F0%2FDownload%2Ft008_downloads.pgn
content://com.android.externalstorage.documents/document/primary%3ADocuments%2Ft008_external.pgn
```

Both providers therefore support the MVP probe's required permission, length,
seek, and range-read operations on this emulator. This is provider-specific
evidence, not a universal guarantee: other providers may be stream-only and
must fall back to managed-copy import. The probe procedure remains available
for a real reference device and for future providers.

## T009 — MVP import storage decision

**Decision (2026-09-28):** Use a managed, byte-for-byte copy in
application-controlled storage for every MVP import. Index and retrieve PGN
blocks from that completed copy. The selected document remains the user's
canonical source; the managed copy is a local snapshot, not a rewritten PGN.
Record its source identity and fingerprint so a later re-import can detect a
changed selection instead of silently reusing stale byte ranges.

T008 showed that Downloads and shared-storage Documents on the Pixel 9
emulator both allowed persistent permission, a reported length, seeking, and
two complete range reads for a 235-byte fixture. That is useful evidence for
an eventual index-in-place mode, but does not establish the same behavior for
other providers, larger files, or access after an app/device restart. The
managed copy gives the scanner stable byte offsets and repeatable range reads
without depending on provider-specific seek or persistent URI behavior. Its
cost is local storage roughly equal to the PGN size, plus temporary space
during import; report that cost to the user before copying when size is known.

For a non-seekable provider, or one with unknown length or only transient
permission, open its sequential read stream and copy in bounded chunks to a
temporary file in app-controlled storage. Do not require source seeks or a
known length to complete the copy; progress may show bytes copied without a
percentage. After the stream reaches EOF and the copy is closed and verified,
promote it to the managed source and begin indexing. If reading, copying, or
storage allocation fails, or the user cancels, discard the incomplete copy,
leave existing library data intact, and offer a retry or source reselection.
Never persist locators into an incomplete copy. A provider that cannot supply
even a readable stream cannot be imported; explain that the user must select a
readable source.

Index-in-place remains a later option behind the file-source interface. It
requires separate evidence for stable length, repeatable range reads, access
after restart, and source-change detection on the target provider. No MVP
import will rely on that option.

## T180 — Malformed PGN bounds

The requirements and T005–T007 evidence require preserving tags, annotations,
comments, recursive variations, and neighboring valid games, but they do not
set numeric parser limits. Phase 16 therefore adopts explicit implementation
bounds sized around the existing 8 MiB block-read cap:

- One PGN block: 8 MiB. Larger blocks are skipped with one sanitized
  diagnostic; indexing continues at a discovered next game boundary.
- One tag pair: 64 KiB. The scanner measures source bytes; the decoded header
  reader also caps a tag value at 64 Ki characters.
- One brace or semicolon comment: 1 MiB. The scanner does not retain comment
  data and marks an over-limit block malformed.
- Variation nesting: 256 levels. The scanner tracks the full delimiter depth
  to locate a safe block end but rejects the over-limit block before the
  recursive content parser runs.
- Content-tree conversion uses an explicit work stack so a long flat main line
  does not consume the Dart call stack.
- Header diagnostics: 32 per block; import diagnostics: 1,000 per job. Excess
  diagnostics are omitted while scanning/indexing continues.

These are conservative engineering caps, not PGN format maxima or empirically
derived Android device thresholds. They keep malformed metadata, comments,
recursive variation conversion, and diagnostic storage bounded while leaving
normal chess games and the tested nested variation fixtures intact. Raise a
cap only after measuring memory and stack use on the minimum supported Android
device and retain the valid-neighbor recovery tests.

## T010 — Lifecycle signals and active-time policy

**Decision (2026-09-28):** Observe Flutter's application lifecycle with
`AppLifecycleListener` (or `WidgetsBindingObserver.didChangeAppLifecycleState`
if the observer is integrated into an existing binding owner). Flutter
currently exposes `resumed`, `inactive`, `hidden`, `paused`, and `detached`.
On Android, `inactive` can mean that the activity lost focus while still
visible, or is partially obscured; `hidden` is synthesized before a transition
to `paused`; `paused` means the app is no longer visible. `detached` means the
Flutter engine has no host view. Android's underlying Activity callbacks
include `onPause`, `onStop`, and `onDestroy`, but `onDestroy` is not guaranteed
when the process is killed.

The selected timing policy is conservative and idempotent:

- Count time only while Flutter reports `resumed` and the active puzzle attempt
  is in its running state.
- On any transition away from `resumed` (`inactive`, `hidden`, `paused`, or
  `detached`), immediately capture the monotonic boundary and close the current
  timing segment. Treat duplicate or skipped notifications as harmless; closing
  an already-closed segment is a no-op.
- Start a new segment only when the app returns to `resumed` and the same
  attempt/session is still explicitly running. A user-paused or finalized
  attempt remains stopped.
- Navigation away and explicit pause use the same close operation even when
  the app lifecycle remains `resumed`.
- Persist the close boundary transactionally with accumulated active time.
  Lifecycle callbacks are best-effort and may not arrive before process death;
  recovery therefore closes any persisted open segment at its last safe
  persisted boundary and excludes all unknown time after that boundary.

`inactive` is intentionally a stop signal even though Android may leave the
activity partially visible: a system dialog, notification shade, focus loss, or
app switch must not add uncertain user study time. Flutter's lifecycle
documentation explicitly warns that applications must not rely on receiving
every state notification. The implementation must not depend on a final
`detached` or Android `onDestroy` callback for correctness.

Evidence:

- [Flutter `AppLifecycleState`](https://api.flutter.dev/flutter/dart-ui/AppLifecycleState.html)
- [Flutter `AppLifecycleListener`](https://api.flutter.dev/flutter/widgets/AppLifecycleListener-class.html)
- [Flutter `WidgetsBindingObserver`](https://api.flutter.dev/flutter/widgets/WidgetsBindingObserver-class.html)
- [Android activity lifecycle](https://developer.android.com/guide/components/activities/activity-lifecycle)
- [Android process lifecycle and process death](https://developer.android.com/guide/components/activities/process-lifecycle)


## T011 — Benchmark fixtures and reference Android device

**Recorded:** 2026-09-28.

### Reference device

Use the paired physical **Samsung Galaxy S25** (`SM-S931B`, device code
`pa1q`) as the reference Android test device. It reports Android 16 (API 36),
build `BP4A.251205.006`, and is reachable through ADB wireless debugging.
Record the device model, OS/API level, build, and app build with each benchmark
run; results from the Pixel 9 emulator used for T008 are not the reference
baseline.

Observed with `adb devices -l` and `adb shell getprop`:

```text
manufacturer=samsung
model=SM-S931B
device=pa1q
android=16
api=36
build=BP4A.251205.006
```

### Target PGNs

Use the PGN already on the reference device as the deterministic source corpus:
`Download/Quick Share/The Woodpecker Method (September 2024).pgn`. On
2026-09-28 it was 740,417 bytes and contained 1,167 top-level `[Event ...]`
blocks. Its SHA-256 was
`39081950cb746be03af47cdce7577aac8f685ec25cb85473dce4b8299b58ba12`.
The file remains on the device and is not copied into the repository.

Define two generated benchmark targets from complete blocks in that source,
preserving source order and cycling the source corpus as needed:

| Target fixture | Top-level blocks | Purpose |
| --- | ---: | --- |
| `benchmark_10000.pgn` | 10,000 | Import/index throughput and memory benchmark |
| `benchmark_100000.pgn` | 100,000 | Large-file scaling and resume benchmark |

The fixture generator must stop at the exact target block count, write complete
PGN blocks with valid separators, and use byte-for-byte source blocks. Keep
generated copies outside version control and use the source hash above to
identify the input. The source
corpus is smaller than either target, so repeated blocks are expected and these
fixtures measure scanner/index scaling rather than content uniqueness. T182
records measured results for the 10,000-block target; the 100,000-block target
is the stress target.

### T182/T183 host-run limitation (2026-10-01)

The reference device and its Woodpecker source are not attached to this host
session. A separate sanitized synthetic benchmark was run with 10,000 and
100,000 repeated 84-byte complete blocks to exercise the real importer,
disk-backed Drift index, paginated search, and selected-block parser pipeline.
Those host measurements are recorded in
[`performance-results.md`](performance-results.md); they must not be treated
as runs of the Woodpecker-derived target fixtures or as reference-device
results. The exact source-derived fixture requirement above remains in force
for the Galaxy S25 validation.
