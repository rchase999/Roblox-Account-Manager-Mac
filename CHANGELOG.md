# Changelog

## 1.6.0 Community local candidate (unreleased)

Review saved launches and resumed sessions before starting Roblox.

### What changed

- Check each account’s game, server, graphics, sound and window position. Launch only the ready accounts and leave active games running. Changed destinations or readiness require another confirmation.
- Public fallback starts off. If you enable it, only accounts that cannot fit in the previous public server or whose server is gone switch to matchmaking. Incomplete checks require a recheck.
- New backups flag missing private servers in Launch Sets. Choose a replacement once or save it in the set. Older backups may already show public matchmaking.
- Resize Accounts to 800 × 520 points. Long reviews scroll while the launch and cancel buttons stay visible.
- This local candidate uses manual updates. Project signing and signed upgrade checks are pending.

### Review and privacy

- Saved and pinned Launch Sets show a review even when every account is ready. Retrying a failed saved launch reviews only eligible failed accounts.
- Private sessions stay out of public fallback. A missing private server blocks that account until you choose a replacement. Normal backups omit private links and local server IDs.
- The review hides legacy private server labels that older versions stored as game names. Earlier versions may ignore the new missing-server flag.

## 1.5.0 Community local candidate (unreleased)

Preview saved profiles, reconnect accounts, and check Roblox Player before launching.

### What changed

- Preview the current Mac user's v1.3 profiles or a backup. Compare conflicting details and keep Community edits by default.
- Recover interrupted imports on restart. Repeating an import preserves existing accounts and Launch Sets.
- Review new accounts that need attention. Retry after unlocking Keychain or reconnecting, or sign in again as the matching Roblox user.
- Check Player status in the sidebar or Running Accounts. The official updater opens only on request after active Players have closed.
- Changing accounts, games, or servers clears old launch retries. Closing a stale website window no longer overwrites a newer sign-in.

### Security and privacy

- Imported Launch Sets use a fixed list of accounts from the source. Existing Community sets still follow their selected groups.
- New metadata, backups and diagnostic exports use owner-only permissions. Saved game fields retain only a recognized place ID, discarding private URL parameters.
- Roblox API redirects must stay on the original HTTPS host. The app checks ticket response status and omits raw service errors from alerts and diagnostic reports.
- Concurrent note saves preserve unrelated changes. Stopping an official client checks the tracked process and its start time. **Stop All** warns when it cannot confirm shutdown. Close official Players started by older versions manually after playing.
- Release packaging requires an independently approved certificate fingerprint. The local candidate remains a manual update.

## 1.4.0 Community RC 1 - 2026-12-16

Organize your Game Library and choose accounts for a launch more quickly.

### What changed

- Sort favorites and recents by name, last use, or launch count. View launch details and copy the public game link.
- Filter accounts by name, alias, or group. Select matching accounts together and review the total before launching.
- Remove one recent game or clear the games shown by a search. Favorites, private servers, and Launch Sets stay saved.
- Open localized Roblox game links and look up games even when the thumbnail service is offline. Editing the link clears stale results.
- Keep favorites consistent when saving fails and preserve launch history when adding an existing game.

### Switching from 1.3.0

Community uses its own app, data folder, Keychain entries, and update channel. To transfer settings, export a metadata backup from 1.3.0 and import it in **Diagnostics and Backup**. Sign in again for each account. A standard backup omits sign-ins, notes, and private links.

## 1.3.0 - 2026-11-21

Set up, launch, and restore a full Roblox session.

### What changed

- Save and pin Launch Sets with different games, servers, graphics, and sound for each account.
- Reopen accounts from your last session. Tile Roblox windows at launch or save and restore their positions.
- Launch games and private servers from Game Library.
- Review blocked accounts, launch the ones that are ready, or retry after a Roblox update.
- Open Tools from the three-dot menu. See sign-in errors in Add Account.

### Before you update

macOS may ask for Keychain access the first time this version opens each saved item. Choose **Always Allow** to keep that approval through future updates.

## 1.2.7 - 2026-11-16

Make Roblox updates more reliable.

### What changed

- Open the Roblox updater when an update is needed.
- Keep saved accounts during the update.

## 1.2.6 - 2026-11-13

Make managed Roblox launches more reliable after updates.

### What changed

- Keep managed launches on the normal Roblox update channel.
- Track Roblox when it starts a replacement process.
- Retry the Roblox update when an earlier attempt did not finish.
- Show clearer status when Roblox closes or a prepared copy is out of date.

## 1.2.5 - 2026-11-02

Restore the app's familiar macOS appearance.

### What changed

- Bring back the glass toolbar.
- Restore the normal appearance of text and controls.

## 1.2.4 - 2026-10-07

Version 1.2.4 helps Roblox update before you retry a launch.

### What changed

