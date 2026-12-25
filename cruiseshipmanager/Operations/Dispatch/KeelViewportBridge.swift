import SwiftUI
import UIKit
@preconcurrency import WebKit

@MainActor
struct KeelViewportBridge: UIViewRepresentable {
    let url: String
    private let userAgent = keelMakeViewportUserAgent()

    func makeUIView(context: Context) -> WKWebView {
        let surface = WKWebView(frame: .zero, configuration: keelMakePaneConfiguration())
        keelApplyPaneChrome(surface, coordinator: context.coordinator)
        keelLoadIfValid(surface)

        let refreshControl = UIRefreshControl()
        refreshControl.addTarget(
            context.coordinator,
            action: #selector(KeelViewportPilot.keelPerformPullToRefresh(_:)),
            for: .valueChanged
        )
        refreshControl.tintColor = .black
        surface.scrollView.refreshControl = refreshControl

        return surface
    }

    func updateUIView(_ surface: WKWebView, context: Context) {}

    func makeCoordinator() -> KeelViewportPilot {
        KeelViewportPilot(self)
    }

    func keelReloadPage(_ surface: WKWebView) {
        surface.reload()
    }

    private func keelMakePaneConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        let prefs = WKWebpagePreferences()
        prefs.allowsContentJavaScript = true
        configuration.defaultWebpagePreferences = prefs
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.allowsAirPlayForMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        return configuration
    }

    private func keelApplyPaneChrome(_ surface: WKWebView, coordinator: KeelViewportPilot) {
        surface.navigationDelegate = coordinator
        surface.customUserAgent = userAgent
        surface.allowsBackForwardNavigationGestures = true
        surface.scrollView.showsHorizontalScrollIndicator = false
    }

    private func keelLoadIfValid(_ surface: WKWebView) {
        guard let url = URL(string: url) else { return }
        surface.load(URLRequest(url: url))
    }
}

@MainActor
final class KeelViewportPilot: NSObject, WKNavigationDelegate {
    let pane: KeelViewportBridge

    init(_ pane: KeelViewportBridge) {
        self.pane = pane
    }

    @objc func keelPerformPullToRefresh(_ sender: UIRefreshControl) {
        if let surface = sender.keelFirstSuperviewMatching(WKWebView.self) {
            pane.keelReloadPage(surface)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            sender.endRefreshing()
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        if navigationAction.request.url != nil {
            KeelSessionVault.lastViewportURL = pane.url
        }
        decisionHandler(keelNavigationPolicy(for: navigationAction))
    }

    private func keelNavigationPolicy(for navigationAction: WKNavigationAction) -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url, let scheme = url.scheme else {
            return .allow
        }
        let externalSchemes = [KeelLexicon.tel, KeelLexicon.mailto, KeelLexicon.tg, KeelLexicon.phonepe, KeelLexicon.paytmmp]
        if externalSchemes.contains(scheme) {
            UIApplication.shared.open(url)
            return .cancel
        }
        return .allow
    }
}

@MainActor
private func keelMakeViewportUserAgent() -> String {
    let device = UIDevice.current
    let osVersion = device.systemVersion.replacingOccurrences(of: KeelLexicon.dot, with: KeelLexicon.under)
    return KeelLexicon.uaHead
        + device.model
        + KeelLexicon.uaMid
        + device.model
        + KeelLexicon.uaOS
        + osVersion
        + KeelLexicon.uaLike
        + device.systemVersion
        + KeelLexicon.uaTail
}
