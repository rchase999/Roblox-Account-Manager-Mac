# Roblox Account Manager Community 1.5.0

## Primary goal

Each Mac user can bring over their own saved profiles, see which accounts need sign-in, and confirm Roblox Player is ready before starting a game. An interrupted import can resume without duplicate accounts or lost Community edits.

Proposed scope for the next minor release, based on Community 1.4.0 RC1 at `2907b60`. The first milestone is a read-only import preview.

## Phase 0 — Document the existing behavior

**How this serves the primary goal** — Confirm what can move safely and what requires the user to sign in again.

- Read [Backup and privacy](../docs-site/guide/backup.md) and [the user guide](USER_GUIDE.md). The standard archive carries account details, groups, recent games, favorites, and Launch Sets. Sessions, profile notes, and the saved private-server list stay with their original app. The optional private-link export needs explicit consent.
- Use [AccountRepository.swift](../Sources/RAMacCore/AccountRepository.swift) lines 26–47 and 92–95 to locate user-specific storage and understand backup recovery. Recovery can rewrite files. Read a temporary copy when previewing a previous installation.
- Use [MetadataArchive.swift](../Sources/RAMacCore/MetadataArchive.swift) lines 51–180 for the supported archive format, limits, ID mapping, and merge rules. Check [AccountStore.swift](../Sources/RAMacApp/AccountStore.swift) lines 2050–2087 for the current write sequence.
- Verify with synthetic empty, damaged, overlapping, and legacy single-group fixtures. Record expected counts and differences before building the interface.

### Baseline at 1.4.0 RC1

All 12 tests in `AccountRepositoryTests` and `MetadataArchiveTests` passed. A separate empty-folder check confirmed the loader leaves an absent directory untouched.

| Synthetic input | Observed result |
| --- | --- |
| Missing profile directory | Zero profiles, zero writes |
| Corrupt primary with one valid backup profile | Recovery restores one profile and rewrites the primary |
| One imported profile matching one local Roblox user ID | One total, zero added. The imported details replace local edits while the local UUID and note survive |
| One legacy profile with a single group | One profile with one group. Case variants of a group name collapse to a single entry |

The preview must isolate recovery writes and make conflicts visible. The 1.4.0 importer writes multiple related files in sequence, so interrupted saves need recovery across the whole import.

## Phase 1 — Preview and import profiles

**How this serves the primary goal** — Show what Community found and let the user resolve conflicts before committing changes.

- Extend **Diagnostics and Backup** using the file picker and size checks in [DiagnosticsView.swift](../Sources/RAMacApp/DiagnosticsView.swift) lines 36–55 and 79–95. Check the current user's v1.3 folder. If empty, offer **Choose Backup** and **Add Account**. Treat permission errors and corrupt files as distinct states.
- Preview changes with `MetadataArchiveService.importData`. Group profiles by Roblox user ID and show new, matching, and conflicting entries. Default to keeping Community edits. Preserve local UUIDs and remap Launch Sets, per-account settings, and window assignments. Resolve unsupported private-server references explicitly before any launch.
- Stage a validated result in the destination user's private storage. Recheck for changes before committing. Use a recovery journal for the multi-file save and restore the previous state on failure. Keep private links and sign-ins out of the journal. Prevent simultaneous imports.
- **Verify** with [MetadataArchiveTests.swift](../Tests/RAMacCoreTests/MetadataArchiveTests.swift) lines 25, 51, 85, and 130. Re-import twice, inject a failure after each write, restart, and verify the source is byte-identical, the prior state is recoverable, and no other Mac user's data appears.

## Phase 2 — Reconnect imported accounts

**How this serves the primary goal** — Give users a clear next action for every imported profile.

- Check newly imported IDs with `AccountStore.checkAccounts(_:)` at [AccountStore.swift](../Sources/RAMacApp/AccountStore.swift) line 1173. Show a count of accounts needing attention. Use [AccountHealthView.swift](../Sources/RAMacApp/AccountHealthView.swift) lines 4–25 and 77–121 for **Sign In Again** and **Retry Check**.
- Keep the user-ID check in `replaceSession(_:for:)` at line 1684. Ignore stale responses after removal or a newer sign-in. Distinguish locked Keychain access from connectivity errors in [AccountHealthService.swift](../Sources/RAMacCore/AccountHealthService.swift) lines 16–26.
- **Verify** correct and wrong identities, offline retries, denied Keychain access, cancellation, and a profile removed mid-check. Start from [AccountStoreBatchTests.swift](../Tests/RAMacAppTests/AccountStoreBatchTests.swift) lines 8 and 1601. Keep all fixture identities synthetic.

## Phase 3 — Check Player before launch

**How this serves the primary goal** — Explain update requirements early and let an active game finish uninterrupted.

- Call `ParallelRobloxLauncher.checkRobloxVersion(openUpdater: false)` from [RobloxLauncher.swift](../Sources/RAMacCore/RobloxLauncher.swift) line 456. Show ready, missing, outdated, or unavailable status. Offer the official updater only on user action and preserve the running-client check at line 1409.
- Reuse the controls in [RunningAccountsView.swift](../Sources/RAMacApp/RunningAccountsView.swift) lines 245–281. Keep the initial check independent of the failed-launch recovery state at [AccountStore.swift](../Sources/RAMacApp/AccountStore.swift) line 895. Invalidate retries after selection changes.
- **Verify** current, outdated, offline, and active-player cases with the fixtures at [AccountStoreBatchTests.swift](../Tests/RAMacAppTests/AccountStoreBatchTests.swift) lines 1558, 1581, and 1761. Confirm a check never quits a running game or launches an updater on its own.

## Phase 4 — Verify the release

**How this serves the primary goal** — Prove a real upgrade works on a shared Mac and retains each user's chosen settings.

- Follow [the development guide](DEVELOPMENT.md) for the full test suite, strict concurrency build, universal package checks, desktop smoke test, and signed Keychain continuity fixture. Record skips and platform failures separately.
- Test two macOS users with distinct synthetic data, including one with preexisting Community profiles. Exercise preview, cancel, repeat import, recovery, sign-in, and an approved test launch after Player is current.
- Review the changes for cross-user file access, private values in logs, stale launch retries, and silent overwrites. Document recovery and migration in the user guide. Publish only after verification of the signed package and its update path.
