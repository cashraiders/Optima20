import Foundation

struct WakePassageRegister: Codable {
    let schema: Int
    let volume: UUID
    var activeID: UUID
    var tickets: [WakePassageTicket]
}

enum WakeArchiveFault: LocalizedError {
    case unsupported, invalid, unavailable, oversized, busy, changed
    case damagedVoyage(String)
    var errorDescription: String? {
        switch self {
        case .unsupported: "This archive uses a different format. Keep the original file and open it with a compatible version."
        case .invalid: "The voyage archive contains damaged or inconsistent records."
        case .unavailable: "The archive could not be saved. Check available storage and try again."
        case .oversized: "Choose an archive of 32 MB or less with at most 2,000 voyages."
        case .busy: "Another archive operation is in progress."
        case .changed: "The voyage changed during the operation. Please try again."
        case .damagedVoyage(let name): "The latest save of " + name + " is damaged. Open that voyage and restore its previous save before exporting."
        }
    }
}

/// Portable, versioned backup. Validation runs before any imported record can become active.
struct WakeTransferBook: Codable {
    let schema: Int
    let activeID: UUID
    let voyages: [WakeVoyage]

    func validate() throws {
        guard schema == 3 else { throw WakeArchiveFault.unsupported }
        guard !voyages.isEmpty, voyages.count <= 2_000 else { throw WakeArchiveFault.oversized }
        guard Set(voyages.map(\.id)).count == voyages.count, voyages.contains(where: { $0.id == activeID }) else {
            throw WakeArchiveFault.invalid
        }
        try voyages.forEach { try $0.validateRecord() }
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= WakeVoyageArchive.byteLimit else { throw WakeArchiveFault.oversized }
        let book = try JSONDecoder().decode(Self.self, from: data)
        try book.validate()
        return book
    }
}

extension WakeVoyage {
    static func validPlan(_ plan: [WakeDepartment: WakeAllocation]) -> Bool {
        guard plan.count == WakeDepartment.allCases.count, plan.values.allSatisfy({
            (0...12).contains($0.crew) && (0...2_000).contains($0.budget) && $0.budget.isMultiple(of: 50)
        }) else { return false }
        return plan.values.reduce(0) { $0 + $1.crew } <= 28 && plan.values.reduce(0) { $0 + $1.budget } <= 4_000
    }

    func validateRecord() throws {
        guard (3...14).contains(days), (1...days).contains(day), (0...days * 4_000).contains(cash),
              (0...100).contains(mood), !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.count <= 64, Self.validPlan(allocations), savedPlan.map(Self.validPlan) ?? true,
              serviceStrain?.values.allSatisfy({ (0...3).contains($0) }) ?? true,
              !history.isEmpty, history.count <= days * 2 + 2, history.first?.kind == .opening,
              history.allSatisfy({ (1...day).contains($0.day) && (-56_000...0).contains($0.cashDelta)
                  && (-100...100).contains($0.moodDelta) && (1...256).contains($0.title.count) && ($0.detail.count <= ($0.kind == .watch ? 4_096 : 2_048)) }),
              Set(history.map(\.id)).count == history.count,
              history.map(\.day) == history.map(\.day).sorted(),
              history.filter({ $0.kind == .watch }).count == (isComplete ? days : day - 1),
              days * 4_000 + history.reduce(0, { $0 + $1.cashDelta }) == cash,
              82 + history.reduce(0, { $0 + $1.moodDelta }) == mood,
              !isComplete || (day == days && pendingIncident == nil && history.last?.kind == .completion)
        else { throw WakeArchiveFault.invalid }
        let watches = history.filter { $0.kind == .watch }.map(\.day)
        let expected = Array(1..<(1 + (isComplete ? days : day - 1)))
        let responses = history.filter { $0.kind == .incident }.map(\.day)
        guard watches == expected, Set(responses).count == responses.count,
              history.filter({ $0.kind == .opening }).count == 1,
              history.filter({ $0.kind == .completion }).count == (isComplete ? 1 : 0),
              presentedIncidents.count <= days, presentedIncidents.allSatisfy({ (1...128).contains($0.count) })
        else { throw WakeArchiveFault.invalid }
        try checkOffices()
        try charter?.validate(self)
        var balance = days * 4_000, sentiment = 82
        for line in history {
            balance += line.cashDelta
            sentiment += line.moodDelta
            guard balance >= 0, (0...100).contains(sentiment) else { throw WakeArchiveFault.invalid }
        }
        if let incident = pendingIncident {
            guard (1...128).contains(incident.id.count), (1...256).contains(incident.title.count), incident.detail.count <= 2_048,
                  !responses.contains(day), incident.options.count == 3,
                  Set(incident.options.map(\.id)).count == 3, incident.options.contains(where: { $0.cost == 0 }),
                  incident.options.allSatisfy({ $0.id.hasPrefix(incident.id + ".") && (0...56_000).contains($0.cost)
                      && (-100...100).contains($0.moodDelta) && $0.id.count <= 160 && (1...256).contains($0.title.count)
                      && $0.report.count <= 2_048 && $0.detail.count <= 2_048 }) else { throw WakeArchiveFault.invalid }
        }
    }
}

