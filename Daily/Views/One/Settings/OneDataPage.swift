#if os(iOS)
import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// The backup on its way to Files or iCloud Drive.
private struct OneBackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Sync, backup, privacy and erasing.
struct OneDataPage: View {
    @Environment(\.modelContext) private var context
    @AppStorage(DataStore.syncKey) private var iCloudSync = true
    /// Seconds since 1970; 0 before the first backup.
    @AppStorage("pref.lastBackup") private var lastBackup: Double = 0

    @State private var backup: OneBackupFile?
    @State private var saving = false
    @State private var importing = false
    @State private var pendingRestore: URL?
    @State private var askRestore = false
    @State private var askErase = false
    @State private var askEraseAgain = false
    @State private var message: String?

    var body: some View {
        OnePage("Your data") {
            OneNote("Everything you add stays on your iPhone, and in your own iCloud while sync is on.")
            storageCard
            if let message { OneNote(message) }
            privacyCard
            OneNote("A backup holds your meals, recipes, groceries, workouts, events and settings. Photos, your journal and restaurants aren’t in it.")
        }
    }

    // MARK: Sync and backup

    private var syncLine: String {
        if iCloudSync != startedSynced { return "Changes the next time Daily opens" }
        switch DataStore.mode {
        case .iCloud: return "Your other devices stay in step"
        case .local(let reason): return reason
        }
    }

    /// Whether this launch wanted sync; the switch only counts from the next one.
    private var startedSynced: Bool {
        if case .local(let reason) = DataStore.mode, reason == "iCloud sync is off" { return false }
        return true
    }

    private var storageCard: some View {
        OneCard {
            OneSwitch("Sync with iCloud", detail: syncLine, isOn: $iCloudSync)
            OneDivider()
            saveRow
            OneDivider()
            restoreRow
        }
    }

    private var saveRow: some View {
        Button { makeBackup() } label: {
            OneRow("Save a backup", detail: backupLine, symbol: "square.and.arrow.down")
        }
        .buttonStyle(.plain)
        .fileExporter(isPresented: $saving, document: backup, contentType: .json, defaultFilename: backupName) { result in
            switch result {
            case .success:
                lastBackup = Date().timeIntervalSince1970
                message = "Backup saved."
            case .failure(let error):
                message = "Couldn’t save the backup: " + error.localizedDescription
            }
            backup = nil
        }
    }

    private var restoreRow: some View {
        Button { importing = true } label: {
            OneRow("Restore a backup", detail: "Replaces what’s here", symbol: "arrow.uturn.backward")
        }
        .buttonStyle(.plain)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result {
                pendingRestore = url
                // The question waits for the file picker to leave the screen, or it wouldn't show.
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    askRestore = true
                }
            }
        }
        .confirmationDialog("Replace everything with this backup?", isPresented: $askRestore, titleVisibility: .visible) {
            Button("Replace everything", role: .destructive) { restore() }
        } message: {
            Text("What’s in Daily now is replaced. You can’t undo this.")
        }
    }

    private var backupLine: String {
        guard lastBackup > 0 else { return "To Files or iCloud Drive" }
        return "Last one " + Date(timeIntervalSince1970: lastBackup).formatted(.dateTime.month(.abbreviated).day())
    }

    private var backupName: String { "Daily backup " + DayKey.of(Date()) }

    private func makeBackup() {
        do {
            let url = try Backup.export(context: context)
            backup = OneBackupFile(data: try Data(contentsOf: url))
            message = nil
            saving = true
        } catch {
            message = "Couldn’t make a backup: " + error.localizedDescription
        }
    }

    private func restore() {
        guard let url = pendingRestore else { return }
        pendingRestore = nil
        do {
            let count = try Backup.restore(from: url, context: context)
            message = "Restored \(count) meals, recipes, workouts and events."
        } catch {
            message = "Couldn’t restore: " + error.localizedDescription
        }
    }

    // MARK: Privacy and erasing

    private var privacyCard: some View {
        OneCard {
            Link(destination: Legal.privacy) {
                OneRow("Privacy", detail: "What Daily keeps, and where", symbol: "hand.raised")
            }
            .buttonStyle(.plain)
            OneDivider()
            eraseRow
        }
    }

    private var eraseRow: some View {
        Button { askErase = true } label: {
            OneRow("Erase everything", detail: "Asks you twice", symbol: "xmark")
        }
        .buttonStyle(.plain)
        .confirmationDialog("Erase everything in Daily?", isPresented: $askErase, titleVisibility: .visible) {
            Button("Erase everything", role: .destructive) { askAgain() }
        } message: {
            Text("Every meal, workout, event, recipe, restaurant and photo, here and in your iCloud, plus your settings. Your subscription isn’t affected.")
        }
        .alert("Are you sure?", isPresented: $askEraseAgain) {
            Button("Erase it all", role: .destructive) { erase() }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("This can’t be undone. Save a backup first if you might want it back.")
        }
    }

    /// The second question waits for the first one to leave the screen, or it wouldn't show.
    private func askAgain() {
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            askEraseAgain = true
        }
    }

    private func erase() {
        do {
            try Backup.eraseEverything(context: context)
            message = "Everything was erased. Daily starts fresh the next time it opens."
        } catch {
            message = "Couldn’t erase: " + error.localizedDescription
        }
    }
}
#endif
