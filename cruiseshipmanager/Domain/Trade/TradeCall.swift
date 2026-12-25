import Foundation

/// A pier can serve both traders. Deliveries use the same tide and last boarding as Shore desk.
/// The shipper's separate terminal handles the final discharge even when tenders run.
struct TradeCall {
    let day: Int
    let last: Int
    let place: String
    let port: Bool
    let berth: DockChoice
    let air: HarborAir
    let start: Int
    let end: Int
    let hands: Int

    init(_ voyage: WakeVoyage) {
        let almanac = PortAlmanac(voyage, delay: voyage.shore?.delay ?? 0)
        let plan = voyage.shore?.approach ?? PortApproach()
        day = voyage.day
        last = voyage.days
        place = almanac.portName()
        port = almanac.alongside
        berth = plan.berth
        air = almanac.weather
        start = port ? almanac.openTime(plan) : 0
        end = port ? almanac.lastBoarding(plan) : 0
        hands = almanac.staff
    }

    var minutes: Int { max(0, end - start) }
    var pier: Bool { port && berth != .launch && minutes > 0 }

    func restrictions() -> String? {
        if !port { return "At sea. Orders wait for a port." }
        if berth == .launch { return "Tender selected. Use Shore desk to arrange a pier." }
        if minutes == 0 { return "Missed the landing window. Review the approach in Shore desk." }
        if minutes < 80 { return "Short access window. Prioritize urgent work." }
        return nil
    }

    func advance(_ voyage: WakeVoyage) -> WakeVoyage {
        var next = voyage
        if let shore = voyage.shore { next.shore?.delay = shore.simulate(voyage).spillover() }
        if day < voyage.days { next.openNextWatch() }
        return next
    }

    static func calendar(_ voyage: WakeVoyage) -> [Self] {
        var next = voyage
        return (voyage.day...voyage.days).map { _ in
            let call = Self(next)
            next = call.advance(next)
            return call
        }
    }

    static func place(_ day: Int, on voyage: WakeVoyage) -> String {
        var atPort = voyage
        atPort.day = day
        atPort.plant = nil
        return PortAlmanac(atPort, delay: 0).portName()
    }
}
