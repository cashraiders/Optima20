import Foundation

/// All times, tides, delays and distances are simulated. No live navigation data is used.
struct HarborAir: Equatable {
    let wind: Int
    let rain: Int
    let warmth: Int
    let swell: Int
    let visibility: Int
    let tidePeak: Int

    static func sample(_ voyage: WakeVoyage, day: Int) -> Self {
        var stream = voyage.replaySeed &+ UInt64(day) &* 0x9E3779B97F4A7C15
        func draw(_ count: Int) -> Int {
            stream = stream &* 6364136223846793005 &+ 1442695040888963407
            return Int((stream >> 32) % UInt64(count))
        }
        let north = voyage.route == .nordic
        let breeze = draw(22) + (north ? 7 : 3)
        let rain = max(0, draw(135) - (north ? 35 : 52))
        return Self(wind: breeze, rain: rain, warmth: (north ? 10 : 21) + draw(11) - rain / 25,
                    swell: 2 + breeze / 2 + draw(8), visibility: max(2, 17 - rain / 10 - draw(6)),
                    tidePeak: 380 + draw(400))
    }

    func tideLevel(at minute: Int) -> Int {
        let phase = Double(minute - tidePeak) * 2 * Double.pi / 745
        return Int((160 + 95 * cos(phase)).rounded())
    }

    func nextAccess(from start: Int, minimum: Int) -> Int? {
        guard start < 1_440 else { return nil }
        return stride(from: start, to: 1_440, by: 5).first { tideLevel(at: $0) >= minimum }
    }

    func waveDelay(crossing: Int) -> Int {
        let exposure = max(0, swell - 9) * crossing / 20
        return exposure + max(0, 7 - visibility) * 2
    }

    func outlook() -> String {
        switch (rain, wind, warmth) {
        case (70..., _, _): "Heavy showers"
        case (_, 22..., _): "Strong breeze"
        case (_, _, 29...): "Bright and hot"
        case (36..., _, _): "Scattered showers"
        case (_, _, ..<15): "Cool air"
        default: "Fair skies"
        }
    }

    func walkComfort(shaded: Bool) -> Int {
        let heat = max(0, warmth - 25) * (shaded ? 1 : 4)
        return max(30, 100 - heat - rain / 3 - max(0, wind - 10) - max(0, 15 - warmth))
    }
}

enum SeaPace: String, Codable, CaseIterable {
    case easy = "Economy", normal = "Cruise", recover = "Catch up"
    var knots: Int { switch self { case .easy: 15; case .normal: 18; case .recover: 21 } }
}

enum DockChoice: String, Codable, CaseIterable {
    case quay = "Pier", launch = "Tender", express = "Priority pier"
}

struct PortApproach: Equatable, Codable {
    var pace: SeaPace = .normal
    var berth: DockChoice = .quay
    var boats = 2
    var gateTeams = 2
    var returnBuffer = 45
    var extend = 0

    func check() throws {
        guard (1...3).contains(boats), (1...4).contains(gateTeams),
              (15...105).contains(returnBuffer), returnBuffer.isMultiple(of: 15),
              (0...60).contains(extend), extend.isMultiple(of: 15)
        else { throw WakeArchiveFault.invalid }
    }
}

struct PortAlmanac {
    let route: WakeRoute
    let day: Int
    let last: Int
    let weather: HarborAir
    let lane: Int
    let congestion: Int
    let recovery: Int
    let staff: Int
    let mood: Int
    let alongside: Bool
    let portIndex: Int
    let propulsionLimit: Int
    let lostMiles: Int

    static func scheduledMiles(_ voyage: WakeVoyage, day: Int) -> Int {
        let part = (voyage.replaySeed >> (day % 12)) % 101
        return 144 + Int(part) / 2 + (day * 17) % 27
    }

    init(_ voyage: WakeVoyage, delay: Int, offset: Int = 0) {
        route = voyage.route
        day = min(voyage.days, voyage.day + offset)
        last = voyage.days
        weather = HarborAir.sample(voyage, day: day)
        let part = (voyage.replaySeed >> (day % 12)) % 101
        lane = Self.scheduledMiles(voyage, day: day)
        alongside = voyage.isPortCall(day: day)
        portIndex = (1..<day).filter { voyage.isPortCall(day: $0) }.count
        propulsionLimit = voyage.plant?.fuel.speed ?? 21
        if alongside, offset == 0, let plant = voyage.plant {
            lostMiles = plant.evaluate(voyage).fuel.passageDelay()
        } else { lostMiles = 0 }
        congestion = (day * 19 + Int(part)) % 85
        recovery = delay
        staff = voyage.allocation(for: .crew).crew
        mood = voyage.mood
    }

