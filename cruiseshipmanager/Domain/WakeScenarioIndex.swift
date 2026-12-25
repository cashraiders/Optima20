import Foundation

/// Local authored content. The quoted response is captured on the voyage when the watch opens.
enum WakeScenarioIndex {
    enum Strategy: String { case sequence, redeploy, reinforce }

    struct Choice {
        let strategy: Strategy
        let reserve: Int
        let effort: Int
        let goodwill: Int
        let title: String
        let detail: String
        let report: String
    }

    struct Card {
        let id: String
        let title: String
        let department: WakeDepartment
        let report: String
        let choices: [Choice]

        func build(_ voyage: WakeVoyage) -> WakeIncident {
            let quotes = choices.map { choice in
                let estimate = WakeServiceEstimate.plan(aboard: voyage, station: department,
                                                        reserve: choice.reserve, effort: choice.effort, goodwill: choice.goodwill)
                return WakeResponse(id: id + "." + choice.strategy.rawValue, title: choice.title, detail: choice.detail,
                                    cost: estimate.cost, moodDelta: estimate.mood, report: choice.report)
            }
            return WakeIncident(id: id, title: title, detail: voyage.watchContext(at: department, report: report),
                                department: department, options: quotes)
        }
    }

    static let cards = WakeCabinsBriefs.cards + WakeDiningBriefs.cards + WakePoolsBriefs.cards
        + WakeEntertainmentBriefs.cards + WakeCrewBriefs.cards

    static func openingAlert(for voyage: WakeVoyage) -> WakeIncident {
        WakeCabinsBriefs.cards[0].build(voyage)
    }

    /// The persisted voyage seed and watch number define the random sample; service coverage weights the unused deck.
    static func draw(for voyage: WakeVoyage) -> WakeIncident {
        let deck = cards.filter { !voyage.presentedIncidents.contains($0.id) }
        let candidates = deck.isEmpty ? cards : deck
        let weights = WakeDepartment.allCases.reduce(into: [WakeDepartment: Int]()) { result, station in
            result[station] = 1 + Int(((1 - voyage.coverage(for: station)) * 4).rounded())
        }
        let total = candidates.reduce(0) { $0 + (weights[$1.department] ?? 1) }
        var state = voyage.replaySeed &+ UInt64(voyage.day) &* 0x9E3779B97F4A7C15
        state = (state ^ (state >> 30)) &* 0xBF58476D1CE4E5B9
        state = (state ^ (state >> 27)) &* 0x94D049BB133111EB
        var ticket = Int((state ^ (state >> 31)) % UInt64(total))
        for card in candidates {
            ticket -= weights[card.department] ?? 1
            if ticket < 0 { return card.build(voyage) }
        }
        return candidates[0].build(voyage)
    }
}
