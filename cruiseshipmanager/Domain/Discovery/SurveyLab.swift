import Foundation

enum SurveyQueue: String, Codable, CaseIterable {
    case oldest = "Oldest", best = "Quality", shortest = "Shortest", variety = "New species"

    func before(_ a: SurveyFind, _ b: SurveyFind, day: Int, published: Set<SurveyKind>) -> Bool {
        switch self {
        case .oldest: return a.id < b.id
        case .best: return a.merit(on: day) > b.merit(on: day)
        case .shortest: return a.method.reviewTime(quality: a.quality) < b.method.reviewTime(quality: b.quality)
        case .variety:
            if published.contains(a.kind) != published.contains(b.kind) { return !published.contains(a.kind) }
            return a.merit(on: day) > b.merit(on: day)
        }
    }
}

struct SurveyBench: Codable, Equatable {
    var queue = SurveyQueue.variety
    var extra = 1
    var peerReview = false
    var cutoff = 60
    var expedite: Int?

    func verify() throws {
        guard (0...3).contains(extra), (35...90).contains(cutoff), cutoff.isMultiple(of: 5)
        else { throw WakeArchiveFault.invalid }
    }

    func minutes(_ field: SurveyField) -> Int {
        40 + field.guides * 5 + extra * 30
    }

    func price() -> Int {
        6 * extra + (peerReview ? 8 : 0)
    }

    func duration(_ item: SurveyFind) -> Int {
        item.method.reviewTime(quality: item.quality) + (peerReview ? 12 : 0)
    }

    func assess(_ item: SurveyFind, day: Int) -> Int {
        min(100, item.merit(on: day) + (peerReview ? 9 : 0))
    }

    func ordered(_ finds: [SurveyFind], day: Int, known: Set<SurveyKind>) -> [SurveyFind] {
        finds.sorted { a,b in
            if a.id == expedite || b.id == expedite { return a.id == expedite && b.id != expedite }
            return queue.before(a, b, day: day, published: known)
        }
    }

    func clearance(_ items: [SurveyFind], field: SurveyField) -> Int? {
        let needed = items.filter { !$0.expired(on: field.day) }.reduce(0) { $0 + duration($1) }
        return (0...3).first { minutes(field) + ($0 - extra) * 30 >= needed }
    }

    func review(_ items: [SurveyFind], field: SurveyField, known: Set<SurveyKind>) -> SurveyReview {
        var result = SurveyReview()
        for sample in ordered(items, day: field.day, known: known) {
            if sample.expired(on: field.day) { result.expired.append(sample); continue }
            let cost = duration(sample)
            guard result.spent + cost <= minutes(field) else { result.waiting.append(sample); continue }
            result.spent += cost
            if assess(sample, day: field.day) >= cutoff { result.approved.append(sample) }
            else { result.declined.append(sample) }
        }
        return result
    }
}

struct SurveyReview {
    var spent = 0
    var approved: [SurveyFind] = []
    var declined: [SurveyFind] = []
    var expired: [SurveyFind] = []
    var waiting: [SurveyFind] = []

    func completed() -> [Int] {
        (approved + declined + expired).map(\.id).sorted()
    }

    func atRisk(day: Int) -> [SurveyFind] {
        waiting.filter { $0.expired(on: day + 1) }
    }

    func acceptance() -> Int {
        approved.count * 100 / max(1, approved.count + declined.count)
    }

    func nextPriority(day: Int) -> SurveyFind? {
        let urgent = atRisk(day: day)
        return (urgent.isEmpty ? waiting : urgent).max { $0.merit(on: day) < $1.merit(on: day) }
    }
}

enum SurveyTheme: String, Codable, CaseIterable {
    case local = "Local life", diversity = "Variety", rare = "Rarities", recent = "Fresh discoveries"

    func relevance(_ item: SurveyFind, field: SurveyField, seen: Set<SurveyKind>) -> Int {
        switch self {
        case .local: return item.kind.featured(field.route) ? 58 : 0
        case .diversity: return seen.contains(item.kind) ? 0 : 80
        case .rare: return item.kind.rarity(field) * 13
        case .recent: return max(0, 60 - item.age(on: field.day) * 18)
        }
    }
}

struct SurveyGallery: Codable, Equatable {
    var theme = SurveyTheme.diversity
    var panels = 3
    var tours = 2
    var labels = true
    var pins: [Int] = []

    func verify(available: Set<Int>) throws {
        guard (1...6).contains(panels), (0...4).contains(tours), pins.count <= panels,
              Set(pins).count == pins.count, Set(pins).isSubset(of: available) else { throw WakeArchiveFault.invalid }
    }

    mutating func resize(_ count: Int) {
        panels = min(6, max(1, count))
        pins = Array(pins.prefix(panels))
    }

