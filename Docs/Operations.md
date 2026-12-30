# Development and operations

The editor runs locally. A native host links HiveKit. Web applications serve prebuilt files. There is no Hive database, hosted account service, application server or schema migration job. The [entity diagrams](EntityRelationships.md) describe ownership and references across documents, exports, memory and browser storage.

## Set up a checkout

For a first integration, start with [Your first project](GettingStarted.md). Run these commands at the repository root with macOS 14 or later, Swift 6.2, the macOS SDK and Xcode’s command-line tools. Simulator builds also need the iOS simulator SDK. Browser checks use Node 24, npm and installed Google Chrome.

```sh
swift --version
xcode-select -p
swift run Hive
```

For an optimized local bundle run `Scripts/package-app.sh`. It builds the executable and Swift resource bundle, validates the property list, creates the icon and verifies an ad hoc signature. Open `dist/Hive.app`. Reopen an already running editor after saving any work to use the new executable. For the separate Developer ID workflow see [Prepare a release](#prepare-a-release).

## Choose a change and its checks

| Change | Start here | Check from the repository root |
| --- | --- | --- |
| Swift, C++ or project encoding | [Package manifest](../Package.swift), [project archive](../Sources/Hive/ProjectArchive.swift) | `Scripts/check.sh` runs strict formatting checks and tests with compiler warnings treated as errors |
| macOS interactions or frame scheduling | [Workspace](../Sources/Hive/Workspace.swift), [clock](../Sources/Hive/DisplayClock.swift) | `HIVE_UI=1 Scripts/check.sh` also exercises an AppKit workspace and the real display-link lifecycle in a logged-in GUI session |
| Shared player on iOS | [SwiftUI player](../Sources/Hive/HivePlayer.swift), [example](../Examples/iOS) | `Scripts/check-ios.sh` compiles the target. `Scripts/smoke-ios.sh` builds a consumer and creates a temporary simulator for playback checks |
| Runner integration on iOS | [Dash host](../Examples/iOS/Sources/PipDemo/DashGameView.swift) | `HIVE_IOS_DASH=1 Scripts/smoke-ios.sh` also bundles the game |
| Web exporter or browser runtime | [WebExport](../Sources/Hive/WebExport.swift), [player](../Sources/Hive/Web/player.js), [Canvas backend](../Sources/Hive/Web/crowd.js) | Regenerate affected exports. Test a fresh page with `xcrun swift Scripts/check-web.swift Examples/Pip/Pip.html` and run consumer tests |
| Learning app | [Piplo](../Examples/Piplo/README.md) | `cd Examples/Piplo`, then `npm ci`, `npm test` and `npm run test:browser` |
| Public website | [Website setup and SEO](Website.md) | Regenerate pages, check the sitemap and test canonical URLs, share cards, browser flows and missing pages with the local Workers server |
| Documentation | [Index](README.md), [handbook builder](../Scripts/build-handbook.mjs) | Regenerate the handbook, review its diagrams and run its link checks as described below |

### Regenerate Piplo artwork

1. Open an editable master in [art](../Examples/Piplo/art). Save the edit as a regular project, then export the compact project to the matching `.hivepack`. Keep the names, dimensions and inputs expected by the consumer.
2. Run `Scripts/export-piplo.sh`. It sets `HIVE_PIPLO_DIR` and runs the Piplo Swift tests. They load existing masters and generate missing masters from the authored fixtures. The script writes the shared runtime, individual modules and [byte counts](../Examples/Piplo/src/hive/assets.json). For a new board add a typed module declaration and its React integration.
3. Run `npm test` and `npm run test:browser` in `Examples/Piplo`. These build the hosted site in `Examples/Piplo/dist/` and standalone file in `dist/Piplo.html`, then drive both in a fresh browser. To develop use `npm run dev` on port 5211. Use `npm run start` on port 5210 for the production preview.
4. For hosted deployment copy the complete built directory, including the hashed chunks and font. For an offline demo open the standalone HTML directly. Browser profiles are scoped to their storage area. Switching host, port or file URL can show fresh progress.

Keep authoring and delivery artifacts together when updating examples. A standalone ES module embeds its own runtime. Shared modules need their matching `runtime.js`. Editing [player.js](../Sources/Hive/Web/player.js) changes future exports. Re-exporting is how existing embeds receive those changes.

## Storage, recovery and upgrades

| Location | Ownership and recovery |
| --- | --- |
| User-selected `.hive` | Editable JSON, up to 256 MiB. An ordinary save compares the loaded file with the current on-disk bytes. If the file changed or disappeared, use **Save As** to preserve your edits separately before reopening. Keep explicit saves or version history. |
| `.hivepack` | Compact, validated project. Opening creates an editable copy. The uncompressed JSON limit is 256 MiB. Retain the source when testing a converter. |
| Imported artwork | The editor reads up to 32 MiB per SVG or Rive file and 64 MiB per bitmap file. Each decoded bitmap is limited to 67,108,864 pixels. Embedded data must also fit within the document limit after encoding. |
| `~/Library/Application Support/Hive/` | Each editing session writes a named draft after 650 ms without edits. Use **File → Open recovery draft…** to open one or the older `Draft.hive` as an unsaved copy. Save or Discard clears that session’s draft. |
| `Hive Review/` on the selected mount | Back up `Review.json` and all revision archives together. Restore a copy in a separate directory and verify history before resuming work. |
| `piplo:profile:1` | Progress, rewards and playback preferences on the current origin. Legacy profiles without a valid rate default to 120 and keep valid progress. **Reset demo progress** preserves playback preferences. |
| `.build/` and `dist/` | Local builds, reports and samples. Copy out results you wish to keep before cleaning a checkout. |

File coordination protects cooperating writers. An external program or offline sync service can still race a save. Use [shared review](Review.md) on a tested mount for concurrent editing and keep independent backups. Drafts and review snapshots contain project content, including embedded artwork. Limit access to the account and shared folders accordingly.

When changing document structure, supply missing-key behavior in decoding, update validation and add fixtures covering an older file, the new round trip, malformed data and supported exports. Compare decoded models across both JSON and HivePack. The archive header version and the project version serve different purposes. Keep the original before opening a file with an older editor.

For concurrent publishing use a mounted directory with locking and atomic replacement. [Review](Review.md) describes conflict handling. Runner settings and ordered levels merge together. Conflicting rule changes require manual resolution. Normal Save checks the previous file contents before writing. Use Save As to preserve local edits if the file was removed or changed externally.

## Diagnose a failure

| Symptom | First check |
| --- | --- |
| Web character appears blank | Inspect container dimensions and JavaScript responses. Serve ES modules over HTTP. For local double-click use the standalone HTML. |
| A scene looks still | Check reduced motion, the override, tab visibility, scroll position and the clip state. Input names are case-sensitive. Test a fresh foreground window. |
| 120 selected but 60 measured | Compare browser callbacks and player updates. Check that the action is running for the sample window. Follow the [refresh procedure](RefreshRates.md) and record display and power settings. |
| Old animation appears after export | Confirm the input master and output directory. Rebuild the consumer. Check the served module hash or the timestamp of the offline file. |
| Progress disappears | Inspect origin and storage permissions. A blocked storage write leaves progress in memory. Avoid clearing storage while debugging. |
| An import has missing features | Preserve the source. Check the [interchange limits](Riv.md) and conversion warnings, then inspect the imported hierarchy, timing and inputs. |
| iOS smoke test cannot boot | Run `xcrun simctl list devices available` and check installed runtimes. Use `HIVE_IOS_DEVICE` to specify an installed device type. |

## Build the offline handbook

The [reader](Handbook.html) contains pre-rendered diagrams. No diagram service is needed to read it. To update it from these Markdown chapters, use Node 24 and installed Chrome. Install the build tools into the ignored working directory.

```sh
npm install --prefix .build/handbook --ignore-scripts --no-save mermaid@11.17.2 marked@16.4.2 playwright-core@1.65.2
node Scripts/build-handbook.mjs
```

The [chapter list](../Scripts/handbook-sources.mjs) controls order and navigation labels. The builder checks chapter files, local destinations and internal links. A source digest lets the browser tests flag an outdated reader without installing the diagram generator in CI. It renders diagrams in an isolated browser before writing the HTML. Open the result, search for `MachineTransition` and inspect a large diagram at full size. External links and repository files still require their original locations.

## Prepare a release

Review the [release notes](../CHANGELOG.md). After committing the intended version and changes, run `Scripts/package-app.sh --candidate` from a clean Apple silicon checkout. This creates a uniquely named local ZIP, checksum, source revision and private debugging symbols under `dist/candidate-<version>-<build>-<revision>/`. It checks two launches of the extracted app in a temporary home. Keep this ad hoc build local. The distribution process below produces a separate archive.

1. Run [the full checks](Testing.md) with `Scripts/check-all.sh`. Review the clean checkout, choose a new version and build number in `Resources/Info.plist` and keep the prior ZIP available.
2. On the signing Mac, use an installed Developer ID Application certificate and a notarytool keychain profile. See [Apple’s notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow). Set `HIVE_SIGN_IDENTITY` to the full certificate name and `HIVE_NOTARY_PROFILE` to the profile name. Keep credentials outside the repository.
3. Run `Scripts/package-app.sh --distribution` on Apple silicon. This explicitly submits the app to Apple. It signs with hardened runtime and a secure timestamp, waits for notarization, staples the ticket and checks the extracted ZIP. Output under `dist/release-<version>-<build>/` includes a digest, revision record and private debugging symbols. The normal local build never submits a release.
4. Test the downloadable ZIP and adjacent digest with `Scripts/verify-release.sh path/to/archive.zip`. Try a browser download, first launch, save, close, reopen and export on a clean Mac at the minimum and current supported versions. Archive symbols privately for matching crash reports.
5. Publish only the verified ZIP and checksum under `web/downloads/` when ready. Update the page links, release notes, preview status and displayed size together. Run `HIVE_SITE_URL=https://hive.vimanyusharma.com node --test Scripts/check-site.mjs Scripts/check-seo.mjs` against the deployment and verify the downloaded archive again. For rollback restore the previous tested static deployment and matching download links. Preserve project copies before downgrading the editor.

### Additional release checks

- Run checks for each affected target. Exercise a fresh launch, save and reopen, a trigger, pause and resume, and one representative export on each changed delivery path.
- Compare generated files to their masters. Keep example assets, code, declarations, size records and documentation synchronized.
- Compare like workloads with the same build mode and hardware. Record runtime versions, viewport, timing method, sample count and raw data. Keep older measurements labeled when changing scenes.
- Check `git status --short` and `git diff --check`. Review generated files separately from source edits. Retain a tested prior bundle and project backups for rollback.
