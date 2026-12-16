import AppKit
import RAMacCore
import SwiftUI

struct ProfileImportSection: View {
    @ObservedObject var store: AccountStore
    @Environment(\.openWindow) private var openWindow
    @State private var draft: AccountStore.ImportDraft?
    @State private var isReading = false
    @State private var message: String?
    @State private var showsImportedAccounts = true
    @State private var checkIDs: Set<UUID> = []

    var body: some View {
        Section("Import Profiles") {
            Text("Preview profiles from v1.3 for this Mac user or choose a backup. Sign-ins and profile notes stay in their original app.")
                .foregroundStyle(.secondary)
            if let message { Text(message).font(.callout) }
            HStack {
                Button("Check v1.3") { preview(.currentUserLegacy) }
                Button("Choose Backup…") { chooseBackup() }
                if isReading {
                    ProgressView().controlSize(.small).accessibilityLabel("Reading profiles")
                }
                Spacer()
                Button("Add Account") { openWindow(id: "add-account") }
            }
            .disabled(isReading)
            if !store.lastImportedAccountIDs.isEmpty {
                let pending = store.importedAccountsNeedingAttention
                if !checkIDs.isEmpty {
                    let remaining = pending.filter { store.accountHealth[$0.id] == .checking }.count
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Checking imported sign-ins… \(remaining) remaining")
                        Spacer()
                        Button("Cancel Checks") { checkIDs = [] }
                    }
                }
                if pending.isEmpty {
                    Label("All newly imported accounts are ready.", systemImage: "checkmark.circle")
                } else {
                    DisclosureGroup(isExpanded: $showsImportedAccounts) {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(pending) { account in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("@\(account.username)").fontWeight(.medium)
                                    AccountHealthRow(store: store, account: account)
                                }
                            }
                        }
                    } label: {
                        Text("\(pending.count) imported \(pending.count == 1 ? "account needs" : "accounts need") attention")
                            .fontWeight(.medium)
                    }
                }
            }
        }
        .sheet(item: $draft) { draft in
            ProfileImportPreview(store: store, draft: draft) { count in
                showsImportedAccounts = true
                message = "Import complete. \(count) new \(count == 1 ? "profile" : "profiles") added. Existing sign-ins and notes were preserved."
                checkIDs = store.lastImportedAccountIDs
            }
        }
        .task(id: checkIDs) { [checkIDs] in
            guard !checkIDs.isEmpty else { return }
            await store.checkAccounts(checkIDs)
            if !Task.isCancelled { self.checkIDs = [] }
        }
    }

    private func chooseBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        preview(.backup(url))
    }

    private func preview(_ source: MigrationSource) {
        message = nil
        isReading = true
        Task {
            defer { isReading = false }
            do {
                let next = try await store.previewImport(from: source)
                if next.preview.isEmpty {
                    message = "No saved profiles or library items found. Choose a backup or add an account."
                } else {
                    draft = next
                }
            } catch {
                message = "Could not preview this import. \(error.localizedDescription)"
            }
        }
    }
}

private struct ProfileImportPreview: View {
    @ObservedObject var store: AccountStore
    let draft: AccountStore.ImportDraft
    let didImport: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var replacements: Set<Int64> = []
    @State private var includePrivateLinks = false
    @State private var acceptServerChanges = false
    @State private var isSaving = false
    @State private var failure: String?

    private var preview: MigrationPreview { draft.preview }
    private var skipsPrivateLinks: Bool { preview.hasPrivateLinks && !includePrivateLinks }
    private var needsServerReview: Bool { preview.unsupportedServerCount > 0 || skipsPrivateLinks }

