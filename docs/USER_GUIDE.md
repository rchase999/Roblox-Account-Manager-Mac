# User guide

## Install and update

The 1.4.0 Community candidate is available to [build locally](DEVELOPMENT.md). Local builds use manual updates. For project-signed builds, use [Community releases](https://github.com/rchase999/Roblox-Account-Manager-Mac/releases) and move **Roblox Account Manager Community.app** to Applications.

Community uses its own local storage. To transfer settings, export metadata in **Diagnostics and Backup** in the original app and import the backup in Community. Sign in again for each account.

## Accounts and games

Select **Add Account**, sign in, and save. Select accounts, choose a game, and select **Launch Game** or **Launch Accounts**. Use **Open Roblox App** to open Roblox without joining a game.

Sign-ins and notes stay in Keychain. Removing an account deletes its saved sign-in and note.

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

If Roblox updates, let it finish and quit Roblox. Select **Check Roblox Version**, then **Retry Launch**.

If some accounts cannot start, review the account results and select **Launch Ready Accounts**.

The three-dot **More** menu also lists the Tools commands. For help, open **Diagnostics and Backup**, run a check, and select **Export Redacted Report**. You can include the report with your feedback.

Normal backups exclude sessions, notes, and private links. **Export with Private Links** includes private links; protect that backup like a password. The optional **Advanced fallback** modifies Roblox copies and can lead to account restrictions.
