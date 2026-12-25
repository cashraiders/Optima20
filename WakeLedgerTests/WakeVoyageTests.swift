import XCTest
@testable import cruiseshipmanager

final class WakeVoyageTests: XCTestCase {
    private struct LegacyBook: Encodable {
        let activeID: UUID
        let voyages: [WakeVoyage]
    }

    @MainActor
    private func withArchive(_ check: (UserDefaults, URL) async throws -> Void) async throws {
        let name = "WakeLedgerTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        defer {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: directory)
        }
        try await check(defaults, directory)
    }

    @MainActor
    func testEveryPublishedResponseMigratesAndPostsItsQuotedEffectOnce() async throws {
        var voyage = WakeVoyage.embark(name: "Catalogue check", route: .riviera, days: 7)
        let cards = WakeScenarioIndex.cards
        XCTAssertEqual(Set(cards.map(\.id)).count, 96)
        XCTAssertEqual(cards.count, 96)
        var decisions = Set<String>()
        for card in cards {
            let incident = card.build(voyage)
            XCTAssertEqual(incident.id, card.id)
            XCTAssertEqual(incident.department, card.department)
            XCTAssertEqual(incident.options.count, 3)
            XCTAssertTrue(incident.options.contains { $0.cost == 0 })
            voyage.pendingIncident = incident
            let source = try JSONEncoder().encode(LegacyBook(activeID: voyage.id, voyages: [voyage]))
            for choice in incident.options {
                XCTAssertTrue(decisions.insert(choice.id).inserted, choice.id)
                try await withArchive { defaults, directory in
                    defaults.set(source, forKey: "wakeledger.voyage-book.v1")
                    let store = WakeLedgerStore(defaults: defaults, archiveURL: directory)
                    XCTAssertEqual(store.active, voyage)
                    XCTAssertNil(defaults.object(forKey: "wakeledger.voyage-book.v1"))
                    XCTAssertFalse(store.advanceWatch())
                    XCTAssertTrue(store.resolveIncident(choice.id), choice.id)
                    XCTAssertFalse(store.resolveIncident(choice.id), choice.id)
                    let entry = try XCTUnwrap(store.active.history.last)
                    XCTAssertEqual(entry.kind, .incident)
                    XCTAssertEqual(entry.cashDelta, -choice.cost)
                    XCTAssertEqual(entry.moodDelta, choice.moodDelta)
                    XCTAssertTrue(entry.detail.contains(choice.report))
                    XCTAssertEqual(store.active.cash, voyage.cash - choice.cost)
                    XCTAssertEqual(store.active.mood, voyage.mood + choice.moodDelta)
                    XCTAssertEqual(WakeLedgerStore(defaults: defaults, archiveURL: directory).active, store.active)
                }
            }
        }
        XCTAssertEqual(decisions.count, 288)
    }

    @MainActor
    func testFullVoyageExhaustsReserveAndReconcilesEveryLogEntry() async throws {
        try await withArchive { defaults, directory in
            let store = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            XCTAssertTrue(store.createVoyage(name: "Fjord exercise", route: .nordic, days: 14))
            let departure = store.active
            for (department, amount) in zip(WakeDepartment.allCases, [1_000, 1_000, 700, 700, 600]) {
                XCTAssertTrue(store.setAllocation(for: department, crew: department.targetCrew, budget: amount))
            }
            var encountered = Set<String>()
            for day in 1...departure.days {
                XCTAssertEqual(store.active.day, day)
                let incident = try XCTUnwrap(store.active.pendingIncident)
                XCTAssertTrue(encountered.insert(incident.id).inserted)
                let choice = try XCTUnwrap(incident.options.last { $0.cost <= store.active.cash })
                XCTAssertTrue(store.resolveIncident(choice.id))
                let expectedCash = max(0, store.active.cash - store.active.plannedSpend)
                XCTAssertTrue(store.advanceWatch())
                XCTAssertEqual(store.active.cash, expectedCash)
                XCTAssertTrue((0...100).contains(store.active.mood))
                XCTAssertEqual(WakeLedgerStore(defaults: defaults, archiveURL: directory).active, store.active)
            }
            let arrival = store.active
            XCTAssertEqual(arrival.cash, 0)
            XCTAssertTrue(arrival.isComplete)
            XCTAssertNil(arrival.pendingIncident)
            XCTAssertEqual(arrival.history.last?.kind, .completion)
            XCTAssertEqual(arrival.history.filter { $0.kind == .watch }.count, departure.days)
            XCTAssertEqual(arrival.cash, departure.cash + arrival.history.map(\.cashDelta).reduce(0, +))
            XCTAssertEqual(arrival.mood, departure.mood + arrival.history.map(\.moodDelta).reduce(0, +))
            XCTAssertFalse(store.advanceWatch())
            XCTAssertFalse(store.setAllocation(for: .pools, crew: 0, budget: 0))
        }
    }

    @MainActor
    func testInvalidAssignmentsLeavePersistedVoyageUnchanged() async throws {
        try await withArchive { defaults, directory in
            let store = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            let opening = store.active
            for (crew, budget) in [(-1, 150), (7, 125), (12, 750), (7, 2_000)] {
                XCTAssertFalse(store.setAllocation(for: .cabins, crew: crew, budget: budget))
            }
            XCTAssertEqual(WakeLedgerStore(defaults: defaults, archiveURL: directory).active, opening)
            XCTAssertTrue(store.setAllocation(for: .cabins, crew: 7, budget: 900))
            let reopened = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            XCTAssertEqual(reopened.active.allocation(for: .cabins), WakeAllocation(crew: 7, budget: 900))
        }
    }

    @MainActor
    func testPlanPreviewCommandsAndSavedConfiguration() async throws {
        try await withArchive { defaults, directory in
            let store = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            let opening = store.active
            for preset in WakeServicePreset.allCases {
                let projection = store.preview(preset)
                XCTAssertTrue(WakeVoyage.validPlan(projection.allocations))
                XCTAssertEqual(store.active, opening)
            }
            XCTAssertTrue(store.savePlan())
            XCTAssertTrue(store.applyPreset(.economy))
            let economy = store.active.allocations
            XCTAssertTrue(store.undoEdit())
            XCTAssertEqual(store.active.allocations, opening.allocations)
            XCTAssertTrue(store.redoEdit())
            XCTAssertEqual(store.active.allocations, economy)
            XCTAssertTrue(store.undoEdit())
            XCTAssertTrue(store.applyPreset(.seaDay))
            XCTAssertFalse(store.canRedo)
            let opened = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            XCTAssertEqual(opened.savedPlanPreview?.allocations, opening.allocations)
            XCTAssertTrue(opened.applySavedPlan())
            XCTAssertEqual(opened.active.allocations, opening.allocations)
        }
    }

    @MainActor
    func testSeededWatchClockStrainAndProjections() async throws {
        try await withArchive { defaults, directory in
            let first = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            @MainActor func play(_ name: String) throws -> [String] {
                XCTAssertTrue(first.createVoyage(name: name, route: .aegean, days: 3, seed: 414))
                XCTAssertTrue(first.setAllocation(for: .pools, crew: 0, budget: 0))
                var seen: [String] = []
                for watch in 0..<3 {
                    XCTAssertEqual(first.active.forecast.minutesSinceDeparture, watch * 1_440)
                    let call = try XCTUnwrap(first.active.pendingIncident)
                    seen.append(call.id)
                    XCTAssertTrue(first.resolveIncident(try XCTUnwrap(call.options.first?.id)))
                    let expected = first.active.forecast
                    XCTAssertTrue(first.advanceWatch())
                    XCTAssertFalse(first.canUndo)
                    XCTAssertEqual(first.active.mood, expected.moodAfterClose)
                    XCTAssertEqual(first.active.cash, expected.reserveAfterClose)
                    XCTAssertEqual(first.active.carryover(for: .pools), watch + 1)
                    let reopened = WakeLedgerStore(defaults: defaults, archiveURL: directory)
                    XCTAssertEqual(reopened.active, first.active)
                }
                XCTAssertEqual(first.active.forecast.minutesSinceDeparture, 4_320)
                XCTAssertEqual(first.active.forecast.charge, 0)
                return seen
            }
            let sequence = try play("Aegean rehearsal")
            let repeated = try play("Aegean repeat")
            XCTAssertEqual(sequence, repeated)
        }
    }

    @MainActor
    func testLocalExportSurvivesOnlyTheVoyageReset() async throws {
        try await withArchive { defaults, directory in
            let store = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            XCTAssertTrue(store.setAllocation(for: .pools, crew: 5, budget: 500))
            let edited = store.active
            let bytes = try await store.exportData(keepLocalCopy: true)
            XCTAssertEqual(try Data(contentsOf: store.localBackup), bytes)
            try store.resetArchive()
            XCTAssertNotEqual(store.active.id, edited.id)
            let saved = try WakeTransferBook.decode(Data(contentsOf: store.localBackup))
            try await store.importBook(saved)
            XCTAssertEqual(store.active, edited)
            try store.resetArchive(includingBackup: true)
            XCTAssertFalse(FileManager.default.fileExists(atPath: store.localBackup.path))
            XCTAssertEqual(WakeLedgerStore(defaults: defaults, archiveURL: directory).active.allocatedCrew, 25)
        }
    }

    @MainActor
    func testArchiveRoundTripInvalidInputsAndReset() async throws {
        try await withArchive { defaults, directory in
            let store = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            XCTAssertTrue(store.createVoyage(name: "Northern pilot", route: .nordic, days: 4))
            XCTAssertTrue(store.applyPreset(.turnaround))
            let saved = store.active
            let dump = try await store.exportData()
            let book = try WakeTransferBook.decode(dump)
            XCTAssertEqual(book.voyages.count, 2)
            var impossible = saved
            impossible.cash = .max
            do {
                try await store.importBook(.init(schema: 3, activeID: saved.id, voyages: [impossible]))
                XCTFail("Unbalanced record was accepted")
            } catch { XCTAssertEqual(store.active, saved) }
            XCTAssertThrowsError(try WakeTransferBook.decode(Data("{}".utf8)))
            XCTAssertThrowsError(try WakeTransferBook(schema: 4, activeID: saved.id, voyages: [saved]).validate())
            try store.resetArchive()
            XCTAssertEqual(store.voyages.count, 1)
            XCTAssertNotEqual(store.active.id, saved.id)
            try await store.importBook(book)
            XCTAssertEqual(store.active, saved)
            XCTAssertEqual(store.voyages.count, 2)
            XCTAssertEqual(WakeLedgerStore(defaults: defaults, archiveURL: directory).active, saved)
            try store.resetArchive()
            let volumes = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            XCTAssertEqual(volumes.filter { UUID(uuidString: $0.lastPathComponent) != nil }.count, 1)
        }
    }

    @MainActor
    func testPreviousSaveCorruptionRescueAndUnwritableDestination() async throws {
        try await withArchive { defaults, directory in
            let store = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            let departure = store.active
            XCTAssertTrue(store.applyPreset(.seaDay))
            XCTAssertEqual(try store.previousRevision(), departure)
            try store.restoreRevision(departure)
            XCTAssertEqual(store.active, departure)
            XCTAssertTrue(store.applyPreset(.economy))
            let manifest = try Data(contentsOf: directory.appendingPathComponent("manifest.json"))
            let index = try JSONDecoder().decode(WakePassageRegister.self, from: manifest)
            let url = WakeVoyageArchive(defaults: defaults, directory: directory).recordURL(volume: index.volume, voyage: departure.id)
            let damaged = Data("damaged primary".utf8)
            try damaged.write(to: url)
            let recovered = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            XCTAssertEqual(recovered.active, departure)
            XCTAssertNotNil(recovered.storageNotice)
            XCTAssertTrue(recovered.restoredFromPrevious)
            try recovered.restoreRevision(try recovered.previousRevision())
            XCTAssertNil(WakeLedgerStore(defaults: defaults, archiveURL: directory).storageNotice)
            try damaged.write(to: url)
            try damaged.write(to: url.appendingPathExtension("previous"))
            let rescue = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            XCTAssertFalse(rescue.applyPreset(.balanced))
            XCTAssertNotNil(rescue.storageNotice)
            XCTAssertEqual(try Data(contentsOf: url), damaged)
            let invalidRoot = directory.appendingPathComponent("plain-file")
            try Data().write(to: invalidRoot)
            let blocked = WakeLedgerStore(defaults: defaults, archiveURL: invalidRoot)
            XCTAssertNotNil(blocked.storageNotice)
            XCTAssertFalse(blocked.createVoyage(name: "Cannot write", route: .aegean, days: 3))
        }
    }

    @MainActor
    func testVerifiedRevisionIsInvalidatedWhenDiskContentsChange() async throws {
        try await withArchive { defaults, location in
            let disk = WakeVoyageArchive(defaults: defaults, directory: location)
            let initial = WakeVoyage.embark(name: "Quay", route: .nordic, days: 7)
            let volume = UUID()
            let file = disk.recordURL(volume: volume, voyage: initial.id)
            try disk.saveVoyage(initial, volume: volume)
            var next = initial
            next.allocations = WakeServicePreset.economy.allocations
            try disk.saveVoyage(next, volume: volume)
            let damaged = Data("invalid overwritten file".utf8)
            try damaged.write(to: file)
            try disk.saveVoyage(next, volume: volume)
            XCTAssertEqual(try disk.previousVoyage(initial.id, volume: volume), initial)
            XCTAssertEqual(try disk.readVoyage(initial.id, volume: volume).0, next)
            let files = try FileManager.default.contentsOfDirectory(at: file.deletingLastPathComponent(), includingPropertiesForKeys: nil)
            let copy = try XCTUnwrap(files.first { $0.lastPathComponent.contains(".damaged-") })
            XCTAssertEqual(try Data(contentsOf: copy), damaged)
        }
    }

    @MainActor
    func testFailedEditKeepsLiveAndPersistedRevision() async throws {
        try await withArchive { defaults, directory in
            let store = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            let original = store.active
            let manifest = try Data(contentsOf: directory.appendingPathComponent("manifest.json"))
            let index = try JSONDecoder().decode(WakePassageRegister.self, from: manifest)
            let volume = directory.appendingPathComponent(index.volume.uuidString)
            let parked = directory.appendingPathComponent("parked-volume")
            let files = FileManager.default
            try files.moveItem(at: volume, to: parked)
            try Data().write(to: volume)
            XCTAssertFalse(store.applyPreset(.turnaround))
            XCTAssertEqual(store.active, original)
            XCTAssertFalse(store.canUndo)
            XCTAssertNotNil(store.storageNotice)
            try files.removeItem(at: volume)
            try files.moveItem(at: parked, to: volume)
            XCTAssertEqual(WakeLedgerStore(defaults: defaults, archiveURL: directory).active, original)
        }
    }

    @MainActor
    func testUnsupportedManifestSurvivesLaunchUntilExplicitReset() async throws {
        try await withArchive { defaults, directory in
            _ = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            let manifest = directory.appendingPathComponent("manifest.json")
            let future = Data(#"{"schema":999,"alternate":"future format"}"#.utf8)
            try future.write(to: manifest, options: .atomic)
            let rescue = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            XCTAssertNotNil(rescue.storageNotice)
            XCTAssertFalse(rescue.applyPreset(.balanced))
            XCTAssertEqual(try Data(contentsOf: manifest), future)
            try rescue.resetArchive()
            XCTAssertNil(rescue.storageNotice)
            XCTAssertTrue(rescue.applyPreset(.balanced))
            XCTAssertEqual(WakeLedgerStore(defaults: defaults, archiveURL: directory).active, rescue.active)
        }
    }

    @MainActor
    func testConcurrentResponseAttemptsWriteOneEntry() async throws {
        try await withArchive { defaults, directory in
            let store = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            let choice = try XCTUnwrap(store.active.pendingIncident?.options.last)
            let before = store.active
            let accepted = await withTaskGroup(of: Bool.self) { group in
                for _ in 0..<12 { group.addTask { await store.resolveIncident(choice.id) } }
                var count = 0
                for await result in group where result { count += 1 }
                return count
            }
            XCTAssertEqual(accepted, 1)
            XCTAssertEqual(store.active.history.count, before.history.count + 1)
            XCTAssertEqual(store.active.cash, before.cash - choice.cost)
        }
    }

    @MainActor
    func testIndexedDefaultsMigrateOnlyAfterEntireArchiveValidates() async throws {
        struct OldIndex: Encodable { let activeID: UUID; let tickets: [WakePassageTicket] }
        try await withArchive { defaults, directory in
            let a = WakeVoyage.embark(name: "Earlier passage", route: .adriatic, days: 5)
            let b = WakeVoyage.embark(name: "Later passage", route: .nordic, days: 8)
            let key = "wakeledger.passage-register.v2"
            let old = try JSONEncoder().encode(OldIndex(activeID: b.id, tickets: [WakePassageTicket(a), WakePassageTicket(b)]))
            defaults.set(old, forKey: key)
            defaults.set(try JSONEncoder().encode(a), forKey: "wakeledger.voyage.v2." + a.id.uuidString)
            let incomplete = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            XCTAssertNotNil(incomplete.storageNotice)
            XCTAssertFalse(incomplete.applyPreset(.economy))
            XCTAssertEqual(defaults.data(forKey: key), old)
            defaults.set(try JSONEncoder().encode(b), forKey: "wakeledger.voyage.v2." + b.id.uuidString)
            let migrated = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            XCTAssertNil(migrated.storageNotice)
            XCTAssertNil(defaults.data(forKey: key))
            XCTAssertEqual(migrated.active, b)
            migrated.selectVoyage(a.id)
            XCTAssertEqual(migrated.active, a)
        }
    }
}
