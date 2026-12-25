import Foundation

enum PressWriter: String, Codable, CaseIterable, Identifiable {
    case lee = "Lee", lucia = "Lucia", anwar = "Anwar", cam = "Cam"
    var id: Self { self }

    func beats() -> [PressBeat] {
        switch self {
        case .lee: [.sport, .people]
        case .lucia: [.table, .backstage]
        case .anwar: [.port, .travel]
        case .cam: [.science, .forecast]
        }
    }

    func fit(_ beat: PressBeat) -> Int {
        let rank = beats().firstIndex(of: beat)
        return rank.map { $0 == 0 ? 20 : 16 } ?? 6
    }

    func capacity(_ load: [PressWriter: Int], overtime: Bool) -> Int {
        max(2, 6 - (load[self] ?? 0) / 2) + (overtime ? 2 : 0)
    }

    func pictureScore(in air: HarborAir, subject: PressBeat) -> Int {
        let location = [.port, .forecast, .science, .travel, .sport].contains(subject)
        let light = location ? max(-10, air.visibility - air.rain / 4) : 5
        return min(20, max(0, (self == .cam ? 12 : 7) + light))
    }
}

enum PressLength: String, CaseIterable, Codable {
    case brief = "Brief", column = "Column", feature = "Feature"
    var units: Int {
        switch self { case .brief: 1; case .column: 2; case .feature: 4 }
    }
}

struct PressPitch: Codable, Equatable, Identifiable {
    var beat: PressBeat
    var writer: PressWriter
    var length: PressLength
    var photo: Bool
    var id: PressBeat { beat }

    func space() -> Int {
        length.units + (photo ? 1 : 0)
    }

    func hours(_ brief: PressBrief) -> Int {
        let reporting = beat.interviewHours(brief)
        let writing = length.units - (writer.fit(beat) >= 16 && length != .brief ? 1 : 0)
        return reporting + writing + (photo ? 1 : 0)
    }

    func deskTime(check: Bool) -> Int {
        length.units * 8 + (photo ? 8 : 0) + (check ? 18 : 0)
    }

    func merit(_ brief: PressBrief, fatigue: Int, repeatCount: Int, checked: Bool) -> Int {
        let detail = min(16, 5 * length.units)
        let image = photo ? writer.pictureScore(in: brief.call.weather, subject: beat) : 0
        let accuracy = checked ? 10 : 0
        let score = beat.newsValue(brief) / 2 + writer.fit(beat) + detail + image + accuracy
        return min(100, max(0, score - 4 * fatigue - 8 * repeatCount))
    }

    func replacing(_ author: PressWriter, format: PressLength) -> Self {
        var story = self
        story.writer = author
        story.length = format
        return story
    }
}

enum PressPage: String, Codable, CaseIterable {
    case slip = "Flyer", spread = "Spread", weekend = "Magazine"
    var columns: Int {
        switch self { case .slip: 5; case .spread: 10; case .weekend: 16 }
    }
    func stockPerCopy() -> Int {
        switch self { case .slip: 1; case .spread: 2; case .weekend: 4 }
    }
}

struct PressLineup: Codable, Equatable {
    var pitches: [PressPitch]
    var page: PressPage = .spread
    var check = true
    var overtime = false
    var extraEditor = false
    var locked: Set<PressBeat> = []

    func checkPlan() throws {
        let slots = Set(pitches.map(\.beat))
        guard (1...6).contains(pitches.count), slots.count == pitches.count, locked.isSubset(of: slots)
        else { throw WakeArchiveFault.invalid }
    }

    func unassigned() -> [PressBeat] {
        PressBeat.allCases.filter { topic in !pitches.contains { $0.beat == topic } }
    }

    func columnsLeft() -> Int {
        page.columns - pitches.reduce(0) { $0 + $1.space() }
    }

    func editorMinutes() -> Int {
        (extraEditor ? 210 : 125) + (overtime ? 30 : 0)
    }

    func booked(_ writer: PressWriter, in brief: PressBrief) -> Int {
        pitches.filter { $0.writer == writer }.reduce(0) { $0 + $1.hours(brief) }
    }

    func camerasNeeded() -> Int {
        pitches.reduce(0) { $0 + ($1.photo ? 1 : 0) }
    }

    func writerFor(_ beat: PressBeat, brief: PressBrief, load: [PressWriter: Int]) -> PressWriter {
        let candidates = PressWriter.allCases.map { writer -> (PressWriter, Int) in
            let slack = writer.capacity(load, overtime: overtime) - booked(writer, in: brief)
            return (writer, 5 * slack + writer.fit(beat))
        }
        return candidates.max { $0.1 < $1.1 }?.0 ?? .lee
    }

    mutating func commission(_ beat: PressBeat, brief: PressBrief, load: [PressWriter: Int]) {
        guard pitches.count < 6, unassigned().contains(beat) else { return }
        let format: PressLength = columnsLeft() > 2 ? .column : .brief
        let author = writerFor(beat, brief: brief, load: load)
        pitches.append(.init(beat: beat, writer: author, length: format, photo: false))
    }

    mutating func drop(_ beat: PressBeat) {
        guard pitches.count > 1, !locked.contains(beat) else { return }
        pitches.removeAll { $0.beat == beat }
    }

    mutating func promote(_ beat: PressBeat) {
        guard let index = pitches.firstIndex(where: { $0.beat == beat }), index > 0 else { return }
        let story = pitches.remove(at: index)
        pitches.insert(story, at: 0)
    }

