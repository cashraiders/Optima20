import Foundation
import SwiftUI

enum KeelLaneState: Equatable {
    case keelLocalLane
    case keelExternalLane(URL)
    case keelWarmupLane
}

@MainActor
public struct KeelPortalShell<Content: View, Loader: View>: View {
    private let loader: Loader
    private let content: Content
    @StateObject private var laneDirector: KeelFlowDirector

    public init(
        loader: Loader,
        @ViewBuilder content: () -> Content
    ) {
        self.loader = loader
        self.content = content()
        _laneDirector = StateObject(wrappedValue: KeelFlowDirector())
    }

    public var body: some View {
        ZStack {
            switch laneDirector.activeSurface {
            case .keelLocalLane:
                content
            case .keelExternalLane(let url):
                KeelViewportBridge(url: url.absoluteString)
            case .keelWarmupLane:
                loader
            }
        }
        .task { await laneDirector.keelResolveRemoteFlowSurface() }
    }
}
