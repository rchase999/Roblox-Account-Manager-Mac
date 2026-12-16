# Backup and privacy

Open **Tools > Diagnostics and Backup** to save or restore account details and run a local check.

## What a backup contains

A normal backup contains account details, groups, recent games, favorites, and Launch Sets. It does **not** contain Roblox sign-ins, profile notes, or private server links.

To include private links saved in account settings or Launch Sets, select **Export with Private Links…** and confirm. Anyone with a private link may be able to join its server, so share the backup only with someone you trust. The backup does not include the saved private-server list. You may need to add those servers again.

A normal 1.6 backup flags each Launch Set game that needs a replacement server. It omits the private link and local server ID. A local server ID cannot transfer even when you opt into private links. [Replace the missing server](./launch-settings#replace-a-missing-server) before launching that account.

Older versions may ignore this warning. If an earlier backup already replaced a private choice with public matchmaking, Community cannot recover that choice. Check the review and correct the set before launching.

## Export a backup

Select **Export Backup** and choose a private local folder. Community writes new metadata files, exports and diagnostic reports with owner-only permissions. Earlier exports keep their existing permissions until replaced. If a volume cannot enforce these permissions, try a local folder on your Mac.

Backup JSON is unencrypted. Anyone who receives a copy can read its contents. Review cloud sharing settings and keep secrets out of names, groups and aliases. Import and export reduce saved game URLs to recognized numeric place IDs, dropping private URL parameters.

## Import profiles or a backup

Community 1.6 uses your existing Community 1.4 or 1.5 library. For the original manager, each Mac user should open Community under their own macOS login.

1. Select **Check v1.3** to preview the current user's original library. If you have a JSON backup, select **Choose Backup…** and choose a file up to 10 MB. If neither source is available, use **Add Account**.
2. Review new, matching, and conflicting accounts. Community compares Roblox user IDs and shows your current details on the left. For each conflict choose **Keep Community** (the default) or **Use Incoming**. Local sign-ins, notes, existing saved server choices, and existing Launch Sets stay in place.
3. Only select **Import private server links into Keychain** for a backup you trust. Confirm any skipped links or missing server choices. Check each profile’s saved server separately. If you skip a Launch Set link, the affected game will need a new server choice. Reimporting preserves existing sets.
4. Select **Cancel** to leave your library unchanged or **Import** to save. Community leaves the source files untouched, even if it uses a recovery copy.
5. Review the accounts needing attention and [reconnect each new profile](./accounts#check-a-sign-in). **Cancel Checks** stops the checks and keeps the saved import.

Imported Launch Sets use a fixed list of accounts from the source, including members of any source groups. A local group with the same name cannot add extra accounts through that name. Existing Community sets still follow local groups. To follow a local group in an imported set, [edit the Launch Set](./launch-settings#save-a-launch-set).

## Recover an interrupted import

If the source changes, preview it again. If Community detects a change in its own files, close other copies of Community and reopen it before retrying.

After an interruption, unlock your Mac and reopen Community. It checks for a completed import or restores the previous library. Leave the recovery files in place. You can import the same source again without duplicating accounts.

If the app reports that a saved file and its backup are unreadable, it pauses saves that depend on those files. Recover the named files, then reopen the app.

## Share a diagnostic report

Select **Run Check**, then **Export Redacted Report**. The report checks Roblox, app copies, storage, saved sign-ins, and Roblox services. It excludes Roblox sign-ins, launch tickets, and private server links. Failed checks use local descriptions to avoid repeating service responses. Review the report before sharing.
