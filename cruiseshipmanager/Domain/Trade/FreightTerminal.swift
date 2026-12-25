import Foundation

enum FreightAction: String, Codable {
    case boarded = "Loaded", discharge = "Delivered", relay = "Relayed"
    case denied = "Missed", returned = "Returned", wait = "Queued"
}

struct FreightMove: Codable, Equatable, Identifiable {
    let contract: FreightContract
    let bay: FreightBay?
    let action: FreightAction
    let minutes: Int
    let income: Int
    let expense: Int
    let damage: Int
    let note: String
    var id: Int { contract.id }

    static func refusal(_ offer: FreightContract, assigned bay: FreightBay?, reason: String) -> Self {
        Self(contract: offer, bay: bay, action: .denied, minutes: 0, income: 0, expense: 0, damage: 0, note: reason)
    }

    static func load(_ offer: FreightContract, into bay: FreightBay, minutes: Int, cost: Int) -> Self {
        Self(contract: offer, bay: bay, action: .boarded, minutes: minutes, income: 0, expense: cost,
             damage: 0, note: "\(offer.pallets) pallets · Due day \(offer.due)")
    }

    static func queued(_ load: FreightLoad, shortage: Int) -> Self {
        let detail = shortage > 0 ? "\(shortage) more lift minutes needed." : "No pier access."
        return Self(contract: load.contract, bay: load.bay, action: .wait, minutes: 0, income: 0, expense: 0,
                    damage: 0, note: detail)
    }

    static func deliver(_ load: FreightLoad, day: Int, duration: Int, overflow: Bool) -> Self {
        let cargo = load.contract
        let late = cargo.daysLate(at: day)
        let relay = late > 0 || overflow
        let damage = cargo.claim(for: load.quality, insured: load.insured)
        let transfer = cargo.pallets * (relay ? 8 : 2) + (overflow ? 14 : 0)
        let note = overflow ? "Final terminal transfer" : (late > 0 ? "\(late) days late" : "On time")
        return Self(contract: cargo, bay: load.bay, action: relay ? .relay : .discharge, minutes: duration,
                    income: cargo.reward(arriving: day), expense: transfer + damage, damage: damage,
                    note: "\(note) · \(load.quality)% condition")
    }

    static func sendBack(_ load: FreightLoad, day: Int, duration: Int) -> Self {
        Self(contract: load.contract, bay: load.bay, action: .returned, minutes: duration, income: 0,
             expense: load.contract.earlyReturn(on: day), damage: 0, note: "Early release fee charged.")
    }

    func reliability() -> Int {
        switch action {
        case .boarded, .denied: 0
        case .wait: -2
        case .returned: -5
        case .relay: -4
        case .discharge: damage == 0 ? 4 : -1
        }
    }

    func ticket() -> String {
        if action == .denied || action == .wait { return note }
        return "\(note) · \(minutes) min · $\(income - expense)"
    }
}

struct FreightReceipt: Codable, Equatable, Identifiable {
    let shift: FreightShift
    let plan: FreightPlan
    let moves: [FreightMove]
    let storage: Int
    let standing: Int
    let occupancy: Int
    var day: Int { shift.day }
    var id: Int { day }

    func minutes() -> Int {
        moves.reduce(0) { $0 + $1.minutes }
    }

    func gross() -> Int {
        moves.reduce(0) { $0 + $1.income }
    }

    func cost() -> Int {
        let movesCost = moves.reduce(0) { $0 + $1.expense }
        return movesCost + storage + shift.hire(plan)
    }

    func count(_ action: FreightAction) -> Int {
        moves.filter { $0.action == action }.count
    }

    func losses() -> Int {
        moves.reduce(0) { $0 + $1.damage }
    }

    func net() -> Int { gross() - cost() }

    func passengerEffect() -> Int {
        let community = moves.contains { $0.action == .discharge && $0.contract.kind == .mail }
        let noise = shift.noise(plan, minutes: minutes())
        return noise + (community ? 2 : 0) - min(2, count(.returned) + count(.relay))
    }

    func quote() -> StationOutcome {
        let amount = min(180, max(0, 20 - net() / 2))
        let deliveries = count(.discharge) + count(.relay)
        return StationOutcome(cost: amount, mood: passengerEffect(),
                              summary: "\(occupancy) pallets aboard · \(deliveries) delivered · $\(net()) result.")
    }

    func bottleneck() -> String? {
        if count(.wait) > 0 { return "Overdue work remains aboard. Reserve more crane time." }
        if count(.relay) > 0 { return "A terminal relay completed delivery at extra cost." }
        if let rejection = moves.first(where: { $0.action == .denied }) {
            return rejection.contract.kind.rawValue + " · " + rejection.note
        }
        return nil
    }
}

struct FreightTerminal {
    let shift: FreightShift
    let plan: FreightPlan
    var hold: FreightHold
    let standing: Int
    var remaining: Int
    var moves: [FreightMove] = []

    init(shift: FreightShift, plan: FreightPlan, hold: FreightHold, standing: Int) {
        self.shift = shift
        self.plan = plan
        self.hold = hold
        self.standing = standing
        remaining = shift.liftLimit(plan)
    }

    mutating func discharge() {
        for load in plan.sequence(hold, on: shift.day) {
            let time = load.handlingTime(blockedBy: hold.obstruction(load))
            let duration = shift.dockMinutes(time, plan: plan)
            let overflow = duration > remaining
            if overflow && !shift.final {
                let shortage = shift.access == 0 ? 0 : duration - remaining
                moves.append(.queued(load, shortage: shortage))
                continue
            }
            guard let released = hold.unload(load.id) else { continue }
            let minutes = overflow ? 0 : duration
            remaining -= minutes
            if released.contract.due > shift.day {
                moves.append(.sendBack(released, day: shift.day, duration: minutes))
            } else {
                moves.append(.deliver(released, day: shift.day, duration: minutes, overflow: overflow))
            }
        }
    }

    func rejection(_ offer: FreightContract, bay: FreightBay?) -> String? {
        if !offer.available(to: standing) { return "Requires \(offer.badge) standing." }
        if shift.access == 0 { return "No pier access." }
        guard let bay else { return "No compatible bay." }
        if let reason = hold.refuse(offer, bay: bay) { return reason }
        if hold.used() + offer.pallets + plan.reserve > 16 { return "Reserved positions protected." }
        let shortage = shift.dockMinutes(bay.handling(offer), plan: plan) - remaining
        if shortage > 0 { return "\(shortage) more lift minutes needed." }
        return nil
    }

    mutating func take(_ offer: FreightContract, bay: FreightBay) {
        let cost = hold.embark(offer, bay: bay, insured: plan.care.insurance)
        let time = shift.dockMinutes(bay.handling(offer), plan: plan)
        remaining -= time
        moves.append(.load(offer, into: bay, minutes: time, cost: cost))
    }

    mutating func embark(_ offers: [FreightContract]) {
        for offer in plan.priorityList(offers) {
            let bay = plan.bay(for: offer, hold: hold)
            if let reason = rejection(offer, bay: bay) {
                moves.append(.refusal(offer, assigned: bay, reason: reason))
            } else if let bay {
                take(offer, bay: bay)
            }
        }
    }

    mutating func seal() -> FreightReceipt {
        let storage = hold.settleTransit(shift, protection: plan.care)
        let change = moves.reduce(0) { $0 + $1.reliability() }
        return FreightReceipt(shift: shift, plan: plan, moves: moves, storage: storage,
                              standing: max(0, min(100, standing + change)), occupancy: hold.used())
    }
}
