# Launch settings and windows

Set your usual graphics, sound, and window layout in **Launch Defaults**. To save a particular group of accounts and a game, create a **Launch Set**.

## Set graphics and sound

Open **Tools > Launch Defaults**. Choose a graphics mode, quality, or volume. **Leave Unchanged** keeps the account's current Roblox setting. The manager writes launch settings in each account's own folder.

## Arrange windows

1. Open **Tools > Launch Defaults**.
2. If window control is not enabled, select **Open Accessibility Settings** and allow Roblox Account Manager to control windows. Return to the manager and select **Check Again**.
3. Choose **Tile Windows** to see profiles together or **Full Screen Separately** to give each profile its own desktop. To place a window yourself, select a profile and choose an area on a display.

<figure class="guide-image">
  <a href="../images/launch-defaults.png" target="_blank" rel="noopener" aria-label="Open the Launch Defaults screenshot at full size">
    <img src="/images/launch-defaults.png" alt="Launch Defaults shows example profiles, graphics and volume settings, and the quick layout options.">
  </a>
  <figcaption>Use Launch Defaults to set graphics, sound, and window positions. Select the image to view it full size.</figcaption>
</figure>

Tiling fits up to four profiles on each display around the menu bar and Dock. If Roblox opens in full screen, the manager exits full screen before tiling. When launching several accounts, you can choose a layout for that launch.

## Save a Launch Set

1. Open **Tools > Launch Sets** and select **New Launch Set**.
2. Enter a name and select accounts or groups.
3. Choose a shared game and server or set a game for each account in **Per-Account Options**.
4. Select **Save Changes**. To check the setup, select **Review Launch** or double-click the saved set.

A set can use your saved window layout or a layout of its own. It includes the current members of any groups you select. When you add a group, the app also selects its current members individually. If you later remove someone from the group, check whether they are still selected in the set.

Imported sets start with a fixed list of the source accounts. To follow changes in a local group, edit the imported set and choose that group. Review the individual selections before saving.

You can also select **Save as Launch Set** in the batch screen. Right-click a set and choose **Pin in Accounts** to review it from the Accounts sidebar. To remove a set, right-click it and select **Delete**.

Use **Per-Account Options** to pick a game, select a saved private server, or change graphics and sound for each account. You can leave **Shared Game** blank when every selected account has a game. **Choose a player** requires every account to use the shared game.

## Review a saved launch

1. Open **Tools → Launch Sets**, select a set and choose **Review Launch**. You can also double-click a saved set or use **Pinned Launch Sets** in Accounts. **Browse public servers** opens the picker first. **Choose a player** uses the separate friend flow.
2. Check the game or place ID, server, graphics, sound and window position for each account. An individual game takes precedence over the shared game. An account listed twice through groups appears only once. **Leave running** means the current game stays open.
3. Resolve any warnings or leave those accounts out. Use **Recheck** after a connection problem. If you use **Sign In Again**, reopen the review after signing in. Player must be installed, current and verifiable.
4. Select **Launch 2 Ready Accounts**, for example, to start only those two accounts. **Cancel** or Escape closes the review without starting anyone. Community checks again before launch. If the ready accounts, destinations or settings change, review the updated rows and confirm again.

A check cannot reserve server space. If a launch fails, see **Tools → Running Accounts → Last Batch**. **Retry Failed Accounts** or **Retry Batch** opens a new review for eligible failures from the saved launch. Accounts already running stay open.

## Replace a missing server

A missing private server blocks only the affected accounts. Other ready accounts can still start.

- **For this launch**, use **Choose Server** on the account’s row. Pick a saved private server for that game or select **Let Roblox choose a public server**. Check the updated review. This leaves the saved Launch Set unchanged.
- **For future launches**, open the set in **Launch Sets**. For a shared game, change **Shared Server**. For an individual game, open **Per-Account Options**, select the account and use **Choose Private Server** or **Use Public Server**. Select **Save Changes**. If the private server is missing from the list, [save it again](./games-and-servers#save-a-private-server) from the game’s server menu first.

## Resume a session or save a layout

Open **Tools → Running Accounts → Review Last Session…**, select the accounts to reopen and choose **Review Launch**. An app-only entry opens Roblox without joining a game.

**Use another public server if the last one is full or gone** starts off each time. It applies only to specific public servers. If you turn it on and two of three accounts fit, two stay on the requested server and the third uses public matchmaking. If the old public server is gone, all affected accounts use matchmaking. Check the destination for each account before confirming. A failed or incomplete check requires **Recheck**. Private servers never use this switch.

Arrange your open Roblox windows, then select **Save Current Window Layout**. Use **Apply** next to a layout to move the running windows. A saved layout uses window positions within each display. Connect the displays it uses before applying it.

## About multiple Roblox copies

The recommended method creates an unchanged copy of the installed Roblox app for each account. The manager checks the copy before launch. The optional advanced fallback modifies copies. Roblox may detect modified clients and restrict accounts that use them. The manager does not enable that fallback by itself.