    mutating func revise(_ story: PressPitch) {
        guard let slot = pitches.firstIndex(where: { $0.beat == story.beat }) else { return }
        pitches[slot] = story
    }

    mutating func protect(_ beat: PressBeat) {
        guard pitches.contains(where: { $0.beat == beat }) else { return }
        if !locked.insert(beat).inserted { locked.remove(beat) }
    }

    mutating func rotate(_ brief: PressBrief, recent: [PressBeat], load: [PressWriter: Int]) {
        let count = pitches.count
        pitches.removeAll { !locked.contains($0.beat) }
        for topic in brief.rankedIdeas(recent: recent) where pitches.count < count {
            commission(topic, brief: brief, load: load)
        }
    }
}

enum PressHold: String, Equatable {
    case space = "No column space", reporter = "Reporter at capacity", editor = "Copy desk full", camera = "No camera slot"
}

struct PressProof: Identifiable {
    let pitch: PressPitch
    let hold: PressHold?
    let quality: Int
    let start: Int
    var id: PressBeat { pitch.beat }

    func placement() -> String {
        if let hold { return hold.rawValue }
        return pitch.space() == 1 ? "Column \(start)" : "Columns \(start)–\(start + pitch.space() - 1)"
    }
}

struct PressRun {
    let lineup: PressLineup
    let load: [PressWriter: Int]
    let brief: PressBrief
    var minutes = 0
    var columns = 0
    var cameras = 0
    var assignments: [PressWriter: Int] = [:]
    var proofs: [PressProof] = []

    init(_ lineup: PressLineup, brief: PressBrief, load: [PressWriter: Int], recent: [PressBeat]) {
        self.lineup = lineup
        self.brief = brief
        self.load = load
        for pitch in lineup.pitches { submit(pitch, recent: recent) }
    }

    func blocking(_ pitch: PressPitch) -> PressHold? {
        if columns + pitch.space() > lineup.page.columns { return .space }
        if pitch.photo && cameras == 2 { return .camera }
        let left = pitch.writer.capacity(load, overtime: lineup.overtime) - assignments[pitch.writer, default: 0]
        if pitch.hours(brief) > left { return .reporter }
        if minutes + pitch.deskTime(check: lineup.check) > lineup.editorMinutes() { return .editor }
        return nil
    }

    private mutating func submit(_ pitch: PressPitch, recent: [PressBeat]) {
        let hold = blocking(pitch)
        let repeats = recent.filter { $0 == pitch.beat }.count
        let quality = pitch.merit(brief, fatigue: load[pitch.writer, default: 0], repeatCount: repeats, checked: lineup.check)
        proofs.append(.init(pitch: pitch, hold: hold, quality: hold == nil ? quality : 0, start: columns + 1))
        guard hold == nil else { return }
        assignments[pitch.writer, default: 0] += pitch.hours(brief)
        columns += pitch.space()
        if pitch.photo { cameras += 1 }
        minutes += pitch.deskTime(check: lineup.check)
    }

    func overnight() -> [PressWriter: Int] {
        var result: [PressWriter: Int] = [:]
        for writer in PressWriter.allCases {
            let hours = assignments[writer, default: 0]
            let change = hours > 5 ? 2 : hours >= 4 ? 1 : hours > 2 ? -1 : -2
            result[writer] = max(0, min(6, load[writer, default: 0] + change))
        }
        return result
    }

    func overtimeHours() -> Int {
        assignments.reduce(0) { $0 + max(0, $1.value - $1.key.capacity(load, overtime: false)) }
    }

    func bylineCost() -> Int {
        let labor = assignments.values.reduce(0,+) * 2 + overtimeHours() * 2
        return labor + (lineup.extraEditor ? 12 : 0) + (lineup.check ? 7 : 0) + 3 * cameras
    }

    func published() -> [PressProof] {
        proofs.filter { $0.hold == nil }
    }

    func editScore() -> Int {
        let print = published()
        let lead = print.first?.quality ?? 0
        return (print.reduce(0) { $0 + $1.quality } + lead) / (print.count + 1)
    }

    func reduceToFit(recent: [PressBeat]) -> PressLineup {
        var draft = lineup
        for pitch in draft.pitches where !draft.locked.contains(pitch.beat) {
            let current = Self(draft, brief: brief, load: load, recent: recent)
            guard current.proofs.contains(where: { $0.id == pitch.beat && $0.hold != nil }) else { continue }
            if let option = current.bestSubstitute(for: pitch, recent: recent) {
                draft.revise(option)
            } else {
                draft.drop(pitch.beat)
            }
        }
        return draft
    }

    func bestSubstitute(for pitch: PressPitch, recent: [PressBeat]) -> PressPitch? {
        var best: (PressPitch, Int)?
        for writer in PressWriter.allCases {
            for length in PressLength.allCases where length.units <= pitch.length.units {
                var alternative = lineup
                var edited = pitch.replacing(writer, format: length)
                if length == .brief { edited.photo = false }
                alternative.revise(edited)
                let trial = Self(alternative, brief: brief, load: load, recent: recent)
                guard let proof = trial.proofs.first(where: { $0.id == pitch.id }), proof.hold == nil else { continue }
                if best == nil || proof.quality > (best?.1 ?? 0) { best = (edited, proof.quality) }
            }
        }
        return best?.0
    }
}

