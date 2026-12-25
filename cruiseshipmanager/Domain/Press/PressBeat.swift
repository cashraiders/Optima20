import Foundation

/// The newspaper draws its facts from the open watch. Only printed text is stored in the back issues.
enum PressBeat: String, CaseIterable, Codable, Identifiable {
    case port = "Port guide", forecast = "Weather", table = "Chef’s table", backstage = "Backstage"
    case sport = "Deck life", science = "Marine notes", people = "Meet the crew", travel = "Passage"
    var id: Self { self }

    var symbol: String {
        switch self {
        case .port: "ferry"
        case .forecast: "cloud.sun"
        case .table: "fork.knife"
        case .backstage: "theatermasks"
        case .sport: "figure.pool.swim"
        case .science: "binoculars"
        case .people: "person.2"
        case .travel: "map"
        }
    }

    func relatedOffice() -> ShipOffice {
        switch self {
        case .port: .shore
        case .forecast: .eco
        case .table: .galley
        case .backstage: .stage
        case .sport: .club
        case .science: .survey
        case .people: .roster
        case .travel: .plant
        }
    }

    func isCovered(_ voyage: WakeVoyage) -> Bool {
        switch self {
        case .port: voyage.shore != nil && voyage.isPortCall(day: voyage.day)
        case .forecast: voyage.eco != nil
        case .table: voyage.galley != nil
        case .backstage: voyage.stage != nil
        case .sport: voyage.club != nil
        case .science: voyage.survey != nil
        case .people: voyage.roster != nil
        case .travel: voyage.plant != nil
        }
    }

    func interviewHours(_ context: PressBrief) -> Int {
        let baseline = switch self {
        case .forecast, .travel: 1
        case .sport, .people, .table: 2
        case .backstage, .science: 3
        case .port: context.call.alongside ? 3 : 1
        }
        return max(1, baseline - (context.sources.contains(self) ? 1 : 0))
    }

    func newsValue(_ brief: PressBrief) -> Int {
        let air = brief.call.weather
        let value: Int
        switch self {
        case .forecast: value = 45 + min(35, air.rain / 2 + max(0, air.wind - 16))
        case .port: value = brief.call.alongside ? 85 : 35
        case .sport: value = air.walkComfort(shaded: false) - (brief.call.alongside ? 22 : 0)
        case .science: value = 40 + air.visibility * 2
        case .backstage: value = brief.call.alongside ? 50 : 74
        case .table: value = 50 + brief.dining * 3
        case .travel: value = brief.day == brief.call.last ? 95 : 48 + brief.call.lane / 12
        case .people: value = 32 + brief.working * 3 / 2
        }
        return min(100, max(10, value + (brief.sources.contains(self) ? 12 : 0)))
    }

    func headline(_ brief: PressBrief) -> String {
        switch self {
        case .port: brief.call.alongside ? "A day in \(brief.call.portName())" : "Beyond the horizon · \(brief.nextLandfall())"
        case .forecast: brief.call.weather.outlook() + " on deck"
        case .table: "Behind the breakfast rush"
        case .backstage: brief.sources.contains(.backstage) ? "Inside the company" : "Meet today’s entertainment team"
        case .sport: brief.call.weather.rain > 45 ? "A wet day on the pool deck" : "A lap before lunch"
        case .science: "Field notes from the \(brief.call.route.region)"
        case .people: "The people behind this sailing"
        case .travel: brief.day == brief.call.last ? "Welcome to \(brief.call.route.destination)" : "Our route to \(brief.call.route.destination)"
        }
    }

    func copy(_ brief: PressBrief) -> String {
        let air = brief.call.weather
        switch self {
        case .port:
            if brief.call.alongside {
                return "\(brief.call.portName()) is our port today. \(brief.landingText())"
            }
            return "A full day at sea leaves the ship to explore. \(brief.nextLandfall()) is next on the route."
        case .forecast:
            return "\(air.warmth)°C with wind at \(air.wind) knots. \(air.rain >= 40 ? "Sheltered decks are popular today." : "An open deck gives a clear view of the coastline.")"
        case .table:
            return "\(brief.dining) of today’s crew are assigned to dining. \(brief.breakfastText())"
        case .backstage:
            return "There are \(brief.actors) entertainment assignments today. \(brief.sources.contains(.backstage) ? "The company is working to a posted production order." : "Our hosts cover the onboard programme.")"
        case .sport:
            return "The deck team has \(brief.pool) pool assignments. \(air.wind > 18 ? "The wind has picked up on the upper deck." : "The breeze is light across the upper deck.")"
        case .science:
            return "Visibility stands at \(air.visibility) miles. \(brief.sources.contains(.science) ? "The discovery lab has filed its field plan." : "Our log records a swell of \(air.swell) decimetres.")"
        case .people:
            return "\(brief.working) of 28 crew have assignments today. \(brief.reliefText())"
        case .travel:
            return "\(brief.call.route.origin) to \(brief.call.route.destination), day \(brief.day) of \(brief.call.last). The last leg spans \(brief.call.lane) nautical miles."
        }
    }
}

struct PressBrief {
    let day: Int
    let call: PortAlmanac
    let sources: Set<PressBeat>
    let working, dining, actors, pool, cabin, mood: Int
    let plannedTours: Int?
    let tomorrow: String

    init(_ voyage: WakeVoyage) {
        day = voyage.day
        call = PortAlmanac(voyage, delay: 0)
        sources = Set(PressBeat.allCases.filter { $0.isCovered(voyage) })
        working = voyage.allocatedCrew
        dining = voyage.allocation(for: .dining).crew
        actors = voyage.allocation(for: .entertainment).crew
        pool = voyage.allocation(for: .pools).crew
        cabin = voyage.allocation(for: .cabins).crew
        mood = voyage.mood
        plannedTours = voyage.shore?.manifest.orders.count
        let next = (voyage.day...voyage.days).first { $0 > voyage.day && voyage.isPortCall(day: $0) }
        tomorrow = next.map { PortAlmanac(voyage, delay: 0, offset: $0 - voyage.day).portName() } ?? voyage.route.destination
    }

    func nextLandfall() -> String {
        day == call.last ? call.route.destination : tomorrow
    }

    func landingText() -> String {
        if let plannedTours { return "The shore desk has \(plannedTours) excursion orders on file." }
        return day == call.last ? "This is the final stop of our voyage." : "Our next stop is \(nextLandfall())."
    }

    func reliefText() -> String {
        let free = 28 - working
        return free == 0 ? "Every post is in use." : "Up to \(free) people remain available for relief."
    }

    func breakfastText() -> String {
        if sources.contains(.table) { return "The galley is preparing today’s menu under a posted kitchen plan." }
        return dining >= 7 ? "A full breakfast shift is posted." : "A smaller team is covering this morning’s tables."
    }

    func rankedIdeas(recent: [PressBeat]) -> [PressBeat] {
        let scores = PressBeat.allCases.map { ($0, $0.newsValue(self) - (recent.contains($0) ? 18 : 0)) }
        return scores.sorted { $0.1 > $1.1 }.map(\.0)
    }
}

