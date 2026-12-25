import Foundation

/// A fictional itinerary and weather model for a shipboard hotel plant. A watch represents 24 hours.
/// Conditions depend only on passage identity, watch and posted department assignments.
struct PlantConditions {
    let day: Int
    let finalDay: Int
    let portCall: Bool
    let alongside: Bool
    let miles: Int
    let underwayHours: Int
    let air: Double
    let sea: Double
    let headSea: Double
    let guests: Int
    let technicians: Int
    let serviceCrew: Int
    let seed: UInt64

    init(_ voyage: WakeVoyage) {
        day = voyage.day
        finalDay = voyage.days
        seed = voyage.replaySeed
        portCall = voyage.isPortCall(day: voyage.day)
        alongside = portCall && voyage.shore?.approach.berth != .launch
        let weather = HarborAir.sample(voyage, day: voyage.day)
        air = Double(weather.warmth)
        sea = Self.waterTemperature(voyage.route, air: air)
        headSea = 0.9 + Double(weather.swell) * 0.012 + Double(weather.wind) * 0.002
        underwayHours = portCall ? 10 : 18
        miles = portCall ? PortAlmanac.scheduledMiles(voyage, day: voyage.day)
            : 270 + Int(54 * Self.sample(seed: voyage.replaySeed, day: voyage.day, channel: 1))
        // The hotel worksheet covers one of ten equivalent passenger sections.
        guests = HotelManifest().totalGuests(voyage) * 10
        serviceCrew = voyage.allocatedCrew
        technicians = min(3, max(1, voyage.allocation(for: .crew).crew / 2))
    }

    static func sample(seed: UInt64, day: Int, channel: UInt64) -> Double {
        var value = seed &+ UInt64(clamping: day) &* 0x9E3779B97F4A7C15 &+ channel &* 0xD6E8FEB86659FD93
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        return Double((value ^ (value >> 31)) >> 11) / 9_007_199_254_740_992
    }

    private static func waterTemperature(_ route: WakeRoute, air: Double) -> Double {
        let seasonalMean: Double = switch route {
        case .nordic: 9
        case .aegean: 24
        case .adriatic: 21
        case .riviera: 22
        }
        return seasonalMean * 0.86 + air * 0.14
    }

    static func nextPier(after day: Int, voyage: WakeVoyage) -> Int? {
        guard day < voyage.days, voyage.shore?.approach.berth != .launch else { return nil }
        return ((day + 1)...voyage.days).first { voyage.isPortCall(day: $0) }
    }

    func hotelDemand(_ circuit: PlantCircuit) -> Int {
        switch circuit {
        case .essential: 125 + guests / 12
        case .galley: (portCall ? 89 : 112) + guests / 8
        case .amenities: (portCall ? 47 : 100) + serviceCrew * 2
        case .water, .climate: 0
        }
    }

    func vesselSpeed(for distance: Int) -> Double {
        Double(max(0, distance)) / Double(max(1, underwayHours))
    }

    func portQuote(base: Double, channel: UInt64) -> Double {
        base * (0.86 + 0.28 * Self.sample(seed: seed, day: day, channel: channel))
    }
}
