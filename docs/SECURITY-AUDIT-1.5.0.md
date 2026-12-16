# Security review of Community 1.5.0

**16 December 2026 · Build 150 · Local candidate**

**Release decision — Hold public distribution.** The candidate addresses risks in profile imports, sign-ins, Player control and update delivery. The locally built app uses an ad hoc signature. The release still needs a verified project signature, Keychain continuity across signed updates and a successful installation and recovery test using the signed package.

## What users should do

- **Review older exports.** A backup saved in a shared folder may have broader permissions than intended. Review who can read it and replace it in a private location if necessary. A backup exported with private links is readable JSON. If an unintended recipient received a link, replace that link using the server's access settings. Changing the original file's permissions cannot recall copies.
- **Check accounts and servers before launching an imported set.** Imported groups become a fixed list of the source members. Reassign any skipped private servers before launching to avoid public matchmaking.
- **Finish active games before updating Player.** Community leaves an official Player from an older version unmanaged when the old record lacks its start time. Close that Player manually when ready.
- **Keep the local build separate from public distribution.** It requires manual updates. A changed signature can require fresh Keychain approval or a new sign-in.

## Scope and method

The review covered the Swift application and core library, Keychain helper, local JSON files, exports, WebKit sign-in windows, Roblox API requests, managed processes, software updates, release scripts and repository workflows. It combined source inspection with disposable profiles and files, simulated failures, local process fixtures and mocked service responses. It used synthetic account data only. There was no real Roblox sign-in, Player launch, game termination or update. The review did not determine whether past versions had been exploited.

The main risks were another local user reading shared files, a backup changing which accounts would launch, stale or concurrent writes, a server returning unexpected data, and an update being built or installed outside the intended chain of trust. A compromised OS, a privileged administrator, arbitrary code already executing as the logged-in user, Roblox's services, and Apple or Player telemetry are outside scope.

Severity estimates reflect the potential consequence before remediation and the conditions required. **High** means the issue could undermine trust in a distributed app. **Medium** means conditional disclosure, data loss or unintended account or process activity. **Low** means a narrower exposure or a defense that needed strengthening. Remediation refers to this source tree. It does not change copies already installed elsewhere.

## Findings and evidence

### Files, exports and imports

| Severity | Risk and conditions | Change and regression evidence |
| --- | --- | --- |
| Medium | In a local reproduction, the previous writer created a file with mode `0644` in a directory with mode `0755`. Another Mac user with directory access could read an export, including any opted-in private links. | [PrivateMetadataFile](../Sources/RAMacCore/PrivateMetadataFile.swift) stages files on the destination volume, clears inherited access grants on staging objects, verifies `0600` and renames the protected file into place. New metadata directories request `0700`. [PrivateMetadataFileTests](../Tests/RAMacCoreTests/PrivateMetadataFileTests.swift) cover new files, replacement, restored backups, redirected paths and unchanged parent permissions. |
| Medium | An imported group name could match a local group. Starting the imported Launch Set could then include unrelated signed-in accounts. | [MigrationPreview](../Sources/RAMacCore/MigrationPreview.swift) resolves group membership against source records, bounds the expansion and clears the group selectors before remapping IDs. Existing local sets retain their selectors. [MigrationPreviewTests](../Tests/RAMacCoreTests/MigrationPreviewTests.swift) verify the same-name case. |
| Medium | A legacy saved game field could contain a URL with private server parameters. Clearing only the server field could leave a private link in a normal archive. | [MetadataArchive](../Sources/RAMacCore/MetadataArchive.swift) and the preview keep only a recognized numeric place ID. Portable links require a selected backup and consent. The preview warns about discarded references. The regression `testGameFieldDropsPrivateLinksDuringPreviewAndExport` exercises both directions. |
| Low | A provider error could carry private request details into a diagnostic report. A synthetic marker demonstrated the risk. | [DiagnosticReport](../Sources/RAMacCore/DiagnosticReport.swift) emits fixed messages for failed checks. [DiagnosticReportTests](../Tests/RAMacCoreTests/DiagnosticReportTests.swift) verify the marker is absent. |

The automatic v1.3 lookup is confined to the current user's original library. It checks ownership and reads individual files relative to the open directory. A person may explicitly select a regular shared archive. Selection does not authenticate its author. The importer checks source bytes again, preserves local identities by Roblox user ID and gives new profiles fresh identifiers. Sign-ins and profile notes stay out of the transfer. Free text such as an alias can still contain whatever its author entered.

[MetadataImportTransaction](../Sources/RAMacCore/MetadataImportTransaction.swift) checks the destination revision under an exclusive lock. Its journal contains checksums and an optional receipt. The receipt identifies a completed Keychain change without storing the link or a sign-in in the journal. [Failure-injection tests](../Tests/RAMacCoreTests/MetadataImportTransactionTests.swift) check rollback after all eight primary and backup replacements, four first-import writes, a simulated restart, and failures around the Keychain write. Competing imports and unexpected edits are rejected. These tests do not simulate abrupt power loss or guarantee protection from unrelated software rewriting the files.

### Sign-ins, network traffic and privacy

