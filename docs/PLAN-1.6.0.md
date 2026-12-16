# Roblox Account Manager Community 1.6.0

## Primary goal

Before starting a saved Launch Set or resuming a session, each Mac user can see which accounts will start, which game and server choice each will use, and which accounts need attention. Community asks before replacing a known missing private server with public matchmaking and leaves active games open.

**Scope** · Based on Community 1.5.0 build 150 at `a651068`. The first milestone is a working review of a saved set with mixed games, a missing private server and an account already playing.

**Windowed layout** · Make account details, batch controls, Launch Sets and the review usable without full screen. At the main window's current minimum of 900 × 600 and at 1024 × 700, check that controls reflow, long lists scroll, and keyboard users can reach the primary and cancel actions. Repeat after resizing back from a larger window.

### What the user sees

For a four-account Launch Set, **Review Launch** might show the following.

| Account | Game | Server | Result |
| --- | --- | --- | --- |
| Alex | Orchard | Roblox chooses a public server | Ready |
| Bea | Harbor | Saved private server | Ready |
| Cam | Harbor | Private server missing | Choose a server |
| Dev | Orchard | Already playing | Leave running |

**Launch 2 Ready Accounts** starts Alex and Bea only. **Choose a server** lets Cam pick an accessible private server or explicitly choose public matchmaking. **Cancel** starts nobody. If Bea's access changes before confirmation, refresh the review and ask again.

## Phase 0 — Confirm current behavior

**How this serves the primary goal** — Establish where Community chooses a destination today and which choices a user can still change before a game starts.

Read the [user guide](USER_GUIDE.md) sections on imports and Running Accounts, the [1.5.0 audit](SECURITY-AUDIT-1.5.0.md) sections on files and Player control, and the [development checks](DEVELOPMENT.md). The following references point to the baseline. Recheck the symbols if lines move. Run from the repository root on a development branch before changing code.

| Existing entry point or pattern | Behavior to reuse or account for |
| --- | --- |
| [AccountStore.swift](../Sources/RAMacApp/AccountStore.swift) lines 2086–2150, `runLaunchSet(_:requestID:)` | Expands local groups and explicit accounts, drops running or missing accounts, and may pause for a public server or player picker. Capture the requested list before filtering. |
| [AccountStore.swift](../Sources/RAMacApp/AccountStore.swift) lines 79–95, 1243–1268 and 2830–2867, `resumeLastSession(accountIDs:useAnotherPublicServer:)` and `launchBatch(placeText:server:skipPublicServerPreflight:skipHealthPreflight:rememberSelection:requestID:)` | Resume builds destinations separately. A per-account game overrides the shared game. A missing private reference must remain distinguishable from an intentional public choice. |
| [RunningAccountsView.swift](../Sources/RAMacApp/RunningAccountsView.swift) lines 166–214 and [AccountStore.swift](../Sources/RAMacApp/AccountStore.swift) lines 2944–2977 | The public fallback switch starts on. A failed public check or insufficient space can change the destination automatically. |
| [AccountStore.swift](../Sources/RAMacApp/AccountStore.swift) lines 936–980, 1314–1347 and 2921–3019 | Reuse `checkPlayer(openUpdater: false)`, `checkAccounts(_:)`, `verifyPublicServer` and `privateServerTargets`. Today a blocked batch pauses for review, while an all-ready batch goes straight to launch. |
| [MigrationPreview.swift](../Sources/RAMacCore/MigrationPreview.swift) lines 136–195 and [MetadataArchive.swift](../Sources/RAMacCore/MetadataArchive.swift) lines 51–78 | Import and normal export can remove private choices. Earlier data may already be indistinguishable from intentional public matchmaking. |

**Verify** — Run the focused baseline below. Record which account IDs, games, server types and launch counts the fixtures produce for mixed sets, private denial, full public servers and resume. Use disposable identities and mock launchers throughout development.

```sh
swift test --filter 'AccountStoreBatchTests|MigrationPreviewTests|MetadataArchiveTests|MetadataImportTransactionTests'
```

**Guard** — Keep the installed manager, user libraries, live Player and updater untouched. The 1.5.0 audit recorded 331 passes and 10 opt-in skips across two environments. Record fresh results for 1.6.0.

### Baseline at a651068

The focused run passed all 109 tests, including 83 app tests and 26 core tests. These [batch fixtures](../Tests/RAMacAppTests/AccountStoreBatchTests.swift) use synthetic accounts and a mock launcher.

| Fixture | Observed before v1.6.0 |
| --- | --- |
| Mixed Launch Set | Two starts immediately. The first account joins game 111 with public matchmaking, the second joins private game 222 with its own settings. Resuming the second starts only that account. |
| Private access denied | Zero starts before confirmation. Only the allowed account starts after review. |
| Public session with an expired server | Zero starts with fallback off. With fallback enabled both accounts start, one on the original public server and the other in public matchmaking. |
| App-only resume | The first account stays open. Only the second starts again. |