/// The manifest is the commit point for bulk changes. Each watch edit touches only its voyage.
/// An existing, verified primary becomes the previous revision before its successor is swapped in atomically.
struct WakeVoyageArchive {
    static let byteLimit = 32 * 1_024 * 1_024
    // Archive copies can serve background work. Keep one verified revision across copies.
    // Never use this in place of reading the actual file or writing its backup.
    private final class VerifiedRevision: @unchecked Sendable {
        let lock = NSLock()
        var saved: (path: URL, bytes: Data)?
    }
    private let verified = VerifiedRevision()
    let root: URL
    let defaults: UserDefaults
    private var manifest: URL { root.appendingPathComponent("manifest.json") }

    init(defaults: UserDefaults, directory: URL?) {
        self.defaults = defaults
        if let directory { root = directory }
        else if defaults === UserDefaults.standard {
            root = URL.applicationSupportDirectory.appendingPathComponent("WakeLedger", isDirectory: true)
        } else {
            let key = "wakeledger.isolated-directory"
            let id = defaults.string(forKey: key).flatMap(UUID.init(uuidString:)) ?? UUID()
            defaults.set(id.uuidString, forKey: key)
            root = FileManager.default.temporaryDirectory.appendingPathComponent("WakeLedger-" + id.uuidString, isDirectory: true)
        }
    }

    private func volume(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    func recordURL(volume id: UUID, voyage: UUID) -> URL { volume(id).appendingPathComponent(voyage.uuidString + ".json") }

    private func read<T>(_ url: URL, check: (Data) throws -> T) throws -> (T, Bool) {
        do { return (try check(Data(contentsOf: url)), false) }
        catch WakeArchiveFault.unsupported { throw WakeArchiveFault.unsupported }
        catch {
            let backup = url.appendingPathExtension("previous")
            return (try check(Data(contentsOf: backup)), true)
        }
    }

    private func commit(_ data: Data, to url: URL, allowReplacement: Bool = false, validate: (Data) throws -> Void) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let backup = url.appendingPathExtension("previous")
        if FileManager.default.fileExists(atPath: url.path) {
            let original = try Data(contentsOf: url)
            var usable = true
            do { try validate(original) }
            catch WakeArchiveFault.unsupported where !allowReplacement { throw WakeArchiveFault.unsupported }
            catch {
                usable = false
                try original.write(to: url.appendingPathExtension("damaged-" + UUID().uuidString), options: .atomic)
            }
            if usable { try original.write(to: backup, options: .atomic) }
        } else if !FileManager.default.fileExists(atPath: backup.path) {
            try data.write(to: backup, options: .atomic)
            do { try data.write(to: url, options: .atomic) }
            catch {
                try? FileManager.default.removeItem(at: backup)
                throw error
            }
            return
        }
        try data.write(to: url, options: .atomic)
    }

    private func decodeRegister(_ data: Data) throws -> WakePassageRegister {
        struct Header: Decodable { let schema: Int }
        guard try JSONDecoder().decode(Header.self, from: data).schema == 3 else { throw WakeArchiveFault.unsupported }
        let value = try JSONDecoder().decode(WakePassageRegister.self, from: data)
        guard value.schema == 3 else { throw WakeArchiveFault.unsupported }
        guard (1...2_000).contains(value.tickets.count), Set(value.tickets.map(\.id)).count == value.tickets.count,
              value.tickets.contains(where: { $0.id == value.activeID }) else { throw WakeArchiveFault.invalid }
        return value
    }

    private func decodeVoyage(_ data: Data, id: UUID) throws -> WakeVoyage {
        let voyage = try JSONDecoder().decode(WakeVoyage.self, from: data)
        guard voyage.id == id else { throw WakeArchiveFault.invalid }
        try voyage.validateRecord()
        return voyage
    }

    func readVoyage(_ id: UUID, volume: UUID) throws -> (WakeVoyage, Bool) {
        try read(recordURL(volume: volume, voyage: id)) { try decodeVoyage($0, id: id) }
    }

    func previousVoyage(_ id: UUID, volume: UUID) throws -> WakeVoyage {
        let path = recordURL(volume: volume, voyage: id).appendingPathExtension("previous")
        return try decodeVoyage(Data(contentsOf: path), id: id)
    }

    func saveVoyage(_ voyage: WakeVoyage, volume: UUID) throws {
        try voyage.validateRecord()
        let path = recordURL(volume: volume, voyage: voyage.id)
        let data = try JSONEncoder().encode(voyage)
        try commit(data, to: path) { original in
            let unchanged = verified.lock.withLock {
                verified.saved?.path == path && verified.saved?.bytes == original
            }
            if !unchanged { _ = try decodeVoyage(original, id: voyage.id) }
        }
        verified.lock.withLock { verified.saved = (path, data) }
    }

