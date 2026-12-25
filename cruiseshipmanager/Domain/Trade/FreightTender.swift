import Foundation

enum FreightTarget: String, CaseIterable {
    case value = "Margin", volume = "Pallets", service = "Community"

    func grade(_ option: FreightBid) -> Int {
        switch self {
        case .value: return option.margin
        case .volume: return 1000 * option.volume + option.margin
        case .service: return 1000 * option.stops + option.margin + (option.carriesMail ? 3000 : 0)
        }
    }

    func preferred(_ a: FreightBid, _ b: FreightBid) -> Bool {
        let lhs = grade(a), rhs = grade(b)
        if lhs != rhs { return lhs > rhs }
        return a.minutes < b.minutes
    }
}

struct FreightBid {
    var picks: [FreightPick] = []
    var volume = 0
    var margin = 0
    var minutes = 0
    var carriesMail = false
    var destinations: Set<Int> = []
    var stops: Int { destinations.count }

    mutating func include(_ cargo: FreightContract, bay: FreightBay, gain: Int, time: Int) {
        picks.append(.init(code: cargo.id, bay: bay))
        volume += cargo.pallets
        margin += gain
        minutes += time
        if cargo.kind == .mail { carriesMail = true }
        destinations.insert(cargo.due)
    }

    func summary() -> String {
        if picks.isEmpty { return "No feasible bids. Check landing access, reserved space and handling time." }
        return "\(volume) pallets · \(minutes) min · $\(margin) expected margin to delivery"
    }

    func match(_ plan: FreightPlan) -> Bool {
        plan.policy == .custom && plan.picks == picks
    }
}

struct FreightTender {
    let terminal: FreightTerminal
    let offers: [FreightContract]

    func quote(_ offer: FreightContract, bay: FreightBay, on hold: FreightHold) -> Int {
        let days = offer.due - offer.pickup
        let protection = terminal.plan.care
        let deterioration = offer.kind.risk(in: terminal.shift, protection: protection) * days
        let risk = protection.liability(offer, worst: max(0, 100 - deterioration))
        let storage = days * (bay.daily(offer) + protection.careFee(offer))
        let handling = offer.pallets * 4 + hold.clashes(offer, bay: bay) * 2
        return offer.reward(arriving: offer.due) - storage - risk - handling
    }

    func recommendedBay(_ offer: FreightContract) -> FreightBay? {
        terminal.hold.availableBays(offer).filter { terminal.rejection(offer, bay: $0) == nil }.max {
            quote(offer, bay: $0, on: terminal.hold) < quote(offer, bay: $1, on: terminal.hold)
        }
    }

    func queue() -> [FreightMove] {
        var run = terminal
        run.embark(offers)
        return run.moves.filter { $0.action == .boarded || $0.action == .denied }
    }

    func advice(_ offer: FreightContract) -> String {
        if let bay = recommendedBay(offer) {
            let result = quote(offer, bay: bay, on: terminal.hold)
            return "Best solo option · \(bay.rawValue) · $\(result) margin"
        }
        return terminal.rejection(offer, bay: terminal.hold.preferBay(offer)) ?? "No room"
    }

    func recommendedOrder() -> [FreightContract] {
        offers.filter { $0.available(to: terminal.standing) }.sorted {
            if $0.due != $1.due { return $0.due > $1.due }
            return $0.weight > $1.weight
        }
    }

    /// Enumerate skip and every feasible bay for each contract. Later calls load first to keep nearer ports accessible.
    func solve(_ target: FreightTarget) -> FreightBid {
        let order = recommendedOrder()
        var best = FreightBid()
        func expand(_ node: FreightTerminal, index: Int, bid: FreightBid) {
            guard index < order.count else {
                if target.preferred(bid, best) { best = bid }
                return
            }
            expand(node, index: index + 1, bid: bid)
            let item = order[index]
            for bay in FreightBay.allCases where node.rejection(item, bay: bay) == nil {
                var deeper = node
                deeper.take(item, bay: bay)
                var amended = bid
                amended.include(item, bay: bay, gain: quote(item, bay: bay, on: node.hold),
                                time: node.remaining - deeper.remaining)
                expand(deeper, index: index + 1, bid: amended)
            }
        }
        expand(terminal, index: 0, bid: FreightBid())
        return best
    }
}

extension FreightPlan {
    mutating func commit(_ bid: FreightBid) {
        policy = .custom
        picks = bid.picks
    }

    mutating func lockAccepted(_ queue: [FreightMove]) {
        policy = .custom
        picks = queue.compactMap { move in
            guard move.action == .boarded, let bay = move.bay else { return nil }
            return FreightPick(code: move.id, bay: bay)
        }
    }

    func permutations() -> [Self] {
        FreightPriority.allCases.flatMap { priority in
            [false, true].map { extensionFlag in
                var changed = self
                changed.priority = priority
                changed.extended = extensionFlag
                return changed
            }
        }
    }
}
