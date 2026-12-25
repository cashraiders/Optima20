import Foundation
import Combine

struct WakePassageTicket: Codable, Equatable, Identifiable {
    let id: UUID
    let name: String
    let route: WakeRoute
    let days: Int
    let day: Int
    let isComplete: Bool
    let cash: Int
    let mood: Int

    init(_ voyage: WakeVoyage) {
        id = voyage.id
        name = voyage.name
        route = voyage.route
        days = voyage.days
        day = voyage.day
        isComplete = voyage.isComplete
        cash = voyage.cash
        mood = voyage.mood
    }
}

/// One committed allocation edit. Undo is intentionally scoped to the current open watch.
struct WakePlanCommand {
    let before: [WakeDepartment: WakeAllocation]
    let after: [WakeDepartment: WakeAllocation]
}

@MainActor
final class WakeLedgerStore: ObservableObject {
    private let archive: WakeVoyageArchive
    private var register: WakePassageRegister
    private var activeIndex = 0
    private var undoStack: [WakePlanCommand] = []
    private var redoStack: [WakePlanCommand] = []
    private var postedOrders: [OfficeSnapshot] = []
    private var withdrawnOrders: [OfficeSnapshot] = []
    private var locked = false
    @Published private(set) var busy = false
    @Published private(set) var storageNotice: String?
    private(set) var restoredFromPrevious = false
    @Published private(set) var active: WakeVoyage
    var voyages: [WakePassageTicket] { register.tickets }
    var canUndo: Bool { !undoStack.isEmpty && !busy && !locked }
    var canRedo: Bool { !redoStack.isEmpty && !busy && !locked }

    init(defaults: UserDefaults = .standard, archiveURL: URL? = nil) {
        let archive = WakeVoyageArchive(defaults: defaults, directory: archiveURL)
        self.archive = archive
        do {
            if let (index, voyage, recovered) = try archive.open() {
                active = voyage
                register = index
                activeIndex = index.tickets.firstIndex { $0.id == voyage.id } ?? 0
                register.tickets[activeIndex] = WakePassageTicket(voyage)
                restoredFromPrevious = recovered
                if recovered { storageNotice = "The archive opened its last valid revision. Review the logbook before continuing." }
            } else {
                let demo = Self.sample()
                register = try archive.install(WakeTransferBook(schema: 3, activeID: demo.id, voyages: [demo]))
                active = demo
            }
        } catch {
            // The on-screen sample is read-only. Never replace a failed migration, full disk or damaged archive at launch.
            let demo = Self.sample()
            active = demo
            register = WakePassageRegister(schema: 3, volume: UUID(), activeID: demo.id, tickets: [WakePassageTicket(demo)])
            locked = true
            storageNotice = "Archive unavailable. The displayed sample is read-only. Import a backup or reset in Data management. " + error.localizedDescription
        }
    }

    private static func sample() -> WakeVoyage {
        var demo = WakeVoyage.embark(name: "Aurora Passage", route: .riviera, days: 7, seed: 414)
        present(WakeScenarioIndex.openingAlert(for: demo), aboard: &demo)
        return demo
    }

    @discardableResult
    func createVoyage(name: String, route: WakeRoute, days: Int, seed: UInt64? = nil) -> Bool {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !locked, !busy, register.tickets.count < 2_000, !cleaned.isEmpty, cleaned.count <= 64,
              (3...14).contains(days) else { return false }
        var voyage = WakeVoyage.embark(name: cleaned, route: route, days: days, seed: seed)
        Self.present(WakeScenarioIndex.draw(for: voyage), aboard: &voyage)
        var updated = register
        updated.tickets.append(WakePassageTicket(voyage))
        updated.activeID = voyage.id
        do {
            try archive.saveVoyage(voyage, volume: updated.volume)
            try archive.saveRegister(updated)
            adopt(updated, active: voyage)
            return true
        } catch { storageNotice = error.localizedDescription; return false }
    }

    func selectVoyage(_ id: UUID) {
        guard !locked, !busy, id != active.id, let idx = register.tickets.firstIndex(where: { $0.id == id }) else { return }
        do {
            let (voyage, recovered) = try archive.readVoyage(id, volume: register.volume)
            var updated = register
            updated.activeID = id
            updated.tickets[idx] = WakePassageTicket(voyage)
            try archive.saveRegister(updated)
            adopt(updated, active: voyage)
            restoredFromPrevious = recovered
            if recovered { storageNotice = "Opened the previous valid revision of this voyage." }
        } catch { storageNotice = "Could not open this voyage. " + error.localizedDescription }
    }