- Open Roblox to try an update when its installed version is out of date.
- Fix app updates that can stop with a false compatibility error.
- Make Diagnostics check Roblox the same way as a launch.
- Shorten the README and add guides for setup, use, and troubleshooting.

### Before you update

If an older manager reports that the downloaded app has the wrong name, version, identifier, or processor support, install this release ZIP manually. Move the extracted app to Applications and replace the old manager.

## 1.2.3 - 2026-08-29

- Add selected accounts to a new group so its filter shows the expected accounts.
- Make account website windows match the main app toolbar more closely.
- Remove the extra arrow beside the More menu icon.

## 1.2.2 - 2026-08-29

- Reduce repeated macOS Keychain approval prompts during normal app updates.
- Check Window Control access before saving or applying a window layout, and open the correct System Settings page when access is missing.
- Keep **Restart Form** beside **Close** in the feedback toolbar instead of placing it in a separate bar.

## 1.2.1 - 2026-08-27

- Fix private account repair when macOS reports that a Keychain with the same name already exists.
- Stop a managed launch when Roblox needs an update, before the manager copies or changes the app.
- Close leftover Roblox installer tasks without closing unrelated installers.

## 1.2.0 - 2026-08-23

- Add Launch Defaults for Roblox graphics quality, volume, and saved window placement.
- Let batch launches and Launch Sets use their own graphics, sound, and window choices.
- Keep Roblox settings that the manager does not control.
- Prevent overlapping single, batch, player, and app launches from starting duplicate clients or showing false failure alerts.
- Keep failed friend-relay launch choices ready for another try.
- Add one clear **Restart Form** action to the feedback form.
- Rename **Arrange Windows** to **Launch Defaults**.

## 1.1.3 - 2026-08-23

- Recover Launch Sets, recent games, private servers, and active launches from a backup when saved data is damaged.
- Keep reusable private-server links in macOS Keychain instead of normal app files.
- Reject duplicate accounts during an import.
- Open outside links only when they use a secure web address.
- Keep isolated account data when rebuilding the advanced fallback app.

## 1.1.2 - 2026-08-18

- Added per-account window arrangements for connected displays.
- Added automatic layouts for up to four profiles per display.
- Added an optional native full-screen Space for each selected profile.
- Added reusable window arrangements to Launch Sets and temporary overrides to batch launches.
- Accounted for the menu bar, Dock, camera housing, disconnected displays, and Roblox window limits.
- Added a visible Feedback toolbar button and an embedded Tally feedback form.
- Let users choose whether to include the app version or basic Mac details before the form loads.
- Kept Roblox accounts, sessions, private-server links, access codes, and launch data out of feedback submissions.

## 1.1.1 - 2026-08-14

- Added friend relay joining so selected accounts can follow existing friendships into one confirmed server.
- Kept independent relay paths moving when one account cannot open or confirm the target server.
- Closed any unconfirmed relay client before retrying that account through the exact Job ID.
- Reported every account clearly when a full, restricted, or changed server blocks a relay.
- Removed server and open-place details from Joinable Players because Roblox does not provide them reliably there.
- Expanded every remaining disclosure-triangle control to use its full labeled row as the click target.
- Kept each isolated Roblox Keychain unlocked for its account so Roblox can save its session without a password or missing-Keychain warning.

## 1.1.0 - 2026-08-13

- Extended one continuous translucent material across the full account sidebar.
- Standardized app-owned corners and edge controls with concentric radii and optical insets in every window.
- Replaced the update notice with a compact single-line action rail and tighter sidebar spacing.
- Added an update notice to the main sidebar when a newer final release is available.
- Added a browsable release history with dates, versions, and full Markdown release notes.
- Checked for a newer final release automatically when the account manager opens.
- Added group deletion to every group menu while keeping the accounts in that group.
- Ran saved Launch Sets from a right-click action or by double-clicking their list row.
- Quit the account manager automatically after its final window closes.
- Checked all saved accounts automatically when the account manager opens.
- Prevented a saved game icon from briefly disappearing when switching between accounts.
- Fixed the Roblox Keychain Not Found alert by giving each isolated account app its own temporary-password Keychain.
- Made Stop All close managed Roblox processes in one batch instead of repeating a full process scan for each account.
- Made Stop All use each recorded process ID and exact executable path so newly started clients are not missed.
- Added group deletion without deleting accounts, and removed deleted group references from saved Launch Sets.
- Prevented account avatars from showing the previous account while the next avatar loads.
- Applied the full-row Advanced options control to the Launch Set editor.
- Clarified that backups exclude encrypted profile notes and that import preserves local Keychain notes.
- Corrected account-health spacing and shortened the empty Notes prompt.
- Fixed a false invalid-signature error on current macOS versions when starting unchanged Roblox copies.
- Fixed control hit areas and spacing in the game chooser, server row, advanced options, group controls, and multi-account launch screen.
- Kept multi-account checkboxes visible and listed every selected account handle before launch.
- Restored alias, encrypted notes, and multi-group editing to the main account page.
- Added group membership checkmarks to account menus and kept Find Players and Launch Sets visible in the toolbar.
- Opened Add Account in its own window and added Command-N as a second direct way to open it.
- Replaced the unclear Ready label with a direct description of what Launch Game will do.
- Simplified the main window around the two common tasks: opening an account app and launching a game.
- Kept direct Place ID entry inside a clearer full-row advanced options control.
- Added game lookup by normal Roblox link with a verified game name and icon before selection.
- Showed the selected game's name and icon on launch controls instead of relying on a Place ID alone.
- Rendered GitHub release notes as Markdown in the **What's New** update section.
- Replaced the technical no-release result with a direct **You're up to date** message.
- Moved profile notes from account JSON into a separate encrypted macOS Keychain item.
- Migrated existing profile notes and removed their plain-text values from account files and backups.
- Excluded profile notes from normal metadata exports.