    func saveRegister(_ register: WakePassageRegister, allowReplacement: Bool = false) throws {
        try commit(JSONEncoder().encode(register), to: manifest, allowReplacement: allowReplacement) { _ = try decodeRegister($0) }
    }

    func open() throws -> (WakePassageRegister, WakeVoyage, Bool)? {
        let fm = FileManager.default
        if fm.fileExists(atPath: manifest.path) || fm.fileExists(atPath: manifest.appendingPathExtension("previous").path) {
            let (register, repairedIndex) = try read(manifest, check: decodeRegister)
            let (active, repairedVoyage) = try readVoyage(register.activeID, volume: register.volume)
            return (register, active, repairedIndex || repairedVoyage)
        }
        // Decode every legacy record before publishing the new manifest. Partial migrations leave the source intact.
        struct LegacyIndex: Decodable { let activeID: UUID; let tickets: [WakePassageTicket] }
        struct LegacyBook: Decodable { let activeID: UUID; let voyages: [WakeVoyage] }
        let converted: WakeTransferBook
        if let data = defaults.data(forKey: "wakeledger.passage-register.v2") {
            let register = try JSONDecoder().decode(LegacyIndex.self, from: data)
            let voyages = try register.tickets.map { ticket in
                guard let raw = defaults.data(forKey: "wakeledger.voyage.v2." + ticket.id.uuidString) else { throw WakeArchiveFault.invalid }
                return try decodeVoyage(raw, id: ticket.id)
            }
            converted = WakeTransferBook(schema: 3, activeID: register.activeID, voyages: voyages)
        } else if let data = defaults.data(forKey: "wakeledger.voyage-book.v1") {
            let book = try JSONDecoder().decode(LegacyBook.self, from: data)
            converted = WakeTransferBook(schema: 3, activeID: book.activeID, voyages: book.voyages)
        } else {
            // Records without a manifest require deliberate recovery. Do not mask them with a fresh sample.
            if fm.fileExists(atPath: root.path) {
                let files = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
                if files.contains(where: { UUID(uuidString: $0.lastPathComponent) != nil }) { throw WakeArchiveFault.invalid }
            }
            return nil
        }
        let restored = try install(converted)
        for voyage in converted.voyages { defaults.removeObject(forKey: "wakeledger.voyage.v2." + voyage.id.uuidString) }
        defaults.removeObject(forKey: "wakeledger.passage-register.v2")
        defaults.removeObject(forKey: "wakeledger.voyage-book.v1")
        return (restored, converted.voyages.first { $0.id == converted.activeID }!, false)
    }

    /// Build a separate volume first. A failed import keeps the complete original manifest and data.
    func install(_ book: WakeTransferBook, allowReplacement: Bool = false) throws -> WakePassageRegister {
        try book.validate()
        let register = WakePassageRegister(schema: 3, volume: UUID(), activeID: book.activeID,
                                           tickets: book.voyages.map(WakePassageTicket.init))
        do {
            for voyage in book.voyages {
                try Task.checkCancellation()
                try saveVoyage(voyage, volume: register.volume)
            }
            try saveRegister(register, allowReplacement: allowReplacement)
        } catch {
            try? FileManager.default.removeItem(at: volume(register.volume))
            throw error
        }
        return register
    }

    func transfer(_ register: WakePassageRegister) throws -> Data {
        // Encode one validated record at a time. Even an oversized export never materializes
        // a second array containing every voyage, crew member and watch in the archive.
        var data = Data("{\"schema\":3,\"activeID\":\"\(register.activeID.uuidString)\",\"voyages\":[".utf8)
        let encoder = JSONEncoder()
        for (index, ticket) in register.tickets.enumerated() {
            try Task.checkCancellation()
            let (voyage, usedPreviousRevision) = try readVoyage(ticket.id, volume: register.volume)
            guard !usedPreviousRevision else { throw WakeArchiveFault.damagedVoyage(ticket.name) }
            let record = try encoder.encode(voyage)
            if index > 0 { data.append(0x2c) }
            guard record.count <= Self.byteLimit - data.count - 2 else { throw WakeArchiveFault.oversized }
            data.append(record)
        }
        data.append(contentsOf: "]}".utf8)
        return data
    }

    /// Explicit confirmed erasure also removes previous revisions and interrupted migration remnants.
    func purgeOtherVolumes(keeping register: WakePassageRegister) throws {
        try JSONEncoder().encode(register).write(to: manifest.appendingPathExtension("previous"), options: .atomic)
        let fm = FileManager.default
        for url in try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            let name = url.lastPathComponent
            if (UUID(uuidString: name) != nil && name != register.volume.uuidString) || name.hasPrefix("manifest.json.damaged-") {
                try fm.removeItem(at: url)
            }
        }
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("wakeledger.voyage.v2.")
            || ["wakeledger.passage-register.v2", "wakeledger.voyage-book.v1"].contains(key) {
            defaults.removeObject(forKey: key)
        }
    }
}