The public-server fixture has six free slots. Add explicit full-server and lost-capacity tests in Phase 3. Window resizing needs desktop verification in Phase 4.

## Phase 1 — Remember when a server needs replacing

**How this serves the primary goal** — Users can distinguish a deliberately public game from a saved private game whose server was removed during transfer.

1. Follow [LaunchSet.swift](../Sources/RAMacCore/LaunchSet.swift) lines 47–77 and 141–179. Add an optional indication that the shared server or an individual game needs a fresh choice. Store only that fact. Preserve the existing representation for deliberate automatic matchmaking.
2. Follow the redaction and ID mapping in [MetadataArchive.swift](../Sources/RAMacCore/MetadataArchive.swift) lines 51–78 and 128–205 and [MigrationPreview.swift](../Sources/RAMacCore/MigrationPreview.swift) lines 136–195. Set the indication when a private link is omitted, declined or unusable, or a local server ID cannot transfer. Remap it with the corresponding game and account. Keep fixed membership for imported groups and preserve existing local sets on reimport.
3. Use the shared and per-account selectors in [LaunchSetsView.swift](../Sources/RAMacApp/LaunchSetsView.swift) lines 245–265 and 392–422 and [AccountLaunchOptions.swift](../Sources/RAMacApp/AccountLaunchOptions.swift) lines 4–70. Clear the indication only for a deliberate server choice. Editing a name or reopening a set must leave it intact. If a private reference still exists but is unavailable, block that row and offer repair.

**Verify** — Extend [MigrationPreviewTests.swift](../Tests/RAMacCoreTests/MigrationPreviewTests.swift) lines 17–54 and 153–206 and [MetadataArchiveTests.swift](../Tests/RAMacCoreTests/MetadataArchiveTests.swift) lines 25–85 and 130–185. Cover old files with absent fields, redacted export and reimport, trusted private-link opt-in, per-account remapping, relaunch, repeated import and repair. Check that no link or access code enters a default backup or journal.

**Guard** — A previously stripped v1.5 choice cannot be reconstructed. Display its actual current destination as public and allow editing. Never infer private intent from a name. Include the indication in new backups and document that older readers may ignore the new safeguard.

## Phase 2 — Show the actual launch before starting

**How this serves the primary goal** — Users can spot an unexpected account, destination or setting while there is still time to correct it.

1. Separate destination calculation and readiness checks from the launch work in [AccountStore.swift](../Sources/RAMacApp/AccountStore.swift) lines 2086–2150 and 2830–3038. Reuse the same calculation for review and execution. Use one row per requested account, deduplicating direct and group selections. Show missing accounts, already-running accounts, app-only entries, per-account games, effective settings and window placement. Do not hide a selected account because a list is filtered.
2. Follow the existing health and server checks from Phase 0. Use the resolved game ID when a private share points to a different place, following [AccountStore.swift](../Sources/RAMacApp/AccountStore.swift) lines 3300–3334 and 3431–3466. Display names, game IDs, server types and actionable reasons. Keep links, codes, session values and private request objects out of the view model, logs and reports.
3. Extend [BatchReadinessView](../Sources/RAMacApp/AccountLaunchOptions.swift) lines 72–114 with ready, blocked and already-running counts, per-row fixes, **Recheck**, **Cancel** and a launch button that names the ready count. A missing, outdated or unverifiable Player blocks confirmation. Reuse existing sign-in and retry controls. All-ready saved launches still show the review.
4. Wire the normal and pinned set actions at [LaunchSetsView.swift](../Sources/RAMacApp/LaunchSetsView.swift) line 129 and [ContentView.swift](../Sources/RAMacApp/ContentView.swift) line 211. For a deferred public-server choice, keep the request identity through the picker. For **Choose a player**, keep the existing friend flow and its confirmation separate. Do not add a second prompt to ordinary direct launches or the Game Library.

**Verify** — Follow [AccountStoreBatchTests.swift](../Tests/RAMacAppTests/AccountStoreBatchTests.swift) lines 1353–1413, 1505–1624, 1708–1742 and 2087–2118. Test the four-row example, all-ready, none-ready, duplicate membership, changed share destination, deferred picker, hidden selections and unavailable Player. Assert zero launch tickets, process starts, stops, updater opens, layout changes and history writes before confirmation and after cancellation.

**Guard** — Do not call `executeBatch` to simulate a preview. It can start a client, change selection and record results. Keep a review in memory and scoped to its originating request. A stale window cannot confirm another window's launch.

## Phase 3 — Confirm only what the user reviewed

**How this serves the primary goal** — A retry, resume or late network reply cannot silently start an extra account or switch servers.

