# Development guide

Requires macOS 13 or later and Xcode with the macOS 26 SDK or newer. The app uses Swift Package Manager and has no third-party runtime dependencies.

## Build

```sh
git clone --branch feature/1.5.0 https://github.com/rchase999/Roblox-Account-Manager-Mac.git
cd Roblox-Account-Manager-Mac
swift test --parallel
RAM_ALLOW_AD_HOC_BUILD=1 ./scripts/build-app.sh
open "dist/Roblox Account Manager Community.app"
```

The local candidate is 1.5.0 (`VERSION`), build 150 (`packaging/Info.plist`). Ad hoc builds use manual updates. A new signature may require renewed Keychain access or another sign-in. For a local signing identity, set `RAM_SIGNING_IDENTITY`. Project-signed builds also need `RAM_EXPECTED_PROJECT_CERT_SHA256`.

## Checks

```sh
swift test --parallel
swift build -Xswiftc -strict-concurrency=complete -Xswiftc -warn-concurrency
swift build -c release
for script in scripts/*.sh; do zsh -n "$script" || exit 1; done
./scripts/test-build-sdk.sh
./scripts/test-release-policy.sh
git diff --check
./scripts/smoke-test-app.sh
```

The smoke test replaces the app in `dist` with an ad hoc-signed build and uses empty temporary storage. Preserve any signed build first. Release packages must use the project signing identity.

### 1.5.0 upgrade checks

Run the full suite and smoke test in a logged-in macOS desktop session with an unlocked test Keychain. Record any skipped or environment-dependent failures separately. Use synthetic profiles in separate macOS users, one with an existing Community library.

1. Preview v1.3 data, cancel, then import twice. Verify each user's original source bytes, existing notes and sign-ins, local profile choices, and Launch Set assignments. Check recovery after interrupted saves with `swift test --filter MetadataImportTransactionTests`.
2. Check wrong identities, retries and cancelled requests with `swift test --filter AccountReconnectTests`. Confirm that the other user's profiles never appear.
3. Verify that an outdated Player and an active game prevent an update from starting automatically. Confirm that changing the selection clears a pending launch retry. Reserve a live sign-in and game launch for an approved test account with a current Player and no active game to interrupt.
4. Verify signed Keychain continuity and the signed update path before publication. The local candidate alone cannot establish either result.

## Release

In an interactive desktop session on the release Mac, set up the Community signing identity and Secure Enclave update key once. Keep both for future releases. The packaging script embeds the public key in the signed app. Local ad hoc builds use manual updates.

```sh
./scripts/create-project-signing-identity.sh
xcrun swift scripts/release-signature.swift create
```

At initial setup, independently verify the project certificate and keep its SHA-256 fingerprint in a trusted release record outside this checkout. For every release, set `RAM_EXPECTED_PROJECT_CERT_SHA256` to the approved 64 lowercase hexadecimal characters from that record. Deriving the expected fingerprint from the signing Mac during packaging defeats the check.

Run the checks above, then package the release.

```sh
export RAM_EXPECTED_PROJECT_CERT_SHA256='<approved fingerprint from the release record>'
./scripts/package-release.sh
release_version=$(tr -d '[:space:]' < VERSION)
(cd dist && shasum -a 256 -c "Roblox-Account-Manager-for-Mac-$release_version.zip.sha256")
```

Review the exact source, release notes, package, signing metadata, and logs for private information. Confirm the project certificate, update signature, bundle identity, version, and both processor architectures. Ad hoc builds must not be published.

Prepare a notes file with one short opening sentence and two to five bullets under `## What changed`. Keep it consistent with `CHANGELOG.md`. After approval, push the intended commit and tag. Wait for all required CI checks, then publish:

```sh
release_version=$(tr -d '[:space:]' < VERSION)
gh release create --repo rchase999/Roblox-Account-Manager-Mac "v$release_version" dist/Roblox-Account-Manager-for-Mac-"$release_version".zip{,.sha256,.sig} \
    --title "Roblox Account Manager Community for Mac $release_version" \
    --notes-file /path/to/release-notes.md \
    --latest
```

Read the published release back, download its assets, and verify them. Keep the updater's signature checks, backup, installation validation, and restore path intact.

Run `scripts/test-keychain-continuity.sh` on the signing Mac to verify two signed updates against an isolated macOS Keychain. The Community build compiles its Keychain helper from source and signs it with the same project identity as the app. Changes to the helper or its signature may require new Keychain approval.
