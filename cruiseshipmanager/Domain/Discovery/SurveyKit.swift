import Foundation

struct SurveySupply: Codable, Equatable {
    var charging = 70
    var reserve = 10
    var technician: SurveyMethod? = .camera
    var serviceAt = 60
    var slides = 5
    var alternate = true

    func validate() throws {
        guard (0...100).contains(charging), charging.isMultiple(of: 10), (0...50).contains(reserve), reserve.isMultiple(of: 5),
              (0...100).contains(serviceAt), serviceAt.isMultiple(of: 10), (0...20).contains(slides) else { throw WakeArchiveFault.invalid }
    }

    func powerDelivered(_ field: SurveyField) -> Int {
        let supply = field.pier ? 100 : field.power
        return charging * supply / 100
    }

    func serviceCost(repaired: Int) -> Int {
        guard repaired > 0 else { return 0 }
        return 5 + (repaired + 3) / 4
    }

    func refillEstimate(_ gear: SurveyKit, sessions: [SurveySession], days: Int) -> Int {
        let demand = sessions.reduce(0) { $0 + ($1.method == .slide ? $1.blocks : 0) }
        return min(20, max(0, days * demand - gear.slides))
    }

    func chargingTarget(_ field: SurveyField, gear: SurveyKit, sessions: [SurveySession]) -> Int? {
        let demand = sessions.filter { $0.blocks > 0 }.reduce(0) { $0 + $1.method.drain(blocks: $1.blocks) }
        return stride(from: 0, through: 100, by: 10).first {
            min(120, gear.charge + $0 * (field.pier ? 100 : field.power) / 100) >= demand + reserve
        }
    }
}

struct SurveyKit: Codable, Equatable {
    var charge = 70
    var slides = 12
    var condition = Dictionary(uniqueKeysWithValues: SurveyMethod.allCases.map { ($0, 100) })

    func check() throws {
        guard (0...120).contains(charge), (0...36).contains(slides), Set(condition.keys) == Set(SurveyMethod.allCases),
              condition.values.allSatisfy({ (0...100).contains($0) }) else { throw WakeArchiveFault.invalid }
    }

    func mostWorn(_ schedule: [SurveySession]) -> SurveyMethod? {
        let scheduled = Set(schedule.filter { $0.blocks > 0 }.map(\.method))
        return SurveyMethod.allCases.filter { scheduled.contains($0) }.min { condition[$0, default: 100] < condition[$1, default: 100] }
    }

    mutating func maintain(_ supply: SurveySupply) -> Int {
        guard let tool = supply.technician, let health = condition[tool], health <= supply.serviceAt else { return 0 }
        let gain = min(45, 100 - health)
        condition[tool] = health + gain
        return gain
    }

    mutating func load(_ supply: SurveySupply, field: SurveyField) -> Int {
        let charged = min(120 - charge, supply.powerDelivered(field))
        charge += charged
        let refill = field.pier ? min(36 - slides, supply.slides) : 0
        slides += refill
        return (charged + 9) / 10 + refill + supply.serviceCost(repaired: maintain(supply))
    }

    func blockReason(_ session: SurveySession, field: SurveyField, supply: SurveySupply) -> String? {
        let tool = session.method
        if session.blocks == 0 { return "Paused" }
        if let message = tool.limit(field) { return message }
        if condition[tool, default: 0] < tool.wear(blocks: session.blocks) { return "Tool needs service" }
        if charge < tool.drain(blocks: session.blocks) + supply.reserve { return "Battery reserve" }
        if tool == .slide && slides < session.blocks { return "Insufficient slides" }
        return nil
    }

    func replacement(_ session: SurveySession, field: SurveyField, supply: SurveySupply) -> SurveySession? {
        guard supply.alternate, session.blocks > 0 else { return nil }
        return SurveyMethod.allCases.compactMap { tool -> SurveySession? in
            guard tool != session.method else { return nil }
            var next = session
            next.switchTool(tool, field: field)
            return blockReason(next, field: field, supply: supply) == nil ? next : nil
        }.max { chance($0, field: field) < chance($1, field: field) }
    }

