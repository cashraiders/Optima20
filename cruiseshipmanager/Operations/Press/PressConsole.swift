import SwiftUI

struct PressConsole: View {
    @Binding var station: PressStation
    let voyage: WakeVoyage

    var body: some View {
        let brief = PressBrief(voyage)
        let edition = PressEdition(station: station, brief: brief)
        List {
            masthead(edition.issue)
            Section("Production") {
                NavigationLink { PressLineupDesk(station: $station, brief: brief) } label: {
                    Label("Story board", systemImage: "square.grid.3x2")
                }.accessibilityIdentifier("press.lineup")
                NavigationLink { PressDeliveryDesk(station: $station, voyage: voyage) } label: {
                    Label("Print & distribution", systemImage: "printer")
                }.accessibilityIdentifier("press.delivery")
                NavigationLink { PressReaderView(issue: edition.issue, name: voyage.name) } label: {
                    Label("Preview the paper", systemImage: "newspaper")
                }.accessibilityIdentifier("press.read")
            }
            choices()
            Section("Production notes") {
                ForEach(edition.feedback(plan: station.delivery), id: \.self) { tip in
                    Text(tip).font(.subheadline)
                }
            }
        }
    }

    private func masthead(_ issue: PressIssue) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("THE WAKE").font(.system(.title, design: .serif).bold())
                Spacer()
                Text("Nº \(issue.day)").font(WakeInk.instrument).foregroundStyle(WakeInk.orange)
            }
            Divider()
            Text(issue.clips.first?.title ?? "No stories ready").font(.headline)
            Text("\(issue.audience()) readers · \(issue.circulation()) subscribers").font(.subheadline)
            ProgressView(value: Double(issue.audience()), total: 300).tint(WakeInk.teal)
            Text("\(issue.clips.count) ready  /  \(issue.held) held  /  \(issue.unused) unclaimed copies")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }.padding(.vertical, 6)
    }

    private func choices() -> some View {
        Section("Editorial desk") {
            NavigationLink { PressTrials(station: $station, brief: PressBrief(voyage)) } label: {
                Label("Compare editions", systemImage: "rectangle.split.2x1")
            }.accessibilityIdentifier("press.compare")
            NavigationLink { PressOutlook(station: station, voyage: voyage) } label: {
                Label("Circulation outlook", systemImage: "chart.xyaxis.line")
            }.accessibilityIdentifier("press.outlook")
            NavigationLink { PressLibrary(issues: station.log, voyage: voyage.name) } label: {
                Label("Back issues · \(station.log.count)", systemImage: "books.vertical")
            }.accessibilityIdentifier("press.archive")
        }
    }
}

private struct PressLineupDesk: View {
    @Binding var station: PressStation
    let brief: PressBrief
    @State private var selected: PressPitch?
    @State private var adding = false

    var body: some View {
        let run = PressEdition(station: station, brief: brief).run
        List {
            production(run)
            Section {
                ForEach(run.proofs) { proof in
                    storyRow(proof)
                }.onMove { station.lineup.pitches.move(fromOffsets: $0, toOffset: $1) }
                Button("Commission a story", systemImage: "plus") { adding = true }
                    .accessibilityIdentifier("press.add").disabled(run.proofs.count >= 6)
            } header: { Text("Lead first · Tap a story to edit") }
            editing(run)
            Section("Writer hours") {
                ForEach(PressWriter.allCases) { author in workload(author, run) }
            }
        }
        .navigationTitle("Story board")
        .toolbar { EditButton() }
        .sheet(item: $selected) { pitch in pitchEditor(pitch) }
        .sheet(isPresented: $adding) { commissions() }
    }

    private func production(_ run: PressRun) -> some View {
        Section {
            Picker("Format", selection: $station.lineup.page) {
                ForEach(PressPage.allCases, id: \.self) { page in Text(page.rawValue) }
            }
            let free = station.lineup.columnsLeft()
            Text(free >= 0 ? "\(free) columns free" : "\(-free) columns over the limit")
                .foregroundStyle(free < 0 ? WakeInk.orange : WakeInk.teal)
            Text("\(run.minutes) / \(station.lineup.editorMinutes()) edit minutes · \(station.lineup.camerasNeeded()) / 2 photo slots")
                .font(.caption.monospacedDigit())
            Toggle("Fact checking", isOn: $station.lineup.check)
            Toggle("Second editor", isOn: $station.lineup.extraEditor)
            Toggle("Authorize overtime", isOn: $station.lineup.overtime)
        } footer: {
            Text("Stories run in order while space, author hours and edit time last. The first accepted story leads. Fact checks improve quality but use 18 extra minutes per story.")
        }
    }

