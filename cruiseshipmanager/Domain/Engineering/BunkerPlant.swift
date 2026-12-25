import Foundation

enum PlantFuelPriority: String, Codable, Identifiable, CaseIterable {
    case hotel = "Hotel supply", shared = "Balanced", passage = "Passage speed"
    var id: Self { self }
}

struct PlantFuel: Codable, Equatable {
    static let capacity = 96_000
    var litres = 54_000
    var speed = 16
    var reservePercent = 10
    var bunkerOrder = 8_000
    var priority = PlantFuelPriority.shared
    var fouling = 8
    var cleanAtPort = false
    var totalMiles = 0

    func validate() throws {
        guard (0...Self.capacity).contains(litres), (10...22).contains(speed),
              (0...30).contains(reservePercent), reservePercent.isMultiple(of: 5),
              (0...24_000).contains(bunkerOrder), bunkerOrder.isMultiple(of: 2_000),
              (0...40).contains(fouling), (0...7_000).contains(totalMiles) else { throw WakeArchiveFault.invalid }
    }

    func delivery(_ conditions: PlantConditions) -> Int {
        conditions.alongside ? min(Self.capacity - litres, bunkerOrder) : 0
    }

    func protectedFuel() -> Int { Self.capacity * reservePercent / 100 }

    func drawable(_ conditions: PlantConditions) -> Int {
        max(0, litres + delivery(conditions) - protectedFuel())
    }

    func cleanHull(_ context: PlantConditions) -> Int { context.alongside && cleanAtPort ? max(0, fouling - 16) : fouling }

    func cruiseIntensity(at knots: Int, conditions: PlantConditions, drive: Double) -> Double {
        guard drive > 0 else { return 0 }
        let ratio = Double(knots) / 16
        return (12.0 + 13.0 * ratio * ratio) * conditions.headSea * (1 + Double(cleanHull(conditions)) / 100)
            / max(0.55, drive)
    }

    func attainableSpeed(_ drive: Double) -> Double {
        drive <= 0 ? 0 : min(Double(speed), 9 + drive * 13)
    }

    func dispatchFuel(_ context: PlantConditions, drive: Double) -> Int {
        let draw = drawable(context)
        let intended = min(Double(context.miles), attainableSpeed(drive) * Double(context.underwayHours))
        let voyageNeed = Int(ceil(intended * cruiseIntensity(at: speed, conditions: context, drive: drive)))
        switch priority {
        case .hotel: return draw
        case .shared: return draw - min(draw / 2, voyageNeed)
        case .passage: return max(0, draw - voyageNeed)
        }
    }

    func settle(_ context: PlantConditions, drive: Double, generatorUse: Int) -> PlantBunkerReport {
        let price = cruiseIntensity(at: speed, conditions: context, drive: drive)
        let available = max(0, drawable(context) - generatorUse)
        let distance = min(context.miles, Int(attainableSpeed(drive) * Double(context.underwayHours)),
                           price > 0 ? Int(Double(available) / price) : 0)
        let propulsion = min(available, Int(ceil(price * Double(distance))))
        let received = delivery(context)
        return PlantBunkerReport(loaded: received, generatorUse: generatorUse, propulsionUse: propulsion,
                                 miles: distance, plannedMiles: context.miles,
                                 closingFuel: litres + received - propulsion - generatorUse,
                                 charge: Int((Double(received) * context.portQuote(base: 0.0014, channel: 9)).rounded()),
                                 intensity: price, reserve: protectedFuel())
    }

    func advisableBunker(until nextCall: Int, day: Int, dailyBurn: Int) -> Int {
        let legs = max(1, nextCall - day)
        let target = min(Self.capacity, max(0, dailyBurn) * legs + protectedFuel())
        return min(24_000, max(0, (target - litres + 1_999) / 2_000 * 2_000))
    }

    func scheduleSpeed(_ conditions: PlantConditions) -> Int {
        min(22, max(10, Int(ceil(conditions.vesselSpeed(for: conditions.miles)))))
    }

    mutating func record(_ report: PlantBunkerReport, context: PlantConditions) {
        litres = report.closingFuel
        totalMiles += report.miles
        fouling = min(40, cleanHull(context) + (report.miles > 200 ? 2 : 1))
        if context.alongside { bunkerOrder = 0; cleanAtPort = false }
    }
}

struct PlantBunkerReport {
    let loaded: Int
    let generatorUse: Int
    let propulsionUse: Int
    let miles: Int
    let plannedMiles: Int
    let closingFuel: Int
    let charge: Int
    let intensity: Double
    let reserve: Int
    var burned: Int { propulsionUse + generatorUse }

    func remainingRange() -> Int {
        intensity > 0 ? Int(Double(max(0, closingFuel - reserve)) / intensity) : 0
    }

    func passageDelay() -> Int { max(0, plannedMiles - miles) }

    func scheduleEffect() -> Int {
        if miles * 2 < plannedMiles { return -2 }
        return miles * 10 < plannedMiles * 9 ? -1 : 0
    }

    func generatorShare() -> Int { burned > 0 ? generatorUse * 100 / burned : 0 }
}
