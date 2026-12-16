# User guide

## Install and update

The 1.5.0 Community candidate is available to [build locally](DEVELOPMENT.md). Local builds use manual updates. A project-signed 1.5.0 package is still pending. Changing the app signature can prompt macOS to ask for Keychain access or require you to sign in again.

Community 1.4 and 1.5 use the same library. If you already use Community, open the new app under your usual Mac login. You only need to import profiles from the original manager or a separate backup.

## Import profiles

On a shared Mac, each person runs the import under their own macOS login. The original manager and Community keep separate files and Keychain entries.

1. Open **Tools → Diagnostics and Backup**. Select **Check v1.3** to read your original library. If nothing is found, select **Choose Backup…** for a JSON backup up to 10 MB or **Add Account** to start fresh.
2. In **Review Import**, compare the new, matching, and conflicting profiles. Community matches by Roblox user ID. For each conflict, leave **Keep Community** selected or choose **Use Incoming**. Existing sign-ins, notes, Launch Sets, and saved server choices stay in place.
3. Review server warnings. A trusted backup can include private links if you select **Import private server links into Keychain**. Acknowledge any skipped links or unsupported server references. **Check the server before launching** because Roblox may otherwise choose a public server. To change an existing Launch Set, edit it directly.
4. Select **Cancel** to leave your library unchanged or **Import** to save. Previewing and importing leave the source untouched, even if Community reads a recovery copy. You can import the same data again without duplicating profiles.

**Check the imported Launch Set's account list.** If the source set used a group called Friends, the imported set keeps a fixed list of the source members. A local group called Friends cannot add more accounts through that name. Existing Community sets still follow their selected groups. Edit an imported set to choose a local group if you want it to follow membership changes.

If the source changes, start a fresh preview. If Community reports that its own data changed, close other copies of the manager and reopen Community before trying again. After an interruption, unlock your Mac and reopen Community. It checks the saved files and either retains a completed import or restores the previous library. If recovery cannot safely finish, keep the files intact and follow the warning before making more edits.

### Reconnect new profiles

The import transfers account details, groups, recent games, favorites, and Launch Sets. Sign-ins, notes, and the saved private-server list stay with the original app. **Diagnostics and Backup** shows how many newly added accounts need attention. **Cancel Checks** stops the checks and leaves the import saved.

- **Signed out** or **Different account detected** — Select **Sign In Again**, sign in as the named Roblox user, and choose **Save and Continue**. A different Roblox account cannot replace that profile's sign-in.
- **Unlock your Mac or allow Keychain access** — Resolve the access prompt, then select **Retry Check**.
- **Could not reach Roblox** — Check your connection, then select **Retry Check**. For an unchecked profile, use **Check Account**.

## Accounts and games

Select **Add Account**, sign in, and save. Select accounts, choose a game, and select **Launch Game** or **Launch Accounts**. Use **Open Roblox App** to open Roblox without joining a game.

Sign-ins and notes stay in Keychain. Removing an account deletes its saved sign-in and note.

**Stop** disconnects the selected managed game. For the official Player, Community checks the executable, Mac user, process ID and start time against the tracked launch. **Stop All** requests a stop for every managed account. Finish active games before using it.

If **Stop All** cannot confirm shutdown, check for remaining managed windows and close them normally. Community leaves official Players started by older versions unmanaged because their records lack a start time. When you finish playing, quit those Players manually.

## Game Library

Open **Tools → Game Library**. Use **Organize** to sort each section or clear the recent games matching your search. Right-click a recent game to remove just that entry. Favorites and saved private servers stay available.

Select a game to see its launch count and last launch time. **Copy Game Link** copies the public game page even when a private server is selected. Filter accounts by name, alias, or group. **Select Shown** adds matching accounts that are not running. The count includes selections hidden by the filter. **Clear All** resets the selection.

## Layouts and shortcuts

- **Launch Defaults:** Set graphics, sound, and window positions. Window placement requires Accessibility permission.
- **Launch Sets:** Save or pin a batch. Choose a shared game or set a game for each account in **Per-Account Options**.
- **Game Library:** Open it from **Tools**. Choose a favorite, recent game, or private server, then select accounts or a group.
- **Running Accounts:** Switch to a client, review the last session, or save and apply window layouts.
- **Find Players:** Select a friend and accounts, including one under **Visible To**, then start the relay.
- **Account website:** Right-click an account to open Roblox as that account.

## Roblox closes at once

Check Player status in the sidebar or **Running Accounts**. Community checks the version at startup and before launch. A check leaves active games running and never opens the updater.

- If Player is missing, install it from roblox.com. If the check is unavailable, check your connection and use the refresh button.
- If an update is required, let everyone on the Mac finish their games and close Player. Select **Open Roblox Updater**. After it finishes, quit Roblox and select **Check Roblox Version**.
- After a failed launch, use **Retry Launch** when ready. Changing the selected accounts, game, or server clears the old retry. Launch the new selection directly.

If some accounts cannot start, review the account results and select **Launch Ready Accounts**.

The three-dot **More** menu also lists the Tools commands. For help, open **Diagnostics and Backup**, run a check, and select **Export Redacted Report**. You can include the report with your feedback.

## Protect your backups

New metadata files, backups and reports use owner-only permissions. Previous exports keep their original permissions until replaced. Choose a private local folder, especially if a shared or synced location rejects the save. A JSON backup is readable by anyone who receives a copy.

Normal backups exclude sessions, notes, and private links. Import and export keep only a recognized numeric place ID from a saved game URL. Use **Export with Private Links…** only when needed and protect the file like a password. Keep secrets out of names, aliases, and groups because those fields travel in the backup.

Community restricts Roblox API redirects to the same HTTPS host. Unexpected redirects can cause a request to fail. Check your connection and try again. API errors and diagnostic checks use local descriptions to avoid repeating private service responses.

The optional **Advanced fallback** modifies Roblox copies and can lead to account restrictions.
