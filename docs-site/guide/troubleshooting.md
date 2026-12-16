# Troubleshooting

## Roblox closes immediately

1. Check the sidebar or **Running Accounts** for Player status. Community checks the version at startup and before launch. These checks leave active games running and never open the updater.
2. If Player is missing, install it from roblox.com. If the version check is unavailable, check your connection and use the refresh button.
3. If Player is outdated, let everyone on the Mac finish their games and quit Player before selecting **Open Roblox Updater**. Let the updater finish, quit Roblox, and select **Check Roblox Version**.
4. Use **Retry Launch** if offered. Changing accounts, games, or servers clears the old retry. Start the new selection directly.
5. If Roblox also closes when you open it directly, try reinstalling it. Open **Tools > Diagnostics and Backup** and select **Run Check** to investigate further.

## An account is signed out

Select the account, choose **Check Account** in its profile, and use **Sign In Again** if offered. Sign in as the same account. See [Check a sign-in](./accounts#check-a-sign-in).

Community rejects Roblox API redirects that leave the original HTTPS host. If the app cannot reach Roblox, check your connection and select **Retry Check**. Error messages omit raw service responses to protect private details.

## Windows do not move

To see Roblox windows together, open **Window Layout** in the batch or Launch Set and choose **Tile Windows**. **Full Screen Separately** puts each window on its own desktop.

Open **Tools > Launch Defaults** and select **Open Accessibility Settings**. Turn on access for Roblox Account Manager, return to the app, and select **Check Again**. If access was already on, turn it off and on again. Then check that you have assigned a position to each profile.

## A server or friend cannot be joined

If a Launch Set shows **Private server missing**, [choose a replacement](./launch-settings#replace-a-missing-server). When resuming, the public fallback switch starts off. A failed or incomplete connection check requires **Recheck** before launching the affected account.

The server may be full or closed, or an account may not have access. Refresh the server or player list and try again. To join a friend, select an account shown under **Visible to these accounts**. If you still cannot join, open the friend’s profile with that account and check whether Roblox lets you join there.

## An update cannot be installed

The local 1.6.0 candidate uses manual updates. [Build a new copy](../development) to update it. For project-signed releases, check [Community releases](https://github.com/rchase999/Roblox-Account-Manager-Mac/releases) if the manager cannot install an update.

## Keychain asks for access

macOS may ask for access when the app or its Keychain helper changes. Check that the request comes from the copy you intended to open. After resolving the prompt, use **Retry Check**. If an earlier local build's saved sign-in is unavailable, use **Sign In Again** when offered.

## Ask for help

Open **Tools > Send Feedback** and describe the problem. You can include your app version and Mac details to help with troubleshooting. To include a diagnostic report, open **Tools > Diagnostics and Backup**, run a check, and select **Export Redacted Report**.

If you select **Restart Form**, anything you entered in the form is cleared.