    func chance(_ session: SurveySession, field: SurveyField) -> Int {
        session.threshold(field, condition: condition[session.method, default: 0])
    }

    mutating func use(_ session: SurveySession) {
        charge -= session.method.drain(blocks: session.blocks)
        condition[session.method, default: 0] -= session.method.wear(blocks: session.blocks)
        if session.method == .slide { slides -= session.blocks }
    }

    func endurance(_ tool: SurveyMethod, blocks: Int, reserve: Int) -> Int {
        guard blocks > 0 else { return 0 }
        let wear = condition[tool, default: 0] / tool.wear(blocks: blocks)
        let energy = max(0, charge - reserve) / tool.drain(blocks: blocks)
        return min(wear, energy, tool == .slide ? slides / blocks : Int.max)
    }
}

struct SurveyFind: Codable, Equatable, Identifiable {
    let day: Int, slot: SurveySlot, method: SurveyMethod, kind: SurveyKind
    let quality: Int, count: Int
    var id: Int { slot.ticket(day: day) }

    func verify() throws {
        guard (1...14).contains(day), method.candidates().contains(kind), (1...100).contains(quality), (1...12).contains(count)
        else { throw WakeArchiveFault.invalid }
    }

    func age(on today: Int) -> Int { max(0, today - day) }

    func expired(on today: Int) -> Bool {
        let life = method == .slide ? 1 : (method == .scope ? 2 : 3)
        return age(on: today) > life
    }

    func merit(on today: Int) -> Int {
        max(1, quality - age(on: today) * (method == .slide ? 12 : 5))
    }

    func grade(_ today: Int) -> String {
        switch merit(on: today) {
        case 85...: "Exceptional"
        case 70...: "Strong"
        case 50...: "Usable"
        default: "Tentative"
        }
    }

    func label(_ route: WakeRoute) -> String {
        "#\(id) · \(kind.species(on: route)) · day \(day) \(slot.rawValue.lowercased())"
    }
}

struct SurveyRun: Identifiable {
    let requested: SurveySession
    let actual: SurveySession?
    let notice: String?
    let find: SurveyFind?
    let attendees: Int, fee: Int, threshold: Int
    var id: SurveySlot { requested.slot }

    static func sample(_ session: SurveySession, field: SurveyField, threshold: Int) -> SurveyFind? {
        let number = field.draw(session.target, slot: session.slot)
        guard number < threshold else { return nil }
        let quality = min(100, 26 + threshold / 2 + session.blocks * 3 + (threshold - number) / 6)
        let group = session.target == .shoal || session.target == .micro
        return SurveyFind(day: field.day, slot: session.slot, method: session.method, kind: session.target,
                          quality: quality, count: 1 + number % (group ? 12 : 4))
    }

    static func conduct(_ session: SurveySession, field: SurveyField, gear: inout SurveyKit, supply: SurveySupply) -> Self {
        let block = gear.blockReason(session, field: field, supply: supply)
        let allowed = block == nil ? session : gear.replacement(session, field: field, supply: supply)
        guard let activity = allowed else {
            return Self(requested: session, actual: nil, notice: block, find: nil, attendees: 0, fee: 0, threshold: 0)
        }
        let likelihood = gear.chance(activity, field: field)
        let result = sample(activity, field: field, threshold: likelihood)
        let visitors = activity.classSize(field)
        gear.use(activity)
        return Self(requested: session, actual: activity, notice: block, find: result,
                    attendees: visitors, fee: activity.fee(attendees: visitors), threshold: likelihood)
    }

    func report(_ route: WakeRoute) -> String {
        guard let actual else { return notice ?? "No session" }
        let prefix = notice.map { "\($0). Switched to \(actual.method.rawValue.lowercased()). " } ?? ""
        guard let find else { return prefix + "No confirmed sighting in this window." }
        return prefix + "\(find.kind.species(on: route)) × \(find.count) · \(find.quality)/100"
    }

    func seatsMissed(_ field: SurveyField) -> Int {
        requested.blocks == 0 ? 0 : max(0, requested.slot.demand(field) - attendees)
    }
}
