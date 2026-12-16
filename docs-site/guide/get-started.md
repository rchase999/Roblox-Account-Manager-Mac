# Get started

Save your Roblox accounts and open them together on your Mac. Each account gets its own copy of Roblox and its own data folder.

## Before you begin

You need macOS 13 or later and Roblox installed at `/Applications/Roblox.app`. The app works on both Apple silicon and Intel Macs.

## Install the manager

Community 1.6.0 is a local candidate. [Build it from source](../development) on the `feature/1.6.0` branch. Project signing and signed upgrade checks are pending.

For a published build, download the ZIP from [Community releases](https://github.com/rchase999/Roblox-Account-Manager-Mac/releases), extract it, and move **Roblox Account Manager Community.app** to Applications.

If macOS says the app is damaged, download it again from the [latest release](https://github.com/rchase999/Roblox-Account-Manager-Mac/releases) and replace your copy. If macOS still reports damage or warns that the app is harmful, do not open it. Report the warning on the [project’s GitHub page](https://github.com/rchase999/Roblox-Account-Manager-Mac/issues).

## Add an account

Already using Community 1.4 or 1.5? Open 1.6 under the same Mac login to use your existing library. To bring over profiles from the original manager or a backup, [preview the import](./backup#import-profiles-or-a-backup) under each person's Mac login.

1. Select **Add Account**.
2. Use **Sign In on Roblox** and sign in on the Roblox page.
3. When the window says **Ready to save**, select **Save This Account**.
4. Repeat for each account you want to use.

The manager stores the Roblox sign-in in macOS Keychain. It does not save your password. See [Accounts and groups](./accounts) for sign-in recovery and profile details.

## Launch a game

Check the Player status in the sidebar. If an update is required, let everyone finish playing before [opening the updater](./troubleshooting#roblox-closes-immediately).

1. Select an account in the list, or select the checkboxes for multiple accounts.
2. Select **Choose Game**, paste a Roblox game link, and select **Find Game**. Select **Choose** for the result.
3. Leave the server set to **Let Roblox choose**, or [choose a server](./games-and-servers).
4. Select **Launch Game** for one account. For several accounts, select the launch button. It shows the number of selected accounts, such as **Launch 2 Accounts**.

<figure class="guide-image">
  <a href="../images/launch-accounts.png" target="_blank" rel="noopener" aria-label="Open the account selection screenshot at full size">
    <img src="/images/launch-accounts.png" alt="Three example accounts are checked in the account list. The launch panel shows the selected game and a Launch 3 Accounts button.">
  </a>
  <figcaption>Select the checkboxes beside the accounts you want to launch together. Select the image to view it full size.</figcaption>
</figure>

To open Roblox without joining a game, select **Open Roblox App** or **Open Roblox Apps**. Use **Stop** for one managed client. For the official Player, Community checks the tracked process and its start time before closing it. **Stop All** disconnects managed games, so finish playing first.

If **Stop All** cannot confirm shutdown, check for remaining managed windows and close them normally. If an official Player was started by an older version, Community leaves it unmanaged because the old record has no start time. Quit it manually when you finish playing.

For a saved setup, [review a Launch Set](./launch-settings#review-a-saved-launch) before opening any accounts. The Accounts window fits at 800 × 520 points. In a narrow window, controls stack and toolbar buttons show icons. Hover for labels or use **Tools**.

## Update the manager

Local builds use manual updates. Rebuild from the intended source and replace your local copy. A different signature may require Keychain approval or another sign-in. The following steps apply to project-signed builds with automatic updates enabled.

1. Choose **Roblox Account Manager > Check for Updates**.
2. If an update is available, select **Download Update**.
3. When it is ready, select **Install and Restart**, then confirm.

The manager closes and reopens to finish the update. Your accounts, notes, groups, and games stay in place. If the update fails, see [Troubleshooting](./troubleshooting#an-update-cannot-be-installed).
