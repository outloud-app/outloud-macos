import SwiftUI
import WebKit

/// The original platform can supply the video stream when it has no standalone URL.
struct PlatformMediaEmbed: NSViewRepresentable {
    let url: URL
    let platform: Platform
    let publicationID: String
    let onReady: (_ ratio: CGFloat) -> Void
    let onFailure: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = []
        let content = config.userContentController
        content.add(context.coordinator, contentWorld: .defaultClient, name: "outloudPlayback")
        content.addUserScript(WKUserScript(source: playbackScript, injectionTime: .atDocumentStart,
                                           forMainFrameOnly: true, in: .defaultClient))
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 360, height: 480), configuration: config)
        view.navigationDelegate = context.coordinator
        view.underPageBackgroundColor = .black
        context.coordinator.url = url
        context.coordinator.onReady = onReady
        context.coordinator.onFailure = onFailure
        view.load(URLRequest(url: url, timeoutInterval: 14))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.onReady = onReady
        context.coordinator.onFailure = onFailure
    }

    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.onReady = nil
        coordinator.onFailure = nil
        view.navigationDelegate = nil
        view.pauseAllMediaPlayback(completionHandler: nil)
        view.stopLoading()
        view.configuration.userContentController.removeScriptMessageHandler(forName: "outloudPlayback", contentWorld: .defaultClient)
        view.loadHTMLString("", baseURL: nil)
    }

    private var playbackScript: String {
        // TikTok preloads neighboring posts. Select only the requested video.
        let target = platform == .tiktok ? """
            document.querySelector('[id^="xgwrapper-"][id$="-\(publicationID)"] video')
            """ : "document.querySelector('video')"
        return """
            (() => {
                const send = value => webkit.messageHandlers.outloudPlayback.postMessage(value);
                const style = document.createElement('style');
                style.textContent = `
                    html, body { background: #000 !important; }
                    body, body * { visibility: hidden !important; }
                    body [data-outloud-video-host], body [data-outloud-video] {
                        visibility: visible !important; pointer-events: auto !important;
                        position: fixed !important; inset: 0 !important;
                        width: 100vw !important; height: 100vh !important;
                        max-width: none !important; max-height: none !important;
                        margin: 0 !important; object-fit: contain !important; transform: none !important;
                        opacity: 1 !important; z-index: 2147483647 !important; background: #000 !important;
                    }
                    html[data-outloud-playing], html[data-outloud-playing] body {
                        overflow: hidden !important; overscroll-behavior: none !important;
                    }
                `;
                let current, host, announced = false, lastAttempt = 0, activatedPlay = false;
                const show = v => {
                    if (announced || v !== current || v.videoWidth === 0 || v.videoHeight === 0 ||
                        !(v.readyState >= 2 && v.currentTime > 0)) return;
                    if (!host) {
                        host = document.createElement('div');
                        host.setAttribute('data-outloud-video-host', '');
                        document.body.append(host);
                        v.setAttribute('data-outloud-video', '');
                        host.append(v);
                        v.controls = true;
                        v.playsInline = true;
                        document.documentElement.setAttribute('data-outloud-playing', '');
                        return;
                    }
                    if (getComputedStyle(document.body).visibility !== 'hidden' ||
                        getComputedStyle(v).position !== 'fixed') {
                        send('failed');
                        clearInterval(timer);
                        return;
                    }
                    announced = true;
                    clearInterval(timer);
                    send(v.videoWidth / v.videoHeight);
                };
                const tick = () => {
                    if (!style.isConnected && document.documentElement) document.documentElement.append(style);
                    const v = host ? host.querySelector('video') : \(target);
                    if (!v) {
                        if (\(platform == .x ? "true" : "false") && !activatedPlay) {
                            const play = document.querySelector('button[aria-label^="Play Video"], button[data-testid="playButton"]');
                            if (play) { activatedPlay = true; play.click(); }
                        }
                        return;
                    }
                    if (current !== v) {
                        if (current) {
                            current.pause();
                            current.removeAttribute('data-outloud-video');
                            send('failed');
                            clearInterval(timer);
                            return;
                        }
                        current = v;
                        v.addEventListener('error', () => send('failed'), { once: true });
                    }
                    if (!announced && v.paused && v.currentSrc && performance.now() - lastAttempt > 400) {
                        lastAttempt = performance.now();
                        v.play().catch(() => {});
                    }
                    show(v);
                };
                document.addEventListener('play', event => {
                    if (host && event.target instanceof HTMLVideoElement && event.target !== current) event.target.pause();
                }, true);
                const timer = setInterval(tick, 100);
                document.addEventListener('DOMContentLoaded', tick, { once: true });
                addEventListener('pagehide', () => clearInterval(timer), { once: true });
                tick();
            })();
            """
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var url: URL?
        var onReady: ((CGFloat) -> Void)?
        var onFailure: (() -> Void)?

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            let origin = message.frameInfo.securityOrigin
            guard message.frameInfo.isMainFrame, origin.protocol == "https", origin.host == url?.host else { return }
            if let ratio = message.body as? Double, ratio.isFinite, (0.1...10).contains(ratio) {
                onReady?(CGFloat(ratio))
            } else if message.body as? String == "failed" {
                onFailure?()
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { onFailure?() }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { onFailure?() }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { onFailure?() }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if response.isForMainFrame, let http = response.response as? HTTPURLResponse, http.statusCode >= 400 {
                onFailure?()
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard action.navigationType != .linkActivated, let frame = action.targetFrame else {
                decisionHandler(.cancel); return
            }
            if frame.isMainFrame {
                guard let target = action.request.url, target.scheme == "https", target.host == url?.host,
                      target.path == url?.path, target.query == url?.query else {
                    onFailure?()
                    decisionHandler(.cancel); return
                }
            }
            decisionHandler(.allow)
        }
    }

    static func xURL(_ original: String?) -> URL? {
        guard let original = publicPostURL(original, platform: .x),
              let id = original.path.split(separator: "/").last else { return nil }
        return URL(string: "https://platform.twitter.com/embed/Tweet.html?id=\(id)&dnt=true&hideConversation=true")
    }

    static func publicPostURL(_ original: String?, platform: Platform) -> URL? {
        guard let original, let source = URL(string: original), source.scheme == "https",
              source.user == nil, source.password == nil, source.port == nil else { return nil }
        let pattern: String
        let host: String
        switch platform {
        case .tiktok:
            guard ["tiktok.com", "www.tiktok.com"].contains(source.host ?? "") else { return nil }
            pattern = #"^/@[A-Za-z0-9_.]+/video/[0-9]{10,25}/?$"#
            host = "www.tiktok.com"
        case .x:
            guard ["x.com", "www.x.com", "twitter.com", "www.twitter.com"].contains(source.host ?? "") else { return nil }
            pattern = #"^/[A-Za-z0-9_]+/status/[0-9]{1,25}/?$"#
            host = "x.com"
        case .instagram:
            guard instagramURL(original) != nil else { return nil }
            pattern = #"^/(?:p|reel|tv)/[A-Za-z0-9_-]+/?$"#
            host = "www.instagram.com"
        default: return nil
        }
        guard source.path.range(of: pattern, options: .regularExpression) != nil else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = source.path
        return components.url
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
}
