import SwiftUI

struct PressReaderView: View {
    let issue: PressIssue
    let name: String

    var body: some View {
        WakePaperScroll {
            cover()
            if issue.clips.isEmpty {
                ContentUnavailableView("No edition", systemImage: "newspaper", description: Text("All stories were held."))
            }
            ForEach(issue.clips) { clip in article(clip, lead: clip.id == issue.clips.first?.id) }
            audience()
            ShareLink(item: issue.asText(voyage: name)) {
                Label("Share this issue", systemImage: "square.and.arrow.up")
            }
        }.navigationTitle("Issue \(issue.day)")
    }

    private func cover() -> some View {
        VStack(spacing: 8) {
            Rectangle().frame(height: 3)
            Text("THE WAKE").font(.system(.largeTitle, design: .serif).weight(.black)).tracking(3)
            Text(name).font(.headline)
            Divider()
            HStack {
                Text("DAY \(issue.day)")
                Spacer()
                Text(issue.port.uppercased())
            }.font(WakeInk.instrument).foregroundStyle(WakeInk.orange)
            Rectangle().frame(height: 1)
        }
    }

    private func article(_ clip: NewsClip, lead: Bool) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(clip.byline(), systemImage: clip.id.symbol)
                .font(.caption.weight(.medium)).foregroundStyle(WakeInk.teal)
            Text(clip.title).font(.system(lead ? .title : .title2, design: .serif, weight: .bold))
            Text(clip.story).font(.system(.body, design: .serif)).lineSpacing(5)
            Divider()
        }
    }

    private func audience() -> some View {
        VStack(alignment: .leading, spacing: 9) {
            WakeFolioMark(title: "Circulation  /  \(issue.audience()) reads")
            ForEach(issue.readers) { row in
                LabeledContent(row.id.rawValue, value: "\(row.reads) reads · \(row.satisfaction)% appeal")
            }
            Text("\(issue.digitalReach()) digital reads · \(issue.approval())% overall approval")
                .foregroundStyle(WakeInk.muted)
        }.font(.subheadline)
    }
}

struct PressLibrary: View {
    let issues: [PressIssue]
    let voyage: String
    @State private var topic: PressBeat?
    @State private var term = ""
    @State private var audience: PressReader = .explorer

    var body: some View {
        let archive = PressArchive(issues: issues)
        let matches = archive.search(term, beat: topic)
        List {
            if issues.isEmpty {
                ContentUnavailableView("No editions yet", systemImage: "books.vertical",
                                       description: Text("Close a watch with Ship press posted to file the first issue."))
            } else {
                library(matches)
                results(archive)
                trends(archive)
                bylines(archive)
                ShareLink(item: archive.report(voyage)) { Label("Share circulation report", systemImage: "square.and.arrow.up") }
            }
        }.navigationTitle("Back issues").searchable(text: $term, prompt: "Search the paper")
    }

    private func library(_ matches: [PressIssue]) -> some View {
        Section {
            Picker("Topic", selection: $topic) {
                Text("All").tag(PressBeat?.none)
                ForEach(PressBeat.allCases) { Text($0.rawValue).tag(Optional($0)) }
            }
            if matches.isEmpty { Text("No issues match. Clear search or choose a different topic.") }
            ForEach(matches) { issue in
                NavigationLink { PressReaderView(issue: issue, name: voyage) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Day \(issue.day) · \(issue.port)").font(.caption).foregroundStyle(WakeInk.teal)
                        Text(issue.clips.first?.title ?? "Edition held").font(.headline)
                    }
                }.accessibilityIdentifier("press.issue.\(issue.day)")
            }
        }
    }

    private func results(_ archive: PressArchive) -> some View {
        Section("All editions") {
            LabeledContent("Reads", value: "\(archive.totalReads())")
            if let rate = archive.returnRate() { LabeledContent("Unclaimed", value: "\(rate)%") }
            if let cost = archive.costPerHundred() { LabeledContent("Quoted per 100 reads", value: "$\(cost)") }
            let missing = archive.gaps()
            if !missing.isEmpty {
                Text("Uncovered topics · " + missing.map(\.rawValue).joined(separator: ", ")).font(.footnote)
            }
        }
    }

    private func trends(_ archive: PressArchive) -> some View {
        Section("Subscriber history") {
            Picker("Readers", selection: $audience) {
                ForEach(PressReader.allCases) { Text($0.rawValue) }
            }
            Text(archive.flow(audience).map(String.init).joined(separator: " → ")).monospacedDigit()
            if let best = archive.favorite(audience) {
                NavigationLink("Highest reader impact · Day \(best.day)") { PressReaderView(issue: best, name: voyage) }
            }
        }
    }

    private func bylines(_ archive: PressArchive) -> some View {
        Section("Contributors") {
            ForEach(PressWriter.allCases) { author in
                let clips = archive.articles(by: author)
                DisclosureGroup("\(author.rawValue) · \(clips.count)") {
                    ForEach(clips.indices, id: \.self) { i in
                        LabeledContent(clips[i].title, value: "\(clips[i].quality)/100")
                    }
                }.disabled(clips.isEmpty)
            }
            if let author = archive.busiestWriter() {
                Text("Most published · \(author.rawValue)").font(.caption).foregroundStyle(WakeInk.teal)
            }
        }
    }
}

