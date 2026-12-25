import Foundation

/// A fictional observation deck. Frequencies, scores and simulated specimens are game data.
enum SurveyKind: String, Codable, CaseIterable, Identifiable {
    case cetacean = "Cetaceans", seabird = "Seabirds", shoal = "Shoals"
    case drifting = "Drifters", flora = "Marine plants", micro = "Micrographs"
    var id: Self { self }

    func species(on route: WakeRoute) -> String {
        switch self {
        case .cetacean: return route == .nordic ? "Harbor porpoise" : "Striped dolphin"
        case .seabird: return route == .nordic ? "Atlantic puffin" : (route == .adriatic ? "Yellow-legged gull" : "Scopoli’s shearwater")
        case .shoal: return route == .nordic ? "Atlantic herring" : (route == .aegean ? "European anchovy" : "European sardine")
        case .drifting: return route == .nordic ? "Lion’s mane jelly" : "Moon jelly"
        case .flora: return route == .nordic ? "Sugar kelp" : "Neptune grass"
        case .micro: return route == .riviera ? "Chain diatom" : "Plankton bloom"
        }
    }

    func habitat(_ field: SurveyField) -> Int {
        switch self {
        case .cetacean: return field.atSea ? 76 : 43
        case .seabird: return field.air.wind > 25 ? 54 : 86
        case .shoal: return field.atSea ? 74 : 62
        case .drifting: return field.air.warmth >= 22 ? 83 : 53
        case .flora: return field.atSea ? 23 : 88
        case .micro: return field.air.rain >= 44 ? 80 : 67
        }
    }

    func rhythm(_ watch: SurveySlot) -> Int {
        switch self {
        case .seabird, .flora: return watch == .noon ? 10 : 0
        case .micro, .drifting: return watch == .dusk ? 17 : -2
        case .cetacean, .shoal: return watch == .dawn ? 18 : -4
        }
    }

    func featured(_ route: WakeRoute) -> Bool {
        switch route {
        case .nordic: self == .cetacean || self == .seabird
        case .riviera: self == .flora || self == .micro
        case .adriatic: self == .seabird || self == .shoal
        case .aegean: self == .drifting || self == .shoal
        }
    }

    func rarity(_ field: SurveyField) -> Int {
        let baseline = habitat(field)
        return max(1, (100 - baseline + 10) / 15)
    }

    func preferred(_ slot: SurveySlot) -> SurveyMethod {
        switch self {
        case .cetacean, .shoal: slot == .dusk ? .acoustic : .camera
        case .seabird: .camera
        case .drifting, .flora: .scope
        case .micro: .slide
        }
    }

    func guidance(_ route: WakeRoute) -> String {
        let prefix = featured(route) ? "Route highlight. " : ""
        switch self {
        case .cetacean: return prefix + "Watch open water at dawn or listen at dusk."
        case .seabird: return prefix + "Use a long lens when the sun is high."
        case .shoal: return prefix + "Look for surface movement at dawn and compare evening sound."
        case .drifting: return prefix + "Scan warm water near sunset with the underwater scope."
        case .flora: return prefix + "Inspect the shallow shelf on a port day."
        case .micro: return prefix + "Try the deck microscope after rain."
        }
    }
}

enum SurveySlot: String, CaseIterable, Codable, Identifiable {
    case dawn = "Dawn", noon = "Noon", dusk = "Dusk"
    var id: Self { self }
    var number: Int { self == .dawn ? 0 : (self == .noon ? 1 : 2) }

    func ticket(day: Int) -> Int { (day - 1) * 3 + number + 1 }

    func demand(_ field: SurveyField) -> Int {
        let base = self == .dawn ? 16 : (self == .noon ? 32 : 26)
        let reduced = !field.atSea && self == .noon ? 12 : 0
        return max(4, base - reduced + (field.mood - 70) / 7)
    }

    func light(_ field: SurveyField) -> Int {
        let sun = self == .noon ? 98 : (field.route == .nordic ? 82 : 68)
        return max(15, sun - field.air.rain / 3)
    }
}

enum SurveyMethod: String, CaseIterable, Codable, Identifiable {
    case camera = "Long lens", scope = "Underwater scope", acoustic = "Listening deck", slide = "Microscope"
    var id: Self { self }

    func candidates() -> [SurveyKind] {
        switch self {
        case .camera: [.cetacean, .seabird, .shoal, .drifting]
        case .scope: [.drifting, .flora, .shoal]
        case .acoustic: [.shoal, .cetacean]
        case .slide: [.micro]
        }
    }

    func interference(_ field: SurveyField, slot: SurveySlot) -> Int {
        switch self {
        case .camera: return max(0, 15 - field.air.visibility) + (100 - slot.light(field)) / 3
        case .scope: return max(0, field.air.swell - 6) * 2 + field.air.rain / 6
        case .acoustic: return max(0, field.speed - 12) * 2 + field.air.wind / 3
        case .slide: return max(0, 80 - field.power) / 2
        }
    }