1. In [RunningAccountsView.swift](../Sources/RAMacApp/RunningAccountsView.swift) lines 166–214, default **Use another public server** to off for each resume. If a previously selected public server is full or gone, offer another public destination explicitly and reflect it in the review before launch. A failed connection calls for **Recheck**. A private destination can never use the public fallback switch.
2. Follow `invalidateLaunchRetries()`, `batchReviewID` and `launchReadyAccounts(expectedID:)` in [AccountStore.swift](../Sources/RAMacApp/AccountStore.swift) lines 1029–1161. Bind confirmation to one review and consume it once. Refresh running accounts, sign-ins, Player readiness, server access and capacity. Compare the ready subset, effective game, server identity, settings and layout with what was approved. If they changed, show the updated rows and require a new confirmation. An obsolete reply cannot revive a dismissed review.
3. Invalidate pending work on account removal, group edits, sign-in changes, private server edits or deletion, and selection changes. Reuse [AccountStore.swift](../Sources/RAMacApp/AccountStore.swift) lines 1163–1268 for partial results and session preservation. Keep failed or skipped rows visible. A retry includes only the previously failed accounts still selected and eligible. Leave newly running games alone.

**Verify** — Extend [AccountStoreBatchTests.swift](../Tests/RAMacAppTests/AccountStoreBatchTests.swift) lines 1472–1624, 1743–1812 and 1855–1987. Simulate access revoked between review and confirmation, a deleted server, lost capacity, account switches, two rapid clicks, cancellation during refresh, partial success and a client starting elsewhere. Verify exact launch IDs and destinations and at most one start per approved account.

**Guard** — A check cannot reserve space on Roblox. Report a race at launch as an individual failure. Never silently substitute another server, automatically stop a client or replay a stale request. Preserve the final passive version check and active Player protection in [RobloxLauncher.swift](../Sources/RAMacCore/RobloxLauncher.swift) lines 367, 464 and 1381–1396.

## Phase 4 — Verify the upgrade and release

**How this serves the primary goal** — Users can upgrade from v1.5.0 with their own library intact and trust that only the launches they approve will start.

- Repeat Phase 0 fixtures against v1.6.0. Verify the example end to end, including cancellation and fresh review after a server change. Confirm ordinary direct launches, Game Library, friend joins and website actions retain their existing behavior.
- Review the changed call sites with the checks below. Trace every result, including closures and retry paths. Only an explicit action may open the updater. Only confirmed execution may request a launch ticket. Check that review data excludes private values.

```sh
rg -n 'openUpdater: true|authenticationTicket\(|executeBatch\(|allowPublicFallback|launchReadyAccounts\(' Sources
rg -n 'privateServerID|privateServerLink|accessCode|linkCode|savedServer' Sources/RAMacCore/{MigrationPreview,MetadataArchive,LaunchSet}.swift
swift test --filter 'AccountStoreBatchTests|AccountReconnectTests|RobloxLauncherTests|MigrationPreviewTests|MetadataArchiveTests|MetadataImportTransactionTests'
```

- Follow [DEVELOPMENT.md](DEVELOPMENT.md) lines 17–39 for the full suite, strict concurrency, universal build, signing policy, SDK and isolated desktop smoke checks. Test two Mac logins with distinct synthetic libraries. Exercise keyboard navigation, VoiceOver labels, long lists and closing the review with Escape. Record passes, skips and failures separately.
- Update the guides, changelog and release notes with fallback behavior, old backup limits and repair steps. Keep the installed app unchanged during development. Treat project signing, Keychain continuity and signed upgrade and rollback testing from the [audit checklist](SECURITY-AUDIT-1.5.0.md) as outstanding release checks. Use an approved test identity for a live launch only when it cannot interrupt an active game.

**Guard** — Keep local ad hoc builds out of public distribution. If live or signed verification is unavailable, record exactly what remains unverified. No automatic migration of another Mac user's data, cloud sync, background launches or changes to Roblox Player are proposed.

### Verification record · 2026-12-16 · 1.6.0 build 160

**363 of 373 unique tests passed across two Mac logins, including the opt-in window tests.** Ten opt-in tests were skipped (five live Player, three signing or update, two live window). No failures remain unresolved.

- The initial parallel run had six environment failures. Five Keychain tests returned `-25308`, and the temporary Probe app failed to launch with `OSLaunchdErrorDomain` code 125. A serial run excluding those six had 357 passes, 10 skips and zero failures.
- All six passed on the logged-in desktop under a second Mac login. With isolated data, that login also repeated 20 recovery, 21 reconnect and import, 20 launch review and four window tests successfully. The packaged app opened its main window with temporary storage.
- Resize checks covered 800 × 520 through 1120 × 720 points and back, a 420-point detail panel and a 540 × 280 parent window. Synthetic Return requested review and Escape canceled it. Full keyboard traversal and VoiceOver remain unverified.
- Native, universal and strict concurrency builds passed, along with SDK, release policy, shell syntax and documentation checks. The archive checksum, extracted file comparison and ad hoc signatures passed. Warnings remain for legacy Keychain APIs, AppKit actor isolation, a Foundation link key path and Xcode’s Intel build and debug module paths.

This candidate is for local use only. Project signing, a signed upgrade from 1.5, rollback, Keychain continuity across signed builds and live gameplay remain unverified.