| Severity | Risk and conditions | Change and regression evidence |
| --- | --- | --- |
| Medium | A cached note container in a second app instance could overwrite an unrelated newer note or bring a deleted one back. | [SecretVault](../Sources/RAMacCore/SecretVault.swift) coordinates access through a per-user lock and reads fresh contents before writing. [ImportVaultTests](../Tests/RAMacCoreTests/ImportVaultTests.swift) exercise concurrent additions, edits and deletions. Concurrent edits to the same note still follow the last completed write. |
| Medium | The previous redirect policy left handling sensitive requests to the networking defaults. A real transfer of private data to an unintended host was not demonstrated. | [RobloxAPIClient](../Sources/RAMacCore/RobloxAPIClient.swift) and [RobloxSocialAPIClient](../Sources/RAMacCore/RobloxSocialAPIClient.swift) restrict redirects to the original Roblox HTTPS host, standard TLS port and URLs without user information. [API tests](../Tests/RAMacCoreTests/RobloxAPIClientTests.swift) check the policy directly. Live redirect chains and separate public image fetches were outside that test. |
| Medium | The ticket handler could accept a ticket header on a failed response or retry an unexpected challenge. | A successful status is required. Only a forbidden response with the expected challenge header triggers a retry. The test `testTicketRequiresSuccessfulResponseAndOnlyRetriesAForbiddenChallenge` uses mocked responses. |
| Low | Server-provided error bodies could echo private values into the interface. | The client now displays local status descriptions. The test `testAPIErrorDoesNotDisplayResponseBody` checks for reflected content. |

The login and managed website windows use nonpersistent WebKit storage. [AccountStore](../Sources/RAMacApp/AccountStore.swift) checks the Roblox identity before replacing a sign-in. [AccountReconnectTests](../Tests/RAMacAppTests/AccountReconnectTests.swift) cover cancellation, account removal, delayed results and an older website window closing after a newer sign-in. Request tracking is local to the store. Avoid editing the same account concurrently in different app versions.

Ordinary startup now reads one scoped note snapshot and merges missing legacy notes under the lock. A 1,000-profile fixture verified one read and one migration write. Damaged-file recovery protects individual legacy notes before restoring the profile file.

The project-signed path checks the [Keychain helper](../Sources/RAMacCore/KeychainItemAccess.swift) identity and certificate. The [helper](../packaging/KeychainService.c) checks the caller and limits permitted services and item names. Local ad hoc builds access Keychain directly. Compiling the fixture cannot demonstrate signed helper authorization or access after an update.

### Player control

**Medium · Targeted Stop.** The shared official application path alone could identify more than one Player. A request to stop one account could disconnect another game. [RobloxLauncher](../Sources/RAMacCore/RobloxLauncher.swift) now rejects a pre-existing or unverified official process at launch. Before stopping an official client it checks the executable, Mac user, process identifier, start time and bundle. It leaves older official records without a start time unmanaged. A per-account copy can still use its private path to recover a replacement process.

[RobloxLauncherTests](../Tests/RAMacCoreTests/RobloxLauncherTests.swift) check previously running and unverified process IDs, a batch of disposable executables, and cleanup of a linked record. The fixtures cannot establish how every Player version behaves on a live desktop. Startup and ordinary launches check the Player version with updater opening disabled. Only explicit user action can request the installer, which first checks for running Players. Selection changes cancel stale retries. Once a process starts, confirmation continues to avoid mistaking cancellation for a launch failure.

**Low · Incorrect shutdown confirmation.** Stop All could report success if a client disappeared from the running list before the launcher confirmed it had stopped. Community now combines unconfirmed requests with clients still running, counts each account once and asks the user to check remaining windows. [AccountStoreBatchTests](../Tests/RAMacAppTests/AccountStoreBatchTests.swift) cover full success, an unverified client and distinct unverified and still-running clients.

### Release integrity and supply chain

**Medium · Signing identity.** If no expected fingerprint was supplied, packaging previously derived it from the same certificate it was checking. [Release packaging](../scripts/package-release.sh) now requires an independently approved SHA-256 fingerprint for the project certificate. Keep this value outside the checkout. The [negative policy checks](../scripts/test-release-policy.sh) reject ad hoc signing and missing or malformed values before certificate lookup. They cannot prove that a validly formatted value came from a trusted record.

**Low · Update availability.** The updater previously buffered entire responses before checking size. [SoftwareUpdateService](../Sources/RAMacCore/SoftwareUpdateService.swift) checks declared size and counts actual bytes while streaming history and assets. [SoftwareUpdateServiceTests](../Tests/RAMacCoreTests/SoftwareUpdateServiceTests.swift) cover oversized declarations and responses without a content length. They also test altered signatures and restoration after an invalid replacement.

The updater checks approved HTTPS locations, final release versions, exact asset names, digests, checksums and a pinned P-256 signature before extraction. It verifies app identity, version, both architectures, nested signatures and the project certificate. The installer retains the previous app and attempts restoration after validation failures. A real signed upgrade and an interrupted installation still require release testing.

