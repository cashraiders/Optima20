import SwiftUI
import UniformTypeIdentifiers

private struct WakeTransferDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw WakeArchiveFault.invalid }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Portable backups are user-selected files. No voyage, archive or restore action needs a network request.
struct WakeArchiveScreen: View {
    @EnvironmentObject private var ledger: WakeLedgerStore
    @EnvironmentObject private var coordinator: WakeCoordinator
    @EnvironmentObject private var harbor: HarborShelfModel
    @AppStorage("wakeLedger.didReadBriefing") private var didReadBriefing = false
    @AppStorage("wake.motion") private var motion = true
    @AppStorage("wake.sound") private var sound = false
    @AppStorage("wake.firstStation") private var firstStation = ""
    @AppStorage("wake.reviewedVersion") private var reviewed = ""
    @State private var document = WakeTransferDocument(data: Data())
    @State private var hasBackup = false
    @State private var exporting = false
    @State private var importing = false
    @State private var working = false
    @State private var importPreview: WakeTransferBook?
    @State private var revision: WakeVoyage?
    @State private var confirmation: Action?
    @State private var feedback: String?

    private enum Action: String, Identifiable {
        case replace, rollback, reset, eraseAll, overwriteBackup
        var id: String { rawValue }
    }

    var body: some View {
        List {
            Section {
                LabeledContent("Voyages", value: String(ledger.voyages.count))
                LabeledContent("Current voyage", value: ledger.active.name)
                LabeledContent("Watch", value: "Day \(ledger.active.day) of \(ledger.active.days)")
                if working || ledger.busy { ProgressView("Preparing archive") }
                if let feedback { Text(feedback).accessibilityIdentifier("archive.feedback") }
                if let notice = ledger.storageNotice { Text(notice).foregroundStyle(WakeInk.orange) }
            } header: { Text("Local archive") }
            Section {
                Button { prepareExport() } label: { Label("Export voyages", systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("archive.export")
                Button { importing = true } label: { Label("Import voyages", systemImage: "square.and.arrow.down") }
                    .accessibilityIdentifier("archive.import")
            } footer: { Text("Export all voyages and their watch reports as JSON. Import previews the backup before replacing your local voyages.") }
            Section {
                Button {
                    if hasBackup { confirmation = .overwriteBackup }
                    else { keepBackup() }
                } label: { Label("Export to local backup", systemImage: "externaldrive.badge.plus") }
                .accessibilityIdentifier("backup.export")
                if hasBackup {
                    Button { previewImport(ledger.localBackup) } label: {
                        Label("Import local backup", systemImage: "externaldrive.badge.checkmark")
                    }.accessibilityIdentifier("backup.import")
                }
            } header: { Text("On this iPhone") } footer: {
                Text("Keep one JSON backup inside Wake Ledger. Reset voyages keeps this copy. Deleting the app or resetting all data removes it.")
            }
            Section {
                Button { checkRevision() } label: { Label("Review previous save", systemImage: "clock.arrow.circlepath") }
                    .accessibilityIdentifier("archive.previous")
                Button(role: .destructive) { confirmation = .reset } label: { Label("Reset voyages", systemImage: "trash") }
                    .accessibilityIdentifier("archive.reset")
            } footer: { Text("Reset removes every saved voyage and its previous revisions, then opens a fresh Aurora Passage.") }
            Section {
                Button(role: .destructive) { confirmation = .eraseAll } label: {
                    Label("Reset all local data", systemImage: "trash.slash")
                }.accessibilityIdentifier("archive.eraseAll")
            } footer: {
                Text("Also removes the downloaded directory, disconnects the service and resets preferences. Copies in Files are unaffected.")
            }
        }
        .onAppear { hasBackup = FileManager.default.fileExists(atPath: ledger.localBackup.path) }
        .navigationTitle("Data management")
        .foregroundStyle(WakeInk.navy)
        .listRowBackground(WakeInk.surface)
        .scrollContentBackground(.hidden)
        .background(WakeInk.paper)
        .disabled(working || ledger.busy)
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "Wake Ledger voyages") { result in
            switch result {
            case .success: feedback = "Archive exported."
            case .failure(let error): report(error)
            }
            document = WakeTransferDocument(data: Data())
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do { previewImport(try result.get()) } catch { report(error) }
        }
        .alert(item: $confirmation) { action in
            switch action {
            case .replace:
                return Alert(title: Text("Replace local voyages?"),
                             message: Text("This backup contains \(summary(importPreview?.voyages.count ?? 0)). It will replace your current archive."),
                             primaryButton: .destructive(Text("Import archive")) { finishImport() },
                             secondaryButton: .cancel { importPreview = nil })
            case .rollback:
                return Alert(title: Text("Restore the previous save?"),
                             message: Text("\(revision?.name ?? "") · Day \(revision?.day ?? 0) · $\(revision?.cash ?? 0) reserve · Mood \(revision?.mood ?? 0)/100. This replaces the current save of this voyage."),
                             primaryButton: .destructive(Text("Restore save")) {
                                 do {
                                     if let revision { try ledger.restoreRevision(revision); feedback = "Previous save restored." }
                                 } catch { report(error) }
                                 revision = nil
                             }, secondaryButton: .cancel { revision = nil })
            case .overwriteBackup:
                return Alert(title: Text("Replace the local backup?"),
                             message: Text("The last backup on this iPhone will be replaced by all current voyages."),
                             primaryButton: .destructive(Text("Replace backup")) { keepBackup() },
                             secondaryButton: .cancel())
            case .eraseAll:
                return Alert(title: Text("Reset Wake Ledger?"),
                             message: Text("Erase all voyages, the local backup, previous saves, downloaded notes and preferences on this device? This cannot be undone."),
                             primaryButton: .destructive(Text("Erase local data")) { resetAll() },
                             secondaryButton: .cancel())
            case .reset:
                return Alert(title: Text("Erase all voyages?"),
                             message: Text("Export a backup first if you want to keep your watch records."),
                             primaryButton: .destructive(Text("Erase voyages")) {
                                 do { try ledger.resetArchive(); feedback = "Archive reset. Aurora Passage is ready." }
                                 catch { report(error) }
                             }, secondaryButton: .cancel())
            }
        }
    }

    private func resetAll() {
        do {
            try ledger.resetArchive(includingBackup: true)
            harbor.restoreOnboardEdition()
            coordinator.overview()
            coordinator.open(.bridge)
            coordinator.overlay = nil
            sound = false
            motion = true
            firstStation = ""
            reviewed = ""
            didReadBriefing = false
        } catch { report(error) }
    }

    private func keepBackup() {
        working = true
        Task {
            defer { working = false }
            do {
                try await ledger.exportData(keepLocalCopy: true)
                hasBackup = true
                feedback = "Exported \(summary(ledger.voyages.count)) to the local backup."
            } catch { report(error) }
        }
    }

    private func prepareExport() {
        working = true
        Task {
            defer { working = false }
            do {
                let data = try await ledger.exportData()
                document = WakeTransferDocument(data: data)
                working = false
                await Task.yield()
                exporting = true
            } catch { report(error) }
        }
    }

    private func previewImport(_ url: URL) {
        working = true
        Task {
            defer { working = false }
            do {
                importPreview = try await Task.detached(priority: .userInitiated) {
                    let granted = url.startAccessingSecurityScopedResource()
                    defer { if granted { url.stopAccessingSecurityScopedResource() } }
                    let file = try FileHandle(forReadingFrom: url)
                    defer { try? file.close() }
                    let data = try file.read(upToCount: WakeVoyageArchive.byteLimit + 1) ?? Data()
                    return try WakeTransferBook.decode(data)
                }.value
                confirmation = .replace
            } catch { report(error) }
        }
    }

    private func finishImport() {
        guard let book = importPreview else { return }
        importPreview = nil
        working = true
        Task {
            defer { working = false }
            do { try await ledger.importBook(book); feedback = "Imported \(summary(book.voyages.count))." }
            catch { report(error) }
        }
    }

    private func checkRevision() {
        do {
            let previous = try ledger.previousRevision()
            if previous == ledger.active && !ledger.restoredFromPrevious { feedback = "This voyage has one distinct save." }
            else { revision = previous; confirmation = .rollback }
        } catch { report(error) }
    }

    private func summary(_ count: Int) -> String {
        count == 1 ? "1 voyage" : "\(count) voyages"
    }

    private func report(_ error: Error) {
        let value = error as NSError
        if value.domain == NSCocoaErrorDomain && value.code == NSUserCancelledError { return }
        feedback = error.localizedDescription
    }
}