    func portName() -> String {
        if !alongside { return "At sea" }
        if day == 1 { return route.origin }
        if day == last { return route.destination }
        let calls: [String]
        switch route {
        case .riviera: calls = ["Roses", "Sète", "Toulon", "Cassis"]
        case .nordic: calls = ["Flåm", "Vik", "Olden", "Geiranger"]
        case .aegean: calls = ["Syros", "Naxos", "Kos", "Symi"]
        case .adriatic: calls = ["Rovinj", "Zadar", "Split", "Korčula"]
        }
        return calls[max(0, portIndex - 1) % calls.count]
    }

    func passageTime(_ pace: SeaPace) -> Int {
        let headwind = max(0, weather.wind - 15) / 3
        let effective = max(7, min(propulsionLimit, pace.knots) - headwind)
        let nominal = (lane * 60 + effective - 1) / effective
        let engineTime = lostMiles > 0 ? 600 + lostMiles * 4 : 0
        return max(nominal, engineTime) + max(0, weather.swell - 12) * 2
    }

    func pilotArrival(_ pace: SeaPace) -> Int {
        // The schedule budgets ten hours under way after the previous evening call.
        let delay = recovery + passageTime(pace) - 600
        return max(390, 480 + delay) + (weather.visibility < 6 ? 20 : 0)
    }

    func dockMinutes(_ berth: DockChoice) -> Int {
        switch berth {
        case .express: 12 + congestion / 5
        case .quay: 22 + congestion
        case .launch: 14 + weather.waveDelay(crossing: 14)
        }
    }

    func openTime(_ plan: PortApproach) -> Int {
        let arrival = pilotArrival(plan.pace)
        let threshold = plan.berth == .launch ? 0 : (plan.berth == .quay ? 114 : 78)
        let access = weather.nextAccess(from: arrival, minimum: threshold) ?? 1_440
        return max(420, access + dockMinutes(plan.berth))
    }

    func lastBoarding(_ plan: PortApproach) -> Int {
        let local = (day == last ? 1_020 : 1_080) - (route == .nordic ? 25 : 0)
        return local + plan.extend - (plan.berth == .launch ? 15 : 0)
    }

    func gateCapacity(_ plan: PortApproach) -> Int {
        let available = min(plan.gateTeams, max(1, staff))
        let perLane = weather.rain >= 70 ? 12 : 15
        return available * perLane
    }

    func crossingTime(_ plan: PortApproach) -> Int {
        if plan.berth != .launch { return plan.berth == .express ? 3 : 6 }
        return 12 + weather.waveDelay(crossing: 12)
    }

    func gateInterval(_ plan: PortApproach) -> Int {
        guard plan.berth == .launch else { return 7 }
        let circuit = 2 * crossingTime(plan) + 10
        return (circuit + plan.boats - 1) / plan.boats
    }

    func openingSeats(_ plan: PortApproach) -> Int {
        if !alongside { return 0 }
        if plan.berth == .launch && weather.swell >= 20 { return 0 }
        return min(gateCapacity(plan), plan.berth == .launch ? 35 : 60)
    }

    func contractCost(_ plan: PortApproach) -> Int {
        guard alongside else { return 0 }
        let mooring: Int
        switch plan.berth {
        case .quay: mooring = 30 + congestion / 6
        case .express: mooring = 65
        case .launch: mooring = plan.boats * 11
        }
        let sailing = max(0, plan.pace.knots - 15) * lane / 38
        return mooring + sailing + 4 * plan.gateTeams + plan.extend / 3
    }

    func advice(for plan: PortApproach) -> String {
        if !alongside { return "No excursions run on a sea day." }
        if openingSeats(plan) == 0 { return "Swell has suspended tenders. Move to a pier to run the tours." }
        if plan.pace.knots > propulsionLimit { return "The engine room limits your requested pace to \(propulsionLimit) kn. Review Fuel & passage before posting." }
        if openTime(plan) + plan.returnBuffer + 120 > lastBoarding(plan) { return "The port window is almost gone. Prioritize a shorter route or earlier entry." }
        if plan.gateTeams > max(1, staff) { return "The ship can staff only \(max(1, staff)) gate teams. Reduce hired lanes or post more crew." }
        if plan.berth != .launch && openTime(plan) - dockMinutes(plan.berth) > pilotArrival(plan.pace) + 20 {
            return "A tidal hold is delaying entry. Compare berth options before releasing bookings."
        }
        return "Allow \(plan.returnBuffer) minutes for delays on the return leg. A late departure affects the next approach."
    }
}
