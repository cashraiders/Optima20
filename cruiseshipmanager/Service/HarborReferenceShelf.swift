import SwiftUI

struct HarborReferenceShelf: View {
    @EnvironmentObject private var shelf: HarborShelfModel
    @EnvironmentObject private var ledger: WakeLedgerStore
    @State private var query = ""
    private enum Sheet: Identifiable {
        case source, port(HarborDeskNote), coverage(WakeVoyage)

        var id: String {
            switch self {
            case .source: return "source"
            case .port(let note): return "port." + note.id
            case .coverage(let voyage): return "worksheet." + voyage.id.uuidString
            }
        }
    }

    @State private var sheet: Sheet?
    @FocusState private var filtering: Bool

    private var matchedNotes: [HarborDeskNote] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return shelf.guide?.ports.filter { $0.matchesDeskQuery(term) } ?? []
    }

    var body: some View {
        let notes = matchedNotes
        let routeOrder = notes.reduce(into: [String]()) { order, note in
            if !order.contains(note.route) { order.append(note.route) }
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Departure and arrival notes for your next watch.")
                        .font(.subheadline)
                        .foregroundStyle(WakeInk.muted)
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").foregroundStyle(WakeInk.muted)
                        TextField("Port, country or route", text: $query)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .focused($filtering).submitLabel(.search)
                            .foregroundStyle(WakeInk.navy)
                            .onSubmit { filtering = false }
                        if !query.isEmpty {
                            Button { query = "" } label: {
                                Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                            }.accessibilityLabel("Clear search")
                        }
                    }
                    .padding(.leading, 14).frame(minHeight: 48)
                    .background(WakeInk.surface, in: RoundedRectangle(cornerRadius: 12))
                    Button { filtering = false; sheet = .source } label: {
                        HStack(spacing: 10) {
                            Image(systemName: shelf.downloaded == nil ? "books.vertical" : "arrow.down.circle")
                                .font(.body.weight(.medium))
                                .foregroundStyle(WakeInk.teal)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Directory source").font(.subheadline.weight(.semibold))
                                Text(shelf.downloaded == nil ? "Onboard edition" : "Downloaded edition")
                                    .font(.caption).foregroundStyle(WakeInk.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(WakeInk.muted)
                        }
                        .padding(14).foregroundStyle(WakeInk.navy)
                        .background(WakeInk.tint, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("harbor.source")
                    Button {
                        filtering = false
                        sheet = .coverage(ledger.active)
                    } label: {
                        Label("Coverage check", systemImage: "gauge.with.dots.needle.67percent")
                            .font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(14)
                            .foregroundStyle(WakeInk.orange).background(WakeInk.surface, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("harbor.calculator")
                    if let note = shelf.networkNote {
                        Text(note).font(.footnote).foregroundStyle(WakeInk.muted).accessibilityIdentifier("harbor.syncMessage")
                    }
                }

                if shelf.guide == nil {
                    ContentUnavailableView("Directory unavailable", systemImage: "book.closed",
                                           description: Text("Connect a directory source to load the port notes."))
                } else if notes.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    ForEach(routeOrder, id: \.self) { route in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(route.uppercased())
                                .font(.caption.weight(.bold).monospaced()).tracking(1.3)
                                .foregroundStyle(WakeInk.orange).accessibilityAddTraits(.isHeader)
                                .padding(.bottom, 8)
                            ForEach(notes.filter { $0.route == route }) { note in
                                Button { filtering = false; sheet = .port(note) } label: {
                                    HStack(spacing: 13) {
                                        Image(systemName: note.call == .departure ? "arrow.up.right" : "arrow.down.right")
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(note.call == .departure ? WakeInk.teal : WakeInk.orange)
                                            .frame(width: 32, height: 32)
                                            .background(note.call == .departure ? WakeInk.tint : WakeInk.peach, in: Circle())
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(verbatim: note.name).font(.headline).foregroundStyle(WakeInk.navy)
                                            Text("\(note.country) · \(note.call.label)")
                                                .font(.subheadline).foregroundStyle(WakeInk.muted)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(WakeInk.muted)
                                    }
                                    .padding(.vertical, 11)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Rectangle().fill(WakeInk.line).frame(height: 1).accessibilityHidden(true)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .frame(maxWidth: 650, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(WakeInk.paper)
        .navigationTitle("Port directory")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        // A single sheet owns each detail transition. The scroll view and the selected edition
        // stay stable when a network refresh arrives or a previous sheet finishes dismissing.
        .sheet(item: $sheet) { destination in
            NavigationStack {
                switch destination {
                case .source:
                    HarborSourceEditor(shelf: shelf)
                case .port(let note):
                    HarborPortFolio(note: note)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { closeButton("port.close") }
                case .coverage(let voyage):
                    HarborCoverageDesk(voyage: voyage, shelf: shelf)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { closeButton("coverage.close") }
                }
            }
        }
    }

    private func closeButton(_ id: String) -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close") { sheet = nil }.accessibilityIdentifier(id)
        }
    }
}

private struct HarborPortFolio: View {
    let note: HarborDeskNote

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 9) {
                    Label(note.call.label.uppercased(), systemImage: note.call == .departure ? "arrow.up.right" : "arrow.down.right")
                        .font(.caption.bold().monospaced()).tracking(1.3).foregroundStyle(WakeInk.orange)
                    Text("\(note.route) · \(note.country)").font(.headline).foregroundStyle(WakeInk.navy)
                    Text(verbatim: note.opening).font(.body).foregroundStyle(WakeInk.navy).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 8)
                HarborDeskParagraph(title: "Turnaround", symbol: "arrow.triangle.2.circlepath", detail: note.turnaround)
                HarborDeskParagraph(title: "Guest service", symbol: "person.2", detail: note.hospitality)
                HarborDeskParagraph(title: "If plans change", symbol: "arrow.triangle.branch", detail: note.recovery)
            }
            .padding(22).frame(maxWidth: 650, alignment: .leading).frame(maxWidth: .infinity)
        }
        .background(WakeInk.paper)
        .navigationTitle(note.name)
    }
}

private struct HarborDeskParagraph: View {
    let title: String
    let symbol: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle().fill(WakeInk.line).frame(height: 1).accessibilityHidden(true)
            Label(title, systemImage: symbol).font(.headline)
                .foregroundStyle(WakeInk.teal).accessibilityAddTraits(.isHeader)
            Text(verbatim: detail)
                .foregroundStyle(WakeInk.navy).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct HarborSourceEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var shelf: HarborShelfModel
    @State private var address: String
    @State private var attempt: Int = 0
    @State private var busy = false
    @State private var issue: String?
    @FocusState private var editing: Bool

    init(shelf: HarborShelfModel) {
        self.shelf = shelf
        let seed = shelf.savedSite.isEmpty && ProcessInfo.processInfo.environment["WAKE_TEST_RUN"] == nil
            ? HarborShelfModel.publishedOrigin
            : shelf.savedSite
        _address = State(initialValue: seed)
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Edition", value: shelf.guide?.edition ?? "Unavailable")
                if let date = shelf.downloaded {
                    LabeledContent("Downloaded") { Text(date, format: .dateTime.month().day().hour().minute()) }
                }
            } header: {
                Text(shelf.downloaded == nil ? "Onboard" : "Saved on this device")
            }
            Section {
                TextField("HTTPS site address", text: $address)
                    .accessibilityLabel("HTTPS site address")
                    .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().focused($editing)
                    .disabled(busy).submitLabel(.done).onSubmit { editing = false }
                Button {
                    editing = false
                    issue = nil
                    busy = true
                    attempt += 1
                } label: {
                    HStack {
                        Text(busy ? "Downloading…" : "Download directory")
                        if busy { Spacer(); ProgressView() }
                    }
                }
                .disabled(busy || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let issue {
                    Text(verbatim: issue).font(.footnote).foregroundStyle(WakeInk.orange)
                        .accessibilityLabel("Directory error. \(issue)")
                }
            } header: {
                Text("Hosted edition")
            } footer: {
                Text("Connecting enables directory updates when this device reconnects. Coverage checks send anonymous numbers only when you request a server comparison.")
            }
            if shelf.downloaded != nil {
                Section {
                    HarborAvailabilityButton(shelf: shelf)

                    Button("Restore onboard edition") {
                        shelf.restoreOnboardEdition()
                        dismiss()
                    }
                    .disabled(busy)
                } footer: {
                    Text("Removes the downloaded notes and their site address from this device.")
                }
            }
        }
        .scrollContentBackground(.hidden).background(WakeInk.paper)
        .foregroundStyle(WakeInk.navy).tint(WakeInk.orange)
        .navigationTitle("Directory source").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
        }
        .task(id: attempt) {
            guard attempt > 0 else { return }
            defer { busy = false }
            do {
                try await shelf.installHostEdition(address)
                dismiss()
            } catch {
                if !Task.isCancelled {
                    issue = (error as? HarborServiceIssue ?? .connection).localizedDescription
                }
            }
        }
    }
}
