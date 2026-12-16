# Roblox Account Manager Community for Mac

This independent fork of [intraducine’s Mac port](https://github.com/intraducine/Roblox-Account-Manager-Mac) runs several Roblox accounts on one Mac. Each account has a separate Roblox app copy and data folder. Sign-ins and profile notes stay in macOS Keychain.

**1.4.0 release candidate** · [What changed](CHANGELOG.md) · [User guide](docs/USER_GUIDE.md) · [Build from source](docs/DEVELOPMENT.md)

## Install

You need **macOS 13 or newer** and Roblox at /Applications/Roblox.app. The universal build supports Apple silicon and Intel.

Build this candidate using the [development guide](docs/DEVELOPMENT.md). Project-signed packages will appear under [Community releases](https://github.com/rchase999/Roblox-Account-Manager-Mac/releases).

Community can run alongside the original manager. It keeps separate accounts, Keychain entries, and settings. Use **Diagnostics and Backup** to transfer metadata, then sign in again.

## Start playing

1. Select **Add Account**, sign in on the Roblox page, then select **Save This Account**.
2. Repeat for your other accounts. Use the checkboxes to select accounts to launch together.
3. Select **Choose Game** and paste a Roblox game link. Keep **Let Roblox choose** or choose another server.
4. Select **Launch Game** for one account or **Launch Accounts** for several.

To open Roblox without joining a game, use **Open Roblox App** or **Open Roblox Apps**. Use **Stop All** to close the managed clients.

## More features

Use **Launch Defaults** for window layouts, **Launch Sets** for saved setups, and **Find Players** to join friends. See the [user guide](docs/USER_GUIDE.md) for details.

## If Roblox closes at once

If Roblox needs an update and is not running, the manager opens the Roblox updater. Let it finish, quit Roblox, then retry one account. If Roblox also closes outside the manager, see [launch troubleshooting](docs/USER_GUIDE.md#roblox-closes-at-once).

The optional modified fallback can cause account restrictions.

## License

GNU GPL version 3. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
