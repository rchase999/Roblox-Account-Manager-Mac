# Development guide

Requires macOS 13 or later and Xcode with the macOS 26 SDK or newer. The app uses Swift Package Manager and has no third-party runtime dependencies.

## Build

```sh
git clone --branch release/1.4.0 https://github.com/rchase999/Roblox-Account-Manager-Mac.git
cd Roblox-Account-Manager-Mac
swift test --parallel
RAM_ALLOW_AD_HOC_BUILD=1 ./scripts/build-app.sh
open "dist/Roblox Account Manager Community.app"
```

`VERSION` sets the app version; `packaging/Info.plist` sets the build number. For a local signing identity, set `RAM_SIGNING_IDENTITY`. Project-signed builds also need `RAM_EXPECTED_PROJECT_CERT_SHA256`.

## Checks

```sh
swift test --parallel
swift build -Xswiftc -strict-concurrency=complete -Xswiftc -warn-concurrency
swift build -c release
zsh -n scripts/*.sh
git diff --check
./scripts/smoke-test-app.sh
```

The smoke test replaces the app in `dist` with an ad hoc-signed build and uses empty temporary storage. Preserve any signed build first. Release packages must use the project signing identity.

## Release

In an interactive desktop session on the release Mac, set up the Community signing identity and Secure Enclave update key once. Keep both for future releases. The packaging script embeds the public key in the signed app. Local ad hoc builds use manual updates.

```sh
./scripts/create-project-signing-identity.sh
xcrun swift scripts/release-signature.swift create
```

Run the checks above, then package the release:

```sh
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