**Low · Build dependencies.** [CI](../.github/workflows/ci.yml) and [documentation](../.github/workflows/docs-pages.yml) now pin direct actions by full commit and disable persisted checkout credentials. Build jobs have read access to repository contents. Only Pages deployment gets Pages and identity-token write access. Review pins regularly. Hosted runners and actions' transitive dependencies remain external trust boundaries.

The Swift package has no external dependencies. The documentation lockfile included 179 npm registry entries with SHA-512 integrity metadata. The npm audit reported zero known advisories at review time.

The secret scan covered 138 tracked files and four new files. Review of both flagged URLs confirmed that they contained synthetic credentials in test data. No apparent live secrets were found. The scan covered common provider tokens, private key blocks, long literal session values, credentials in URLs and sensitive filenames. It excluded repository history and files outside this set. Pattern matching can miss secrets.

## Verification record

The initial full run discovered 339 tests. The background session lacked interactive Keychain and desktop access, so five Keychain tests returned error `-25308` and one app launch probe failed. A serial run excluding those six recorded 323 passes, 10 optional skips and zero failures. A logged-in desktop rerun passed all six using disposable Keychain items and a test app.

**Final result after the two Stop All regressions were added — 341 unique tests, 331 passed, 10 optional skips and zero outstanding failures.** The final serial run covered 335 tests, with 325 passes and 10 skips. All six remaining tests passed again on the logged-in desktop after the rebuild.

Across two macOS users, 19 recovery and 21 reconnection fixture tests passed again with synthetic data. Those 40 repeats are already represented in the total. The desktop smoke check confirmed that the rebuilt Community 1.5.0 (150) main window opened with temporary storage. These checks did not exercise an upgrade with real account data or establish a project-signed update path.

**Ten optional tests were skipped.** Five need live Player launches or updates, two exercise live window layouts and Spaces, and three cover Keychain authorization, local signing migration or live release replacement.

The strict concurrency build, native release build, SDK checks, script syntax checks and negative release policy tests passed. The local archive passed its checksum check. The extracted files matched the built app, and signature verification passed for Apple silicon and Intel. Its ad hoc signature provides no project signing identity. The ad hoc package omits the project-signed Keychain helper and release update key.

The following focused runs overlap each other and the full suite.

| Review stage | Observed result |
| --- | --- |
| Migration, recovery and vault changes | 115 tests passed |
| Reconnection, cancellation and obsolete website responses | 112 tests passed |
| Player preflight and retry selection | 143 tests passed |
| Access, notes, API and account regressions | 56 tests passed |
| Follow-up note snapshot and migration checks | 21 tests passed |
| Storage, migration and diagnostic regressions | 50 tests passed |
| Player and updater review | 62 passed and 8 optional integrations skipped. The desktop probe was excluded. |
| Stop All confirmation | 3 tests passed, including 2 new regressions |
| Documentation | VitePress production build passed |

## Retest and release checklist

Run checks from a clean checkout of the intended candidate. Use isolated test users and disposable identities. Keep live tests disabled while any game is active.

1. Run the full suite, strict concurrency build, release build, SDK checks, package checks and desktop smoke test in the [development guide](DEVELOPMENT.md). Record pass, skip and failure counts separately. The smoke test replaces the local app in `dist`.
2. Run the focused checks below. Inspect the test results for skips. A successful command alone cannot establish coverage of optional integration tests.
3. In two macOS test accounts, use distinct source profiles and an existing Community library in one account. Preview, cancel, import twice, simulate interruption and reopen. Check original bytes, file modes, recovery, fixed Launch Set membership and account separation. Resolve an unavailable Keychain and retry with an approved test identity.
4. Verify the project certificate using the independently trusted fingerprint. Run the signed Keychain continuity fixture, validate the packaged app and helper, and verify the release archive digest, detached signature, bundle identity, version and both processor architectures. Test an upgrade and a rejected replacement with rollback. Preserve the prior app until restore is verified.
5. After all games have finished, use approved test accounts to verify a real sign-in, current Player launch and targeted stop. Confirm an unrelated disposable session stays open. Verify explicit updater behavior only in a separate approved window with no active games. Record results before deciding on publication.

```sh
swift test --filter 'PrivateMetadataFileTests|MetadataImportTransactionTests|MigrationPreviewTests|AccountStoreImportTests|DiagnosticReportTests'
swift test --filter 'ImportVaultTests|AccountReconnectTests|AccountHealthServiceTests|RobloxAPIClientTests|RobloxSocialAPIClientTests'
swift test --filter 'RobloxLauncherTests|AccountStoreBatchTests|SoftwareUpdateServiceTests'
./scripts/test-release-policy.sh
npm --prefix docs-site ci --ignore-scripts
npm --prefix docs-site run build
```

## Further reading

Apple provides background on [opening apps safely](https://support.apple.com/en-us/102445) and [Keychain data protection](https://support.apple.com/guide/security/keychain-data-protection-secb0694df1a/web). For broader guidance, see the [OWASP Logging Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Logging_Cheat_Sheet.html) and [GitHub Actions secure use reference](https://docs.github.com/en/actions/reference/security/secure-use).
