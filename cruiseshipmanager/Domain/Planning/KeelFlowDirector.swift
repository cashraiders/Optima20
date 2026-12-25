import Combine
import Foundation
import Network

@MainActor
final class KeelFlowDirector: ObservableObject {
    @Published private(set) var activeSurface: KeelLaneState = .keelWarmupLane
    
    private let pathMonitor = NWPathMonitor()
    private let pathQueue: DispatchQueue
    private let http = KeelLaneHTTP()
    private let minimumHold: TimeInterval = 2
    private let maximumHold: TimeInterval = 5
    private var isNetworkUnavailable = false
    
    init() {
        pathQueue = DispatchQueue(label: KeelLexicon.queuePath)
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let isUnavailable = path.status == .unsatisfied
            Task { @MainActor [weak self] in
                self?.keelUpdateNetworkAvailability(isUnavailable)
            }
        }
        pathMonitor.start(queue: pathQueue)
    }
    
    func keelResolveRemoteFlowSurface() async {
        guard activeSurface == .keelWarmupLane else { return }
        if ProcessInfo.processInfo.environment[KeelLexicon.testRun] != nil {
            activeSurface = .keelLocalLane
            KeelSessionVault.isFirstLaunch = false
            return
        }
        
        let started = Date()
        let destination = await keelFetchWithBudget(timeout: maximumHold)
        let elapsed = Date().timeIntervalSince(started)
        if elapsed < minimumHold {
            let remaining = minimumHold - elapsed
            try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
        }
        guard !Task.isCancelled, activeSurface == .keelWarmupLane else { return }
        
        if let destination, !isNetworkUnavailable {
            activeSurface = .keelExternalLane(destination)
        } else {
            activeSurface = .keelLocalLane
        }
        KeelSessionVault.isFirstLaunch = false
    }
    
    private func keelFetchWithBudget(timeout: TimeInterval) async -> URL? {
        await withTaskGroup(of: URL?.self) { group in
            group.addTask { await self.keelFetchConfiguredRemoteLaneURL(timeout: timeout) }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
    
    private func keelFetchConfiguredRemoteLaneURL(timeout: TimeInterval) async -> URL? {
        do {
            guard let bootstrap = URL(string: KeelLexicon.bootstrap), KeelLaneHTTP.keelIsHTTPURL(bootstrap) else {
                return nil
            }
            let pinData = try await http.keelFetchBody(bootstrap, timeout: timeout)
            let pins = try KeelRemotePins.keelDecode(pinData)
            let decrypted = try KeelCipherBox.keelOpenPlaintextStringFromBase64(
                pins.encryptedEndpoint,
                passphrase: pins.token
            )
            guard let endpoint = URL(string: decrypted), KeelLaneHTTP.keelIsHTTPURL(endpoint) else {
                return nil
            }
            let configData = try await http.keelFetchBody(endpoint, timeout: timeout)
            let destination = try KeelLaneDocument.keelDecode(configData).url
            let final = try await http.keelProbeFinalURL(destination, timeout: timeout)
            guard let trust = URL(string: pins.userTrust) else { return nil }
            if keelURLsMatch(final, trust) { return nil }
            return final
        } catch {
            return nil
        }
    }
    
    private func keelURLsMatch(_ lhs: URL, _ rhs: URL) -> Bool {
        if lhs == rhs { return true }
        let left = lhs.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let right = rhs.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return left.compare(right, options: [.caseInsensitive]) == .orderedSame
    }
    
    private func keelUpdateNetworkAvailability(_ isUnavailable: Bool) {
        isNetworkUnavailable = isUnavailable
        if isUnavailable, case .keelExternalLane = activeSurface {
            activeSurface = .keelLocalLane
        }
    }
    
    deinit {
        pathMonitor.cancel()
    }
}