    mutating func pin(_ find: SurveyFind) {
        if pins.contains(find.id) { pins.removeAll { $0 == find.id } }
        else if pins.count < panels { pins.append(find.id) }
    }

    func weight(_ item: SurveyFind, field: SurveyField, shown: [SurveyFind], repeated: Set<Int>) -> Int {
        let bonus = theme.relevance(item, field: field, seen: Set(shown.map(\.kind)))
        return item.quality + bonus - (repeated.contains(item.id) ? 38 : 0)
    }

    func curate(_ archive: [SurveyFind], field: SurveyField, repeated: Set<Int>) -> [SurveyFind] {
        var chosen = pins.compactMap { id in archive.first { $0.id == id } }
        var rest = archive.filter { !pins.contains($0.id) }
        while chosen.count < panels, !rest.isEmpty {
            guard let next = rest.max(by: {
                weight($0, field: field, shown: chosen, repeated: repeated) < weight($1, field: field, shown: chosen, repeated: repeated)
            }) else { break }
            chosen.append(next)
            rest.removeAll { $0.id == next.id }
        }
        return chosen
    }

    func visitors(_ pieces: [SurveyFind], field: SurveyField) -> Int {
        guard !pieces.isEmpty else { return 0 }
        let diversity = Set(pieces.map(\.kind)).count
        let capacity = tours * (8 + min(6, field.guides) * 2)
        let attraction = pieces.count * 4 + diversity * 8 + (field.atSea ? 16 : 5) + (labels ? 6 : 0)
        return min(capacity, attraction)
    }

    func quote(_ pieces: [SurveyFind]) -> Int {
        guard !pieces.isEmpty else { return 0 }
        return pieces.count * (labels ? 3 : 1) + tours * 5
    }

    func quality(_ pieces: [SurveyFind], repeated: Set<Int>) -> Int {
        guard !pieces.isEmpty else { return 0 }
        let total = pieces.reduce(0) { $0 + $1.quality - (repeated.contains($1.id) ? 16 : 0) }
        return min(100, max(0, total / pieces.count + (labels ? 8 : 0)))
    }

    func efficientTours(_ pieces: [SurveyFind], field: SurveyField) -> Int {
        var plan = self
        plan.tours = 4
        let full = plan.visitors(pieces, field: field)
        for count in 0...4 {
            plan.tours = count
            if plan.visitors(pieces, field: field) == full { return count }
        }
        return 4
    }
}

struct SurveyAtlas {
    let findings: [SurveyFind]
    let route: WakeRoute

    func select(_ kind: SurveyKind?, method: SurveyMethod?, query: String) -> [SurveyFind] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return findings.filter { item in
            (kind == nil || kind == item.kind) && (method == nil || method == item.method) &&
                (term.isEmpty || item.label(route).localizedCaseInsensitiveContains(term))
        }
    }

    func best(_ kind: SurveyKind) -> SurveyFind? {
        findings.filter { $0.kind == kind }.max { $0.quality < $1.quality }
    }

    func days(_ kind: SurveyKind) -> [Int] {
        Set(findings.filter { $0.kind == kind }.map(\.day)).sorted()
    }

    func total(_ kind: SurveyKind) -> Int {
        findings.reduce(0) { $0 + ($1.kind == kind ? $1.count : 0) }
    }

    func richness() -> Int {
        Set(findings.map(\.kind)).count
    }

    func missing() -> [SurveyKind] {
        let seen = Set(findings.map(\.kind))
        return SurveyKind.allCases.filter { !seen.contains($0) }
    }

    func dominant() -> SurveyKind? {
        guard !findings.isEmpty else { return nil }
        return SurveyKind.allCases.max { total($0) < total($1) }
    }

    func paired() -> [SurveyKind] {
        SurveyKind.allCases.filter { key in Set(findings.filter { $0.kind == key }.map(\.method)).count > 1 }
    }

    func diversityIndex() -> Int {
        let groups = SurveyKind.allCases.map { total($0) }
        let n = groups.reduce(0, +)
        guard n > 1 else { return 0 }
        let matched = groups.reduce(0) { $0 + $1 * ($1 - 1) }
        return 100 - 100 * matched / (n * (n - 1))
    }

    func routeHighlights() -> [SurveyKind] {
        SurveyKind.allCases.filter { $0.featured(route) && best($0) != nil }
    }

    func export() -> String {
        let title = [route.title + " · simulated field notes", "\(richness()) groups · \(findings.count) records"]
        let rows = findings.sorted { $0.id < $1.id }.map { "\($0.label(route)) · \($0.method.rawValue) · \($0.count) sightings · \($0.quality)/100" }
        return (title + rows).joined(separator: "\n")
    }
}