## 1.0.4 - 2026-08-13

- Added **Open Roblox App** for an account-only launch with no game target.
- Allowed another account's Roblox app to start while the first app is still opening.
- Added **Open Roblox Apps** for all accounts selected in the sidebar.
- Isolated each managed Roblox copy's home, WebKit, cookie, cache, and preferences data by account.
- Fixed account sessions changing together after leaving a game for the Roblox app.
- Added current Roblox private-server share-link support in the built-in website window.
- Added current share-link support to saved private servers and Launch Sets.
- Added a confirmation before a Roblox website page starts a native managed client.
- Restricted the embedded sign-in window to secure Roblox main-page addresses.
- Marked managed Roblox session cookies as HTTP-only.
- Stopped Roblox clients from inheriting unrelated parent-process secrets.
- Required an Apple-anchored Roblox Corporation code-signing requirement.
- Rebuilt the optional modified fallback copy before every launch.
- Restricted imported avatar images to secure Roblox CDN addresses.
- Removed reusable private-server links from active process records.
- Hardened release scripts against inherited command search paths.

## 1.0.3 - 2026-08-11

- Added **Check for Updates** to the app menu and About window.
- Added a native update window with checking, available, downloading, ready, installing, current, and error states.
- Downloads only final releases from the public project on GitHub.
- Requires the exact versioned app ZIP and checksum assets.
- Verifies GitHub's SHA-256 file digest and the published checksum file.
- Rejects an app with the wrong identifier, version, processor support, signature, or signing identity.
- Keeps a hidden previous-version backup and restores it if replacement fails.
- Requires the user to select **Install and Restart** before any app replacement.
- Added updater unit tests and current user and developer documentation.

## 1.0.2 - 2026-08-11

- Fixed macOS Keychain error `-25293` when adding an account after an app update.
- Moved saved Roblox sessions to the `sessions-v2` Keychain item.
- Migrates the older shared item when macOS still allows access to it.
- Keeps account names, groups, notes, games, and Launch Sets when macOS blocks the old item.
- Uses an installed Apple code-signing identity automatically so future builds keep one stable Keychain identity.
- Replaced raw Keychain status codes with recovery instructions.
- Rewrote account setup, multiple-launch, friend, server, Launch Set, About, and help text for new users.
- Updated every current guide and developer document for the new storage and signing behavior.

## 1.0.1 - 2026-08-11

- Saved the current Roblox game name and icon for recent and favorite games.
- Filled in missing names and icons for existing recent games.
- Limited saved icon addresses to secure Roblox CDN links.

## 1.0.0 - 2026-08-11

- First stable release of Roblox Account Manager for Mac.
- Added saved accounts, groups, Launch Sets, recent games, favorites, diagnostics, and non-secret backups.
- Added parallel launches through separate unchanged copies of the installed Roblox app.
- Added friend discovery through saved account sessions without public-server scans.
- Added friend joining for several selected accounts. An account that can see the friend starts first.
- Added managed Roblox website Play and Join actions that launch the correct saved account.
- Blocked a second launch when the same managed account is already running.
- Removed stale manual Job ID choices when the user changes the place or starts a different launch flow.
- Added local public-server request limits and clear reset times.
- Moved saved sessions into one encrypted Keychain item to reduce approval prompts after rebuilds.
- Added required macOS privacy descriptions for Roblox clients started by the manager.
- Improved running-process cleanup, Stop All behavior, launch guidance, and tests.
- Added named private-server links that can be browsed and reused.
- Added outside-click focus dismissal for text fields in windows and sheets.
- Added the handwritten RAM for Mac app icon.
- Updated the app and docs for the Intraducine release identity.

## 0.5.0 - 2026-08-10

- Preview release of the native SwiftUI app.
- Included saved accounts, parallel unchanged Roblox copies, Launch Sets, groups, diagnostics, backup, and the first complete interface.