    private func adopt(_ index: WakePassageRegister, active voyage: WakeVoyage) {
        postedOrders.removeAll()
        withdrawnOrders.removeAll()
        restoredFromPrevious = false
        storageNotice = nil
        undoStack.removeAll()
        redoStack.removeAll()
        register = index
        activeIndex = index.tickets.firstIndex(where: { $0.id == voyage.id }) ?? 0
        active = voyage
    }

    func canAllocate(for department: WakeDepartment, crew: Int, budget: Int) -> Bool {
        let voyage = active
        let before = voyage.allocation(for: department)
        return !locked && !busy && !voyage.isComplete && (0...12).contains(crew) && (0...2_000).contains(budget)
            && budget.isMultiple(of: 50)
            && crew <= voyage.crewCapacity - voyage.allocatedCrew + before.crew
            && budget <= voyage.dailyBudgetLimit - voyage.plannedSpend + before.budget
    }

    @discardableResult
    func setAllocation(for department: WakeDepartment, crew: Int, budget: Int) -> Bool {
        guard canAllocate(for: department, crew: crew, budget: budget) else { return false }
        var voyage = active
        let proposed = WakeAllocation(crew: crew, budget: budget)
        guard voyage.allocation(for: department) != proposed else { return true }
        voyage.allocations[department] = proposed
        return commitPlan(voyage.allocations)
    }

    @discardableResult
    func resolveIncident(_ choiceID: String) -> Bool {
        var voyage = active
        guard !locked, !busy, !voyage.isComplete, let issue = voyage.pendingIncident,
              let response = issue.options.first(where: { $0.id == choiceID }), voyage.cash >= response.cost else { return false }
        let previousMood = voyage.mood
        voyage.cash -= response.cost
        voyage.mood = min(100, max(0, voyage.mood + response.moodDelta))
        voyage.history.append(.init(day: voyage.day, kind: .incident, title: issue.title,
                                    detail: "\(response.title). \(response.report)",
                                    cashDelta: -response.cost, moodDelta: voyage.mood - previousMood))
        voyage.pendingIncident = nil
        return replaceActive(with: voyage)
    }

    @discardableResult
    func advanceWatch() -> Bool {
        var voyage = active
        guard !locked, !busy, !voyage.isComplete, voyage.pendingIncident == nil else { return false }
        let projection = voyage.forecast
        let today = CharterWatch.responseCharge(voyage, day: voyage.day)
        voyage.fileCharterWatch(projection, incident: today)
        voyage.finishOffices(projection.offices, recording: true)
        voyage.recordServiceCarryover()
        let previousMood = voyage.mood
        let fundingNote = projection.charge < voyage.plannedSpend ? " The remaining reserve covered only part of the plan." : ""
        voyage.cash = projection.reserveAfterClose
        voyage.mood = projection.moodAfterClose
        let weakest = projection.weakest
        let coverageNote = projection.weakestCoverage >= 1 ? "Every department reached full coverage." : "\(weakest.title) had the lowest coverage at \(Int((projection.weakestCoverage * 100).rounded()))%."
        let strain = voyage.carryover(for: weakest)
        let handover = strain > 0 ? " \(weakest.title) carries \(strain) of 3 strain into its next shift." : ""
        voyage.history.append(.init(day: voyage.day, kind: .watch, title: "Day \(voyage.day) closed",
                                    detail: "\(voyage.allocatedCrew) crew assigned for \(projection.serviceWindow.lowercased()). \(coverageNote)\(fundingNote)\(handover)" + projection.offices.logNote(),
                                    cashDelta: -projection.charge, moodDelta: voyage.mood - previousMood))
        if voyage.day == voyage.days {
            voyage.isComplete = true
            voyage.history.append(.init(day: voyage.day, kind: .completion, title: "Arrived in \(voyage.route.destination)",
                                        detail: "Final passenger mood \(voyage.mood)/100. Remaining reserve $\(voyage.cash)."))
        } else {
            voyage.openNextWatch()
            Self.present(WakeScenarioIndex.draw(for: voyage), aboard: &voyage)
        }
        return replaceActive(with: voyage)
    }

