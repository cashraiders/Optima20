import Foundation

enum PlantWaterPolicy: String, Codable, CaseIterable, Identifiable {
    case standard = "Regular service", prudent = "Conserve", strict = "Limit amenities"
    var id: Self { self }
}

struct PlantWater: Codable, Equatable {
    static let capacity = 620
    var fresh = 340
    var recovered = 46
    var production = 140
    var landingOrder = 60
    var reuseLaundry = true
    var targetReserve = 25
    var policy = PlantWaterPolicy.standard
    var membraneScale = 12
    var flush = false

    func validate() throws {
        guard (0...Self.capacity).contains(fresh), (0...140).contains(recovered), (0...240).contains(production),
              production.isMultiple(of: 20), (0...160).contains(landingOrder), landingOrder.isMultiple(of: 20),
              (10...60).contains(targetReserve), targetReserve.isMultiple(of: 5),
              (0...65).contains(membraneScale) else { throw WakeArchiveFault.invalid }
    }

    func guestDemand(_ conditions: PlantConditions) -> Int {
        let perGuest: Double
        switch policy { case .standard: perGuest = 0.16; case .prudent: perGuest = 0.14; case .strict: perGuest = 0.12 }
        return Int(ceil(Double(conditions.guests) * perGuest * (conditions.portCall ? 0.88 : 1)))
    }

    func laundryDemand(_ conditions: PlantConditions) -> Int {
        18 + conditions.serviceCrew / 2 + (conditions.portCall ? 12 : 0)
    }

    func amenityDemand(_ conditions: PlantConditions) -> Int {
        switch policy {
        case .strict: 0
        case .prudent: conditions.portCall ? 10 : 18
        case .standard: conditions.portCall ? 20 : 32
        }
    }

    func requestedKW(_ conditions: PlantConditions) -> Int {
        guard !flush && production > 0 else { return 0 }
        let coldLift = max(0, (18 - conditions.sea) * 0.015)
        return Int(ceil(Double(production) * (0.32 + coldLift) * (1 + Double(membraneScale) / 120)))
    }

    func attainableYield(electricFraction: Double, performance: Double) -> Int {
        guard !flush else { return 0 }
        return Int(Double(production) * electricFraction * performance * (1 - Double(membraneScale) / 180))
    }

    func reserveFloor() -> Int { Self.capacity * targetReserve / 100 }

    func setpointForBalance(_ conditions: PlantConditions, effectiveness: Double) -> Int {
        let draw = guestDemand(conditions) + laundryDemand(conditions) + amenityDemand(conditions)
        let recoveredUse = reuseLaundry ? min(recovered, laundryDemand(conditions)) : 0
        let mustMake = max(0, reserveFloor() + draw - recoveredUse - fresh - (conditions.alongside ? landingOrder : 0))
        guard effectiveness > 0 else { return 0 }
        return min(240, Int(ceil(Double(mustMake) / effectiveness / 20)) * 20)
    }

    func balance(_ context: PlantConditions, electricFraction: Double, performance: Double) -> PlantWaterReport {
        let delivery = context.alongside ? min(landingOrder, Self.capacity - fresh) : 0
        let generated = attainableYield(electricFraction: electricFraction, performance: performance)
        let laundry = laundryDemand(context)
        let recycled = reuseLaundry ? min(laundry, recovered) : 0
        let sanitation = flush ? 10 : 0
        let capacity = fresh + delivery + generated
        let guest = guestDemand(context)
        let guestDraw = min(capacity, guest)
        let flushDraw = capacity - guestDraw >= sanitation ? sanitation : 0
        let essential = guestDraw + flushDraw
        let linen = min(laundry - recycled, capacity - essential)
        let amenities = min(amenityDemand(context), capacity - essential - linen)
        let consumed = essential + linen + amenities
        let closing = min(Self.capacity, capacity - consumed)
        let newlyRecovered = min(140 - recovered + recycled, (guestDraw + linen) / 3)
        return PlantWaterReport(landed: delivery, made: generated, consumed: consumed, recycled: recycled,
                                discarded: max(0, capacity - consumed - Self.capacity), closingFresh: closing,
                                closingRecovered: recovered - recycled + newlyRecovered,
                                unmetGuest: guest - guestDraw, unmetLaundry: laundry - recycled - linen,
                                unmetAmenities: amenityDemand(context) - amenities, belowReserve: closing < reserveFloor(),
                                flushCompleted: flush && flushDraw == sanitation)
    }

    mutating func record(_ report: PlantWaterReport, conditions: PlantConditions) {
        fresh = report.closingFresh
        recovered = report.closingRecovered
        if report.flushCompleted { membraneScale = max(0, membraneScale - 25); flush = false }
        else { membraneScale = min(65, membraneScale + report.made / 65) }
        if conditions.alongside { landingOrder = 0 }
    }
}

struct PlantWaterReport {
    let landed: Int, made: Int, consumed: Int, recycled: Int, discarded: Int
    let closingFresh: Int, closingRecovered: Int
    let unmetGuest: Int, unmetLaundry: Int, unmetAmenities: Int
    let belowReserve: Bool, flushCompleted: Bool

    func serviceEffect(policy: PlantWaterPolicy) -> Int {
        if unmetGuest > 0 { return -2 }
        if unmetLaundry > 5 || unmetAmenities > 15 || policy == .strict { return -1 }
        return 0
    }

    func landingCost(_ conditions: PlantConditions) -> Int {
        Int((Double(landed) * conditions.portQuote(base: 0.12, channel: 10)).rounded())
    }

    func autonomy(nextDemand: Int) -> Double { Double(closingFresh) / Double(max(1, nextDemand)) }
}
