import Foundation

struct FreightStation: StationProgram {
    let opened: Int
    var plan = FreightPlan()
    private(set) var hold = FreightHold()
    private(set) var standing = 60
    private(set) var log: [FreightReceipt] = []

    static func initial(_ voyage: WakeVoyage) -> Self {
        var desk = Self(opened: voyage.day)
        if voyage.route == .nordic { desk.plan.care.cooling = true }
        return desk
    }

    /// Replay compact snapshots of crane capacity and decisions. No claim, fee or load can
    /// be injected by editing a balance or replacing a contract with a different lane.
    func validate(for voyage: WakeVoyage) throws {
        let closed = voyage.isComplete ? voyage.days : voyage.day - 1
        guard (1...voyage.day).contains(opened), log.count == closed - opened + 1
        else { throw WakeArchiveFault.invalid }
        let exchange = FreightExchange(voyage)
        var replay = Self(opened: opened)
        for (i, receipt) in log.enumerated() {
            try receipt.shift.verify(voyage, expecting: opened + i)
            try receipt.plan.verify(exchange: exchange, day: receipt.day, hold: replay.hold)
            replay.plan = receipt.plan
            replay.process(receipt.shift, exchange: exchange)
            guard replay.log.last == receipt else { throw WakeArchiveFault.invalid }
        }
        guard hold == replay.hold, standing == replay.standing else { throw WakeArchiveFault.invalid }
        try plan.verify(exchange: exchange, day: voyage.day, hold: hold)
    }

    func terminal(_ shift: FreightShift) -> FreightTerminal {
        var terminal = FreightTerminal(shift: shift, plan: plan, hold: hold, standing: standing)
        terminal.discharge()
        return terminal
    }

    func loading(_ shift: FreightShift, exchange: FreightExchange) -> FreightTerminal {
        var run = terminal(shift)
        run.embark(exchange.offers(on: shift.day))
        return run
    }

    func report(_ voyage: WakeVoyage) -> FreightReceipt {
        var test = loading(FreightShift(TradeCall(voyage)), exchange: FreightExchange(voyage))
        return test.seal()
    }

    func outcome(for voyage: WakeVoyage) -> StationOutcome {
        guard !voyage.isComplete, opened + log.count == voyage.day else {
            return .init(cost: 0, mood: 0, summary: "Freight closed.")
        }
        return report(voyage).quote()
    }

    mutating func process(_ shift: FreightShift, exchange: FreightExchange) {
        var run = loading(shift, exchange: exchange)
        let entry = run.seal()
        log.append(entry)
        hold = run.hold
        standing = entry.standing
        plan.reset(after: shift.day, aboard: hold)
    }

    mutating func close(_ voyage: WakeVoyage) {
        guard !voyage.isComplete, opened + log.count == voyage.day else { return }
        process(FreightShift(TradeCall(voyage)), exchange: FreightExchange(voyage))
    }

    func firstPickup(_ voyage: WakeVoyage) -> FreightTender? {
        let exchange = FreightExchange(voyage)
        guard let next = exchange.sailing(onOrAfter: voyage.day) else { return nil }
        var copy = self
        var route = voyage
        while route.day < next {
            let call = TradeCall(route)
            copy.process(FreightShift(call), exchange: exchange)
            route = call.advance(route)
        }
        return FreightTender(terminal: copy.terminal(FreightShift(TradeCall(route))), offers: exchange.offers(on: next))
    }

    func project(_ voyage: WakeVoyage, plan revised: FreightPlan) -> FreightResults {
        var copy = self
        copy.plan = revised
        let exchange = FreightExchange(voyage)
        for call in TradeCall.calendar(voyage) {
            copy.process(FreightShift(call), exchange: exchange)
        }
        return FreightResults(rows: Array(copy.log.dropFirst(log.count)))
    }
}