    private static func present(_ incident: WakeIncident, aboard voyage: inout WakeVoyage) {
        voyage.pendingIncident = incident
        voyage.presentedIncidents.insert(incident.id)
    }

    private func replaceActive(with voyage: WakeVoyage, clearCommands: Bool = true) -> Bool {
        do { try archive.saveVoyage(voyage, volume: register.volume) }
        catch { storageNotice = "Could not save this change. " + error.localizedDescription; return false }
        if !restoredFromPrevious { storageNotice = nil }
        if clearCommands {
            undoStack.removeAll()
            redoStack.removeAll()
            postedOrders.removeAll()
            withdrawnOrders.removeAll()
        }
        register.tickets[activeIndex] = WakePassageTicket(voyage)
        active = voyage
        return true
    }

    func preview(_ preset: WakeServicePreset) -> WakeVoyage {
        var copy = active
        copy.allocations = preset.allocations
        return copy
    }

    var canWithdrawOrders: Bool { !postedOrders.isEmpty && !busy && !locked }
    var canRepostOrders: Bool { !withdrawnOrders.isEmpty && !busy && !locked }

    /// A draft cannot replace a different watch or overwrite an intervening allocation.
    func postStation<P: StationProgram>(_ program: P, at path: WritableKeyPath<WakeVoyage, P?>,
                                         basedOn original: WakeVoyage) throws {
        guard !busy, !locked, !active.isComplete, original == active else { throw WakeArchiveFault.changed }
        guard active[keyPath: path] != program else { return }
        var proposed = active
        proposed[keyPath: path] = program
        try program.validate(for: proposed)
        try saveOrders(proposed)
    }

    /// The entire bundle is one write and one undo step. Reprice the source to reject a stale preview.
    func postBundle(_ draft: ServiceBundle) throws {
        guard !busy, !locked, !active.isComplete, draft.source == active else { throw WakeArchiveFault.changed }
        guard draft.today().blockReason() == nil else { throw WakeArchiveFault.invalid }
        try saveOrders(draft.propose())
    }

    private func saveOrders(_ proposed: WakeVoyage) throws {
        let before = OfficeSnapshot(active)
        guard replaceActive(with: proposed, clearCommands: false) else { throw WakeArchiveFault.unavailable }
        postedOrders.append(before)
        if postedOrders.count > 16 { postedOrders.removeFirst() }
        withdrawnOrders.removeAll()
    }

    func reviseOrders(redo: Bool) throws {
        guard redo ? canRepostOrders : canWithdrawOrders,
              let previous = redo ? withdrawnOrders.last : postedOrders.last else { throw WakeArchiveFault.changed }
        var voyage = active
        previous.install(on: &voyage)
        let now = OfficeSnapshot(active)
        guard replaceActive(with: voyage, clearCommands: false) else { throw WakeArchiveFault.unavailable }
        if redo {
            withdrawnOrders.removeLast()
            postedOrders.append(now)
        } else {
            postedOrders.removeLast()
            withdrawnOrders.append(now)
        }
    }

    /// Terms can change until the first scored watch. Future orders remain editable thereafter.
    func postCharter(_ draft: SailingCharter?, basedOn baseline: WakeVoyage) throws {
        guard active == baseline, !busy, !locked, !active.isComplete else { throw WakeArchiveFault.changed }
        if let signed = active.charter, !signed.log.isEmpty {
            guard draft?.terms == signed.terms, draft?.log == signed.log else { throw WakeArchiveFault.changed }
        } else if let draft {
            guard draft.log.isEmpty, draft.terms.start == active.day,
                  draft.terms.dailyBase == active.plannedSpend || active.charter?.terms == draft.terms
            else { throw WakeArchiveFault.changed }
        }
        try draft?.validate(active)
        var voyage = active
        voyage.charter = draft
        guard replaceActive(with: voyage, clearCommands: false) else { throw WakeArchiveFault.unavailable }
    }

    var savedPlanPreview: WakeVoyage? {
        guard let plan = active.savedPlan else { return nil }
        var copy = active
        copy.allocations = plan
        return copy
    }

    @discardableResult
    func applyPreset(_ preset: WakeServicePreset) -> Bool { commitPlan(preset.allocations) }

