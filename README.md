# Roblox Account Manager Community for Mac

This independent fork of [intraducine’s Mac port](https://github.com/intraducine/Roblox-Account-Manager-Mac) runs several Roblox accounts on one Mac. Each account has a separate Roblox app copy and data folder. Sign-ins and profile notes stay in macOS Keychain.

**1.6.0 local candidate** · [What changed](CHANGELOG.md) · [User guide](docs/USER_GUIDE.md) · [Build from source](docs/DEVELOPMENT.md)

## Install

You need **macOS 13 or newer** and Roblox at /Applications/Roblox.app. The universal build supports Apple silicon and Intel.

Build this candidate from `feature/1.6.0` using the [development guide](docs/DEVELOPMENT.md). This local build uses manual updates. Project signing and signed upgrade checks are still pending. See the [1.5.0 security review and release checklist](docs/SECURITY-AUDIT-1.5.0.md).

Upgrading from Community 1.4 or 1.5? Open 1.6 under your usual Mac login to use the same library. A new app signature may prompt for Keychain access or another sign-in. To bring profiles from the original manager, each Mac user can open **Tools → Diagnostics and Backup → Check v1.3** or **Choose Backup…**. [Preview the changes](docs/USER_GUIDE.md#import-profiles), keep local edits or choose incoming details, then sign in again for new profiles.

## Start playing

1. Select **Add Account**, sign in on the Roblox page, then select **Save This Account**.
2. Repeat for your other accounts. Use the checkboxes to select accounts to launch together.
3. Select **Choose Game** and paste a Roblox game link. Keep **Let Roblox choose** or choose another server.
4. Select **Launch Game** for one account or **Launch Accounts** for several.

To open Roblox without joining a game, use **Open Roblox App** or **Open Roblox Apps**. Use **Stop** for one tracked client or **Stop All** for all managed clients. Check the accounts first because stopping a client disconnects its game.

## Review a saved launch

Open **Tools → Launch Sets** or **Tools → Running Accounts → Review Last Session…**. Check each account’s game, server, settings and window position. **Launch 2 Ready Accounts**, for example, starts just those two accounts and leaves active games alone. [Learn how to replace a missing server or retry a failed launch](docs/USER_GUIDE.md#review-a-saved-launch).

The Accounts window now fits at 800 × 520 points. In smaller windows, controls stack and long reviews scroll above the launch buttons.

## More features

Use **Launch Defaults** for window layouts, **Launch Sets** for saved setups, and **Find Players** to join friends. See the [user guide](docs/USER_GUIDE.md) for details.

## If Roblox closes at once

Check Player status in the sidebar. If an update is required, let everyone finish their games and close Player, then select **Open Roblox Updater**. Version checks leave games running. See [launch troubleshooting](docs/USER_GUIDE.md#roblox-closes-at-once).

The optional modified fallback can cause account restrictions.

## License

GNU GPL version 3. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
