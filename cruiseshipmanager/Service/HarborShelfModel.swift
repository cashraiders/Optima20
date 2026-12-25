import Foundation
import Combine
import Network

/// Repository for opt-in public editions. A verified replacement is committed only by the newest request.
@MainActor
final class HarborShelfModel: ObservableObject {
    static let publishedOrigin = "https://manager.cruiseshipmanager.app"

    @Published private(set) var guide: HarborEdition?
    @Published private(set) var savedSite = ""
    @Published private(set) var downloaded: Date?
    @Published private(set) var networkNote: String?
    private(set) var reader: HarborFeedReader

    private struct SavedEdition: Codable {
        let site: String
        let downloaded: Date
        let data: Data
        // Missing metadata is accepted for the original onboard schema.
        let digest: String?
        let etag: String?
        let schemaVersion: Int?
    }

    private let storage: UserDefaults
    private let onboard: HarborEdition?
    private let editionKey = "wake.port-directory.edition.v1"
    private var etag: String?
    private var generation = UUID()
    private var pending: UUID?

    init(storage: UserDefaults = .standard, bundle: Bundle = .main, reader: HarborFeedReader = HarborFeedReader()) {
        self.storage = storage
        self.reader = reader
        let url = bundle.url(forResource: "HarborDirectory", withExtension: "json")
            ?? bundle.url(forResource: "HarborDirectory", withExtension: "json", subdirectory: "Service")
        self.onboard = url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? HarborEdition.decodeDeskNotes($0) }
        self.guide = onboard
        for key in [editionKey, editionKey + ".backup"] {
            guard let data = storage.data(forKey: key) else { continue }
            guard let saved = try? JSONDecoder().decode(SavedEdition.self, from: data),
                  saved.schemaVersion == nil || saved.schemaVersion == 1,
                  (saved.schemaVersion == nil && saved.digest == nil) || saved.digest == HarborIntegrity.digest(saved.data),
                  let origin = try? HarborServiceOrigin(address: saved.site),
                  let edition = try? HarborEdition.decodeDeskNotes(saved.data) else {
                networkNote = "The saved edition was damaged. An available local edition has been restored."
                continue
            }
            guide = edition
            etag = saved.etag
            savedSite = origin.base.absoluteString
            downloaded = saved.downloaded
            if key != editionKey { storage.set(data, forKey: editionKey) }
            break
        }
    }

    func installHostEdition(_ address: String) async throws {
        let origin = try HarborServiceOrigin(address: address)
        let token = UUID()
        generation = token
        pending = token
        defer { if pending == token { pending = nil } }
        let previousTag = savedSite == origin.base.absoluteString ? etag : nil
        let response = try await reader.retrieveDeskNotes(from: origin, etag: previousTag)
        try Task.checkCancellation()
        guard token == generation else { throw CancellationError() }
        switch response {
        case .unchanged:
            networkNote = "The saved directory is up to date."
        case let .updated(edition, data, tag):
            let record = SavedEdition(site: origin.base.absoluteString, downloaded: Date(), data: data,
                                      digest: HarborIntegrity.digest(data), etag: tag, schemaVersion: 1)
            let encoded = try JSONEncoder().encode(record)
            if let prior = storage.data(forKey: editionKey) { storage.set(prior, forKey: editionKey + ".backup") }
            storage.set(encoded, forKey: editionKey)
            guide = edition
            savedSite = record.site
            downloaded = record.downloaded
            etag = tag
            networkNote = "Edition " + edition.edition + " is available offline."
        }
    }

    func restoreOnboardEdition() {
        generation = UUID()
        pending = nil
        storage.removeObject(forKey: editionKey)
        storage.removeObject(forKey: editionKey + ".backup")
        guide = onboard
        savedSite = ""
        downloaded = nil
        etag = nil
        networkNote = nil
    }

    func observeConnectivity() async {
        if ProcessInfo.processInfo.environment["WAKE_TEST_RUN"] == nil {
            await connectPublishedHost()
        }
        let monitor = NWPathMonitor()
        let stream = AsyncStream<Bool> { continuation in
            monitor.pathUpdateHandler = { path in continuation.yield(path.status == .satisfied) }
            continuation.onTermination = { _ in
                monitor.pathUpdateHandler = nil
                monitor.cancel()
            }
            monitor.start(queue: DispatchQueue(label: "wake.directory.connectivity"))
        }
        await syncWhenReachable(stream)
    }

    func connectPublishedHost() async {
        let address = savedSite.isEmpty ? Self.publishedOrigin : savedSite
        do { try await installHostEdition(address) }
        catch is CancellationError { return }
        catch { networkNote = "The service is unreachable. The onboard directory is available offline." }
    }

    /// Keep disconnection edges even when a previous revalidation is still finishing.
    func syncWhenReachable(_ stream: AsyncStream<Bool>) async {
        var previous: Bool?
        for await connected in stream {
            defer { previous = connected }
            guard connected, previous != true, pending == nil else { continue }
            let address = savedSite.isEmpty ? Self.publishedOrigin : savedSite
            if savedSite.isEmpty, ProcessInfo.processInfo.environment["WAKE_TEST_RUN"] != nil { continue }
            do { try await installHostEdition(address) }
            catch is CancellationError { continue }
            catch { networkNote = "The service is unreachable. The saved directory is available offline." }
        }
    }
}
