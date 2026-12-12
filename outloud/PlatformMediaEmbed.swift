import SwiftUI
import WebKit

/// Official player URLs stay usable when individual signed media links expire.
struct PlatformMediaEmbed: NSViewRepresentable {
    let url: URL
    var onReady: () -> Void = {}
    var onFailure: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        // The view is mounted only after the native Play button is pressed.
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(context.coordinator, name: "outloudPlayback")
        config.userContentController.addUserScript(WKUserScript(source: Self.playbackObserver,
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.onReady = onReady
        context.coordinator.onFailure = onFailure
        guard context.coordinator.loadedURL != url else { return }
        // Load the official player as the main document. A local HTML wrapper
        // gives TikTok a cross-origin iframe and can suppress in-app playback.
        context.coordinator.loadedURL = url
        view.load(URLRequest(url: url, timeoutInterval: 12))
    }

    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        view.stopLoading()
        view.configuration.userContentController.removeScriptMessageHandler(forName: "outloudPlayback")
        view.navigationDelegate = nil
    }

    private static let playbackObserver = """
        const post = state => window.webkit.messageHandlers.outloudPlayback.postMessage(state);
        addEventListener("message", event => {
            if (event.origin !== location.origin || !event.data?.["x-tiktok-player"]) return;
            if (event.data.type === "onPlayerReady") post("ready");
            if (event.data.type === "onPlayerError" && event.data.value?.errorCode !== 3002) post("failed");
        });
        addEventListener("loadedmetadata", event => {
            if (event.target instanceof HTMLVideoElement) post("ready");
        }, true);
        addEventListener("error", event => {
            if (event.target instanceof HTMLVideoElement && event.target.error?.code !== 1) post("failed");
        }, true);
        """

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var onReady: () -> Void = {}
        var onFailure: () -> Void = {}
        var loadedURL: URL?

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            let origin = message.frameInfo.securityOrigin
            guard message.frameInfo.isMainFrame, origin.protocol == "https", origin.host == loadedURL?.host,
                  let state = message.body as? String else { return }
            if state == "ready" { onReady() }
            if state == "failed" { onFailure() }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { onFailure() }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { onFailure() }
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if response.isForMainFrame, let http = response.response as? HTTPURLResponse, http.statusCode >= 400 {
                onFailure()
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let target = action.request.url else { decisionHandler(.cancel); return }
            if action.navigationType == .linkActivated {
                if target.scheme == "https", ["www.tiktok.com", "www.instagram.com"].contains(target.host ?? "") {
                    NSWorkspace.shared.open(target)
                }
                decisionHandler(.cancel); return
            }
            if action.targetFrame?.isMainFrame == true, target.host != loadedURL?.host {
                decisionHandler(.cancel); return
            }
            decisionHandler(.allow)
        }
    }

    static func instagramURL(_ original: String?) -> URL? {
        guard let original, let source = URL(string: original), source.scheme == "https",
              ["instagram.com", "www.instagram.com"].contains(source.host ?? ""), source.user == nil, source.password == nil,
              source.port == nil else { return nil }
        let path = source.path.split(separator: "/")
        guard path.count == 2, ["p", "reel", "tv"].contains(String(path[0])),
              path[1].range(of: "^[A-Za-z0-9_-]{3,80}$", options: .regularExpression) != nil else { return nil }
        return URL(string: "https://www.instagram.com/\(path[0])/\(path[1])/embed/")
    }
    static func tiktokURL(_ original: String?, controls: Bool, autoplay: Bool = false) -> URL? {
        guard let original, let source = URL(string: original), source.scheme == "https",
              ["tiktok.com", "www.tiktok.com"].contains(source.host ?? ""), source.user == nil, source.password == nil,
              source.port == nil else { return nil }
        let path = source.path.split(separator: "/")
        guard path.count == 3, path[0].hasPrefix("@"), path[1] == "video",
              (10...25).contains(path[2].count), path[2].allSatisfy(\.isNumber) else { return nil }
        var url = URLComponents(string: "https://www.tiktok.com/player/v1/\(path[2])")!
        url.queryItems = [URLQueryItem(name: "autoplay", value: autoplay ? "1" : "0"), URLQueryItem(name: "loop", value: "0"),
            URLQueryItem(name: "controls", value: controls ? "1" : "0"), URLQueryItem(name: "description", value: "0"),
            URLQueryItem(name: "music_info", value: "0"), URLQueryItem(name: "rel", value: "0")]
        return url.url
    }
}
