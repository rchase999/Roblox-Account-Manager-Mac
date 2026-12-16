# Architecture

The app is a native macOS application built with Swift Package Manager. The package has two main targets and two corresponding test targets. It requires macOS 13 or later. For the SDK and build commands, see [Build, test, and release](../development).

## Package layout

| Path | Purpose |
| --- | --- |
| `Sources/RAMacApp` | SwiftUI and AppKit views, app lifecycle, account store, and window controls. |
| `Sources/RAMacCore` | Account persistence, Roblox services, launch handling, diagnostics, backups, and update checks. |
| `Tests/RAMacAppTests` | Tests for app-level behavior, views, and window support. |
| `Tests/RAMacCoreTests` | Tests for core services, storage, launch handling, and updates. |
| `scripts` | Build, smoke-test, signing, and release packaging scripts. |
| `packaging/Info.plist` and `VERSION` | App bundle metadata and marketing version. |

## Launch and account boundaries

`AccountStore` connects the interface to the core services. `ParallelRobloxLauncher` checks the installed Player version before launch with `openUpdater: false`. Only an explicit updater request can open the installer after a running-client check. The sidebar status is independent of failed-launch recovery. Selection changes invalidate pending retries.

Saved launches and resumes use `AccountStore.evaluateReview` for both preview and confirmation. `LaunchReview` holds the display rows. The store retains the request and verifies the account list, destinations, settings and placements before execution. A changed review needs a new approval. A stale or canceled approval cannot launch the replacement request.

`AccountRepository` stores account metadata. `KeychainVault` stores sign-ins and private server links. `KeychainProfileNoteVault` stores notes separately. Treat session values, tickets, private server links, and notes as private. Do not add them to logs, diagnostics, analytics, or normal backups.

`RobloxAPIRedirectPolicy` restricts Roblox API redirects to the original HTTPS host and standard port. The ticket request checks the response status before accepting a ticket. For the official client, Stop checks the recorded process identifier, start time and bundle before requesting termination.

## Finding the right code

- For account selection and launch controls, start with `ContentView`, `AccountDetailView`, and `BatchLaunchDock` in `Sources/RAMacApp`.
- For game links and server selection, see `RobloxGameReference`, `RobloxAPIClient`, and `ServerChooserView`.
- For finding friends and joining them, see `PlayerDiscoveryService`, `JoinAssessmentService`, and `FriendRelayService`.
- For window layouts, see `WindowLayoutController` in the app target and `WindowArrangement` in the core target. Window control uses macOS Accessibility permission.

Related tests are in `Tests/RAMacAppTests` and `Tests/RAMacCoreTests`.

## Backups and updates

`MigrationPreview` reads the current user's original metadata or a selected backup, then checks the source again before import. `MetadataArchiveService` matches Roblox user IDs and remaps Launch Set assignments. `MetadataImportTransaction` locks the destination, rechecks the saved revision and stages the four metadata files and their backups. A journal records checksums and an optional receipt for a Keychain write. Recovery runs before the repositories load. The journal contains no private links or sign-ins.

`PrivateMetadataFile` stages new files with owner-only access before replacement. Import resolves source groups into fixed Launch Set membership. Existing local sets keep dynamic group selection. Saved game fields keep only recognized numeric place IDs. `LaunchSet` and `LaunchSetGame` use `needsServerSelection` when a private choice cannot transfer. The flag defaults to false in older files.

`SoftwareUpdateService` validates downloaded updates and supports backup and restore. Ad hoc builds use manual updates. Release packaging requires a certificate fingerprint from an independent, trusted release record. See [signing and release checks](../development#release).

The updater checks the release asset digests, published checksum, update signature, app identity, code-signing certificate, and both supported processor architectures. It keeps a backup of the installed app and can restore it if replacement fails. Preserve those checks and recovery behavior when changing updates. A normal update must not need administrator privileges.

## Testing a focused change

Use `swift test --filter TestName` to run a related test while working. For example, `swift test --filter MetadataArchiveTests` exercises the backup code. The [development guide](../development) lists the broader checks and explains that the smoke test replaces the app in `dist`.

Launch and network tests use controlled inputs. They do not check whether a real account can join a game. Use test data rather than real account details, session values, or private links in fixtures and logs.

CI runs Swift tests, a strict-concurrency check, a release build, script checks, and a packaged-app smoke test.