    private func storyRow(_ proof: PressProof) -> some View {
        Button { selected = proof.pitch } label: {
            HStack {
                Image(systemName: proof.id.symbol).foregroundStyle(WakeInk.teal).frame(width: 24)
                VStack(alignment: .leading, spacing: 5) {
                    Text(proof.id.rawValue).font(.headline)
                    Text("\(proof.pitch.writer.rawValue) · \(proof.pitch.length.rawValue) · \(proof.pitch.hours(brief))h")
                        .font(.subheadline)
                    Text(proof.placement()).font(.footnote).foregroundStyle(proof.hold == nil ? WakeInk.muted : WakeInk.orange)
                }
                Spacer()
                if station.lineup.locked.contains(proof.id) { Image(systemName: "lock") }
                Image(systemName: "pencil")
            }
        }.buttonStyle(.plain).accessibilityIdentifier("press.story." + proof.id.rawValue)
    }

    private func editing(_ run: PressRun) -> some View {
        Section {
            Button("Cut to fit") {
                station.lineup = run.reduceToFit(recent: station.recent())
            }.disabled(!run.proofs.contains { $0.hold != nil && !station.lineup.locked.contains($0.id) })
            Button("Refresh unlocked stories") {
                let fresh = station.recent()
                let load = station.load
                station.lineup.rotate(brief, recent: fresh, load: load)
            }.disabled(station.lineup.locked.count == station.lineup.pitches.count)
                .accessibilityIdentifier("press.rotate")
        } footer: {
            Text("Cut to fit tries other writers and shorter formats, then drops stories still on hold. Locked stories stay on the board through cuts and refreshes.")
        }
    }

    private func workload(_ writer: PressWriter, _ run: PressRun) -> some View {
        let planned = station.lineup.booked(writer, in: brief)
        let cap = writer.capacity(station.load, overtime: station.lineup.overtime)
        return VStack(alignment: .leading, spacing: 5) {
            LabeledContent(writer.rawValue, value: "\(planned) / \(cap)h").foregroundStyle(planned > cap ? WakeInk.orange : WakeInk.navy)
            Text(writer.beats().map(\.rawValue).joined(separator: " + ")).font(.caption)
            Text("Fatigue \(station.load[writer, default: 0]) → \(run.overnight()[writer, default: 0]) of 6")
                .font(.caption).foregroundStyle(WakeInk.muted)
        }
    }

    private func pitchEditor(_ pitch: PressPitch) -> some View {
        PressArticleEditor(pitch: pitch, brief: brief, locked: station.lineup.locked.contains(pitch.beat),
                           canDrop: station.lineup.pitches.count > 1) { updated, action in
            switch action {
            case .remove: station.lineup.drop(updated.beat)
            case .lead: station.lineup.revise(updated); station.lineup.promote(updated.beat)
            case .save: station.lineup.revise(updated)
            case .pin: station.lineup.revise(updated); station.lineup.protect(updated.beat)
            }
            selected = nil
        }
    }

    private func commissions() -> some View {
        let open = station.lineup.unassigned()
        let ranked = brief.rankedIdeas(recent: station.recent()).filter(open.contains)
        return NavigationStack {
            List(ranked) { topic in
                Button {
                    let load = station.load
                    station.lineup.commission(topic, brief: brief, load: load)
                    adding = false
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Label(topic.rawValue, systemImage: topic.symbol)
                        Text(topic.headline(brief)).foregroundStyle(WakeInk.navy)
                        Text("\(topic.newsValue(brief))/100 · \(topic.interviewHours(brief))h interview · \(topic.relatedOffice().rawValue)")
                            .font(.caption).foregroundStyle(WakeInk.muted)
                    }
                }
            }
            .navigationTitle("Commission")
            .toolbar { Button("Cancel") { adding = false } }
        }
    }
}

private struct PressArticleEditor: View {
    enum Decision { case save, lead, remove, pin }
    @Environment(\.dismiss) private var dismiss
    @State var pitch: PressPitch
    let brief: PressBrief
    let locked: Bool
    let canDrop: Bool
    let action: (PressPitch, Decision) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section(pitch.beat.headline(brief)) {
                    Picker("Writer", selection: $pitch.writer) {
                        ForEach(PressWriter.allCases) { writer in
                            Text("\(writer.rawValue) · \(writer.fit(pitch.beat)) fit")
                        }
                    }
                    Picker("Length", selection: $pitch.length) {
                        ForEach(PressLength.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    Toggle("Book a photo slot", isOn: $pitch.photo)
                    Text("\(pitch.space()) columns · \(pitch.hours(brief)) writer hours")
                }
                Section {
                    Button("Make lead story") { action(pitch, .lead) }.accessibilityIdentifier("press.lead")
                    Button(locked ? "Unlock for refresh" : "Protect from cuts") { action(pitch, .pin) }
                    Button("Drop story", role: .destructive) { action(pitch, .remove) }.disabled(!canDrop || locked)
                }
            }
            .navigationTitle(pitch.beat.rawValue).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { action(pitch, .save) } }
            }
        }
    }
}