    func limit(_ field: SurveyField) -> String? {
        switch self {
        case .scope where field.air.swell >= 18: return "High swell"
        case .camera where field.air.visibility < 5: return "Low visibility"
        case .acoustic where field.air.wind > 26: return "Wind interference"
        case .slide where field.power < 40: return "Insufficient power"
        default: return nil
        }
    }

    func drain(blocks: Int) -> Int {
        let rate: Int = switch self { case .camera: 3; case .scope: 6; case .acoustic: 4; case .slide: 5 }
        return rate * blocks + 3
    }

    func wear(blocks: Int) -> Int {
        blocks * (self == .scope ? 3 : 2) + (self == .slide ? 2 : 1)
    }

    func reviewTime(quality: Int) -> Int {
        let cost: Int = switch self { case .camera: 16; case .scope: 24; case .acoustic: 29; case .slide: 21 }
        return cost + max(0, 75 - quality) / 3
    }

    func seats(_ field: SurveyField, hosted: Bool) -> Int {
        let room = self == .slide ? 14 : (self == .scope ? 18 : 28)
        return min(room, 4 * (field.guides + (hosted ? 3 : 0)))
    }
}

struct SurveyField {
    let day: Int, route: WakeRoute, seed: UInt64, atSea: Bool, air: HarborAir
    let mood: Int, power: Int, speed: Int, guides: Int, pier: Bool

    init(_ voyage: WakeVoyage) {
        day = voyage.day
        route = voyage.route
        seed = voyage.replaySeed
        atSea = !voyage.isPortCall(day: day)
        pier = !atSea && voyage.shore?.approach.berth != .launch
        air = HarborAir.sample(voyage, day: day)
        mood = voyage.mood
        guides = voyage.allocation(for: .entertainment).crew
        power = voyage.plant.map { Int($0.evaluate(voyage).grid.fraction(.amenities) * 100) } ?? 100
        speed = min(voyage.plant?.fuel.speed ?? 21, voyage.shore?.approach.pace.knots ?? 18)
    }

    func draw(_ kind: SurveyKind, slot: SurveySlot) -> Int {
        let index = SurveyKind.allCases.firstIndex(of: kind) ?? 0
        let key = UInt64(210 + slot.number * 10 + index)
        return Int(100 * PlantConditions.sample(seed: seed, day: day, channel: key))
    }

    func prevalence(_ kind: SurveyKind, slot: SurveySlot) -> Int {
        let prominence = kind.featured(route) ? 5 : 0
        return min(98, kind.habitat(self) + kind.rhythm(slot) + prominence)
    }

    func strongest(_ method: SurveyMethod, slot: SurveySlot) -> SurveyKind? {
        method.candidates().max { prevalence($0, slot: slot) < prevalence($1, slot: slot) }
    }

    func bestSlot(for kind: SurveyKind) -> SurveySlot? {
        SurveySlot.allCases.filter { kind.preferred($0).limit(self) == nil }.max {
            prevalence(kind, slot: $0) - kind.preferred($0).interference(self, slot: $0) <
                prevalence(kind, slot: $1) - kind.preferred($1).interference(self, slot: $1)
        }
    }

    func opportunity(_ kind: SurveyKind) -> String {
        guard let slot = bestSlot(for: kind) else { return "Preferred equipment unavailable." }
        return "\(slot.rawValue) · \(kind.preferred(slot).rawValue) · \(prevalence(kind, slot: slot))% habitat score"
    }
}

struct SurveySession: Equatable, Codable, Identifiable {
    let slot: SurveySlot
    var method: SurveyMethod
    var target: SurveyKind
    var blocks = 3
    var hosted = true
    var id: SurveySlot { slot }

    func valid() -> Bool {
        (0...6).contains(blocks) && method.candidates().contains(target)
    }

    mutating func switchTool(_ tool: SurveyMethod, field: SurveyField) {
        method = tool
        if !method.candidates().contains(target), let focus = field.strongest(method, slot: slot) { target = focus }
    }

    mutating func focus(_ kind: SurveyKind) {
        target = kind
        method = kind.preferred(slot)
        blocks = max(1, blocks)
    }

    func threshold(_ field: SurveyField, condition: Int) -> Int {
        let effort = blocks * 4 + (hosted ? 4 : 0)
        let penalty = method.interference(field, slot: slot) + (100 - condition) / 4
        return min(99, max(1, field.prevalence(target, slot: slot) + effort - penalty))
    }

    func classSize(_ field: SurveyField) -> Int {
        min(slot.demand(field), method.seats(field, hosted: hosted), blocks * 8)
    }

    func fee(attendees: Int) -> Int {
        blocks * 2 + (hosted ? 6 : 0) + (attendees + 7) / 8
    }
}