    @discardableResult
    func savePlan() -> Bool {
        guard !busy, !locked, !active.isComplete else { return false }
        var voyage = active
        voyage.savedPlan = voyage.allocations
        return replaceActive(with: voyage, clearCommands: false)
    }

    @discardableResult
    func applySavedPlan() -> Bool {
        guard let plan = active.savedPlan else { return false }
        return commitPlan(plan)
    }

    func commitPlan(_ plan: [WakeDepartment: WakeAllocation]) -> Bool {
        guard !busy, !locked, !active.isComplete, WakeVoyage.validPlan(plan) else { return false }
        guard active.allocations != plan else { return true }
        let edit = WakePlanCommand(before: active.allocations, after: plan)
        var voyage = active
        voyage.allocations = plan
        guard replaceActive(with: voyage, clearCommands: false) else { return false }
        undoStack.append(edit)
        if undoStack.count > 30 { undoStack.removeFirst() }
        redoStack.removeAll()
        return true
    }

    @discardableResult
    func undoEdit() -> Bool {
        guard canUndo, let edit = undoStack.last else { return false }
        var voyage = active
        voyage.allocations = edit.before
        guard replaceActive(with: voyage, clearCommands: false) else { return false }
        undoStack.removeLast()
        redoStack.append(edit)
        return true
    }

    @discardableResult
    func redoEdit() -> Bool {
        guard canRedo, let edit = redoStack.last else { return false }
        var voyage = active
        voyage.allocations = edit.after
        guard replaceActive(with: voyage, clearCommands: false) else { return false }
        redoStack.removeLast()
        undoStack.append(edit)
        return true
    }

    /// Independent of the working volume, so Reset voyages keeps this explicit user backup.
    var localBackup: URL { archive.root.appendingPathComponent("Wake Ledger voyages.json") }

    /// The same snapshot feeds Files or the in-app backup. Hold the write lock until the file commits.
    @discardableResult
    func exportData(keepLocalCopy: Bool = false) async throws -> Data {
        guard !busy else { throw WakeArchiveFault.busy }
        guard !locked else { throw WakeArchiveFault.invalid }
        busy = true
        defer { busy = false }
        let archive = archive, index = register
        let destination = keepLocalCopy ? localBackup : nil
        return try await Task.detached(priority: .userInitiated) {
            let data = try archive.transfer(index)
            if let destination {
                _ = try WakeTransferBook.decode(data)
                try data.write(to: destination, options: .atomic)
            }
            return data
        }.value
    }

    func importBook(_ book: WakeTransferBook) async throws {
        guard !busy else { throw WakeArchiveFault.busy }
        busy = true
        defer { busy = false }
        let archive = archive
        let index = try await Task.detached(priority: .userInitiated) { try archive.install(book, allowReplacement: true) }.value
        guard let voyage = book.voyages.first(where: { $0.id == book.activeID }) else { throw WakeArchiveFault.invalid }
        locked = false
        storageNotice = nil
        adopt(index, active: voyage)
    }

    func previousRevision() throws -> WakeVoyage {
        guard !busy, !locked else { throw WakeArchiveFault.unavailable }
        return try archive.previousVoyage(active.id, volume: register.volume)
    }

    func restoreRevision(_ revision: WakeVoyage) throws {
        guard revision.id == active.id, try revision == previousRevision() else { throw WakeArchiveFault.changed }
        guard replaceActive(with: revision) else { throw WakeArchiveFault.unavailable }
        if restoredFromPrevious {
            try archive.saveRegister(register)
            restoredFromPrevious = false
        }
        storageNotice = nil
    }

    func resetArchive(includingBackup: Bool = false) throws {
        guard !busy else { throw WakeArchiveFault.busy }
        let demo = Self.sample()
        let index = try archive.install(WakeTransferBook(schema: 3, activeID: demo.id, voyages: [demo]), allowReplacement: true)
        adopt(index, active: demo)
        locked = false
        do {
            try archive.purgeOtherVolumes(keeping: index)
            if includingBackup && FileManager.default.fileExists(atPath: localBackup.path) {
                try FileManager.default.removeItem(at: localBackup)
            }
            storageNotice = nil
        } catch { storageNotice = "The sample is open. Old files could not all be removed. Retry the reset."; throw error }
    }
}
