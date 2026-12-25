import Foundation

enum HotelParty: String, CaseIterable, Codable, Identifiable {
    case families = "Family parties"
    case couples = "Couples"
    case explorers = "Port explorers"
    case leisure = "Leisure travelers"
    var id: Self { self }

    var guestsPerCabin: Int {
        switch self { case .families: 3; case .couples, .leisure: 2; case .explorers: 1 }
    }

    var symbol: String {
        switch self {
        case .families: "figure.2.and.child.holdinghands"
        case .couples: "person.2"
        case .explorers: "binoculars"
        case .leisure: "sun.horizon"
        }
    }

    var interest: String {
        switch self {
        case .families: "Earlier activities, adjoining cabins and flexible meal deliveries."
        case .couples: "Evening entertainment, balcony cabins and quieter dining."
        case .explorers: "Early breakfasts, port briefings and timely cabin service."
        case .leisure: "Quiet recreation, pool access and fresh linen."
        }
    }
}

enum HotelCabin: String, CaseIterable, Codable, Identifiable {
    case inside = "Inside", ocean = "Ocean view", balcony = "Balcony"
    var id: Self { self }

    var cleaningMinutes: Int {
        switch self { case .inside: 12; case .ocean: 15; case .balcony: 19 }
    }
    var nextGrade: Self? {
        switch self { case .inside: .ocean; case .ocean: .balcony; case .balcony: nil }
    }
}

enum HotelDeckChoice: String, CaseIterable, Codable, Identifiable {
    case insideFirst = "Inside first", oceanFirst = "Ocean view first", balconyFirst = "Balcony first", pressure = "Longest queue"
    var id: Self { self }
}

enum HotelCleaning: String, CaseIterable, Codable, Identifiable {
    case touchUp = "Express", standard = "Full service", deep = "Deep clean"
    var id: Self { self }

    var linenKits: Int { self == .deep ? 2 : 1 }
    func workMinutes(in grade: HotelCabin) -> Int {
        switch self {
        case .touchUp: max(8, grade.cleaningMinutes - 5)
        case .standard: grade.cleaningMinutes
        case .deep: grade.cleaningMinutes + 9
        }
    }
}

enum HotelSequence {
    /// Each stream is independent of the order in which the operator opens the forecasts.
    static func sample(_ voyage: WakeVoyage, day: Int, stream: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        var state = voyage.replaySeed ^ UInt64(truncatingIfNeeded: day &* 7_919 &+ stream &* 104_729)
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((state >> 29) % UInt64(count))
    }
}

struct HotelManifest: Codable, Equatable {
    /// Only movements are saved. The original, deterministic rooming list is reproducible.
    private(set) var moves: [HotelParty: [HotelCabin: Int]] = [:]

    func originalRooms(_ party: HotelParty, grade: HotelCabin, voyage: WakeVoyage) -> Int {
        let row = HotelParty.allCases.firstIndex(of: party) ?? 0
        let column = HotelCabin.allCases.firstIndex(of: grade) ?? 0
        let base = grade == .inside ? 3 : (grade == .ocean ? 2 : 1)
        return base + HotelSequence.sample(voyage, day: 0, stream: 7 + row * 3 + column, count: 3)
    }

    func assigned(_ party: HotelParty, to grade: HotelCabin, voyage: WakeVoyage) -> Int {
        originalRooms(party, grade: grade, voyage: voyage) + (moves[party]?[grade] ?? 0)
    }

    func occupied(_ grade: HotelCabin, voyage: WakeVoyage) -> Int {
        HotelParty.allCases.reduce(0) { $0 + assigned($1, to: grade, voyage: voyage) }
    }

    func berths(_ grade: HotelCabin, voyage: WakeVoyage) -> Int {
        let spare = grade == .balcony ? 2 : 3
        return HotelParty.allCases.reduce(spare) { $0 + originalRooms($1, grade: grade, voyage: voyage) }
    }

    func passengers(in party: HotelParty, voyage: WakeVoyage) -> Int {
        HotelCabin.allCases.reduce(0) { $0 + originalRooms(party, grade: $1, voyage: voyage) } * party.guestsPerCabin
    }

    func totalGuests(_ voyage: WakeVoyage) -> Int {
        HotelParty.allCases.reduce(0) { $0 + passengers(in: $1, voyage: voyage) }
    }

    func partyDescription(_ party: HotelParty, voyage: WakeVoyage) -> String {
        let grades = HotelCabin.allCases.map { "\(assigned(party, to: $0, voyage: voyage)) \($0.rawValue.lowercased())" }
        return grades.joined(separator: " · ")
    }

    func spareRooms(_ grade: HotelCabin, voyage: WakeVoyage) -> Int {
        berths(grade, voyage: voyage) - occupied(grade, voyage: voyage)
    }

    func upgradedRooms(_ party: HotelParty) -> Int {
        (moves[party] ?? [:]).values.reduce(0) { $0 + max(0, $1) }
    }

    /// The caller checks clean-room availability before a guest is moved.
    mutating func moveUp(_ party: HotelParty, from grade: HotelCabin, voyage: WakeVoyage) -> Bool {
        guard let next = grade.nextGrade, assigned(party, to: grade, voyage: voyage) > 0,
              spareRooms(next, voyage: voyage) > 0 else { return false }
        moves[party, default: [:]][grade, default: 0] -= 1
        moves[party, default: [:]][next, default: 0] += 1
        return true
    }

    func checkRoomingList(_ voyage: WakeVoyage) throws {
        for (party, row) in moves {
            guard row.values.allSatisfy({ (-24...24).contains($0) }),
                  row.values.reduce(0, +) == 0,
                  (row[.inside] ?? 0) <= 0, (row[.balcony] ?? 0) >= 0 else { throw WakeArchiveFault.invalid }
            for grade in HotelCabin.allCases where assigned(party, to: grade, voyage: voyage) < 0 {
                throw WakeArchiveFault.invalid
            }
        }
        guard HotelCabin.allCases.allSatisfy({ spareRooms($0, voyage: voyage) >= 0 }) else {
            throw WakeArchiveFault.invalid
        }
    }
}