    private var serverChangeLabel: String {
        let count = preview.unsupportedServerCount
        guard skipsPrivateLinks else { return "Continue with missing server choices (\(count))" }
        return count == 0 ? "Skip private server links" : "Skip private links and continue with missing server choices (\(count))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Review Import").font(.title2.bold())
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    summary
                    if preview.hasPrivateLinks {
                        Toggle("Import private server links into Keychain", isOn: $includePrivateLinks)
                            .onChange(of: includePrivateLinks) { _ in acceptServerChanges = false }
                        Text("Links can grant server access. Only include them from a backup you trust.")
                            .foregroundStyle(.secondary)
                    }
                    if needsServerReview {
                        Toggle(serverChangeLabel, isOn: $acceptServerChanges)
                        Text("Choose missing Launch Set servers before launching. Check each profile’s server choice too. Importing again won’t replace an existing set.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !preview.rows.isEmpty {
                        ForEach(preview.rows, id: \.userID) { row in
                            Divider()
                            profileRow(row)
                        }
                        Divider()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, AppGeometry.compactInset)
            }
            Divider()
            if let failure { Text(failure).foregroundStyle(.red).lineLimit(3).help(failure) }
            HStack {
                if isSaving { ProgressView().controlSize(.small).accessibilityLabel("Importing") }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Import") { commit() }
                    .buttonStyle(.borderedProminent)
                    .disabled(needsServerReview && !acceptServerChanges)
            }
        }
        .padding(20)
        .adaptiveSheet(width: 650, height: 560)
        .disabled(isSaving)
        .interactiveDismissDisabled(isSaving)
    }

    private var summary: some View {
        let new = preview.rows.filter { $0.status == .new }.count
        let matching = preview.rows.filter { $0.status == .matching }.count
        let conflicting = preview.rows.count - new - matching
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(new) new  ·  \(matching) matching  ·  \(conflicting) conflicting")
                .fontWeight(.medium)
            Text("Source contains \(preview.groupCount) groups, \(preview.experienceCount) games and \(preview.launchSetCount) Launch Sets.")
            if preview.launchSetCount > 0 {
                Text("Imported Launch Sets use the accounts in the backup. Matching local group names won’t add accounts.")
                    .foregroundStyle(.secondary)
            }
            Text("Community keeps existing Launch Sets and saved servers. New profiles will need sign-in.")
                .foregroundStyle(.secondary)
            if conflicting > 0 {
                Text("Differences show Community → incoming details.")
                    .font(.callout)
            }
            if !preview.recoveredFiles.isEmpty {
                Text("Read from recovery copies of \(preview.recoveredFiles.joined(separator: ", ")). The original files are unchanged.")
                    .foregroundStyle(.orange)
            }
        }
    }

    private func profileRow(_ row: MigrationPreview.Row) -> some View {
        AdaptivePanelRow(horizontalThreshold: 490) { compact in
            VStack(alignment: .leading, spacing: 3) {
                Text("@\(row.username)  ·  \(String(row.userID))").lineLimit(1)
                if row.status == .conflicting {
                    Text(verbatim: row.differences.joined(separator: "\n"))
                        .foregroundStyle(.secondary)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !compact { Spacer() }
            switch row.status {
            case .new:
                Text("New")
            case .matching:
                Text("Matching").foregroundStyle(.secondary)
            case .conflicting:
                Picker("Details for @\(row.username)", selection: Binding(
                    get: { replacements.contains(row.userID) },
                    set: { replace in
                        if replace { replacements.insert(row.userID) }
                        else { replacements.remove(row.userID) }
                    }
                )) {
                    Text("Keep Community").tag(false)
                    Text("Use Incoming").tag(true)
                }
                .labelsHidden()
                .frame(width: 165)
                .disabled(row.changedFields == ["private link"] && !includePrivateLinks)
            }
        }
        .padding(.vertical, 3)
    }

    private func commit() {
        isSaving = true
        failure = nil
        Task {
            defer { isSaving = false }
            do {
                let count = try await store.importMetadata(
                    draft, replacingUserIDs: replacements, includePrivateLinks: includePrivateLinks
                )
                didImport(count)
                dismiss()
            } catch {
                failure = "Import failed. \(error.localizedDescription)"
            }
        }
    }
}
