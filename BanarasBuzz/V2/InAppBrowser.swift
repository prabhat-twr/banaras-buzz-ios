// In-app browser for news stories and other web links, so reading never leaves the app
// (Android: WebScreen.kt). RootView routes every openURL here, except links that belong in
// the phone's own apps.
import SwiftUI
import WebKit

struct WebLink: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// Links that should open in their own apps rather than the in-app browser: maps, the App and
/// Play stores, and anything that isn't a web page (phone, mail, settings, app links).
func opensOutsideApp(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return true }
    let host = (url.host ?? "").lowercased()
    if host.isEmpty { return true }
    let path = url.path
    return host == "maps.apple.com" || host == "apps.apple.com" || host == "play.google.com" ||
        host == "maps.app.goo.gl" || host.hasPrefix("maps.google.") ||
        ((host == "google.com" || host.hasSuffix(".google.com")) && path.hasPrefix("/maps"))
}

final class BrowserModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published var title = ""
    @Published var currentURL: URL?
    @Published var progress: Double = 0
    @Published var canGoBack = false
    @Published var failed = false
    let webView: WKWebView
    private var observations: [NSKeyValueObservation] = []

    init(url: URL) {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        webView = WKWebView(frame: .zero, configuration: config)
        currentURL = url
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        observations = [
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
                DispatchQueue.main.async { self?.progress = wv.estimatedProgress }
            },
            webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
                DispatchQueue.main.async { self?.title = wv.title ?? "" }
            },
            webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
                DispatchQueue.main.async { if let u = wv.url { self?.currentURL = u } }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
                DispatchQueue.main.async { self?.canGoBack = wv.canGoBack }
            },
        ]
        webView.load(URLRequest(url: url))
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        let scheme = url.scheme?.lowercased() ?? ""
        // Frames inside the page (ads, embeds, about:blank) always load here.
        if ["about", "data", "blob", "javascript"].contains(scheme) || navigationAction.targetFrame?.isMainFrame == false {
            decisionHandler(.allow)
            return
        }
        // Web pages stay here; maps, phone, mail and app links go to their apps.
        if opensOutsideApp(url) {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    /// Links that ask for a new window open in this same view.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        failed = false
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { failed = true }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { failed = true }
    }
}

private struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct InAppBrowser: View {
    @StateObject private var model: BrowserModel
    let onClose: () -> Void

    init(url: URL, onClose: @escaping () -> Void) {
        _model = StateObject(wrappedValue: BrowserModel(url: url))
        self.onClose = onClose
    }

    private var host: String {
        (model.currentURL?.host ?? "").replacingOccurrences(of: "www.", with: "")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .semibold))
                        .foregroundColor(BZ.ink).frame(width: 40, height: 44)
                }
                .accessibilityLabel("बंद करें")
                Button { model.webView.goBack() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold))
                        .foregroundColor(model.canGoBack ? BZ.ink : BZ.line).frame(width: 34, height: 44)
                }
                .disabled(!model.canGoBack)
                .accessibilityLabel("पिछला पेज")
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.title.isEmpty ? "लोड हो रहा है…" : model.title)
                        .font(.system(size: 15, weight: .semibold)).foregroundColor(BZ.ink).lineLimit(1)
                    Text(host).font(.system(size: 12)).foregroundColor(BZ.muted).lineLimit(1)
                }
                Spacer(minLength: 4)
                if let u = model.currentURL {
                    ShareLink(item: u) {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 17))
                            .foregroundColor(BZ.ink).frame(width: 40, height: 44)
                    }
                    .accessibilityLabel("शेयर")
                }
                Menu {
                    Button { model.webView.reload() } label: { Label("रीफ़्रेश करें", systemImage: "arrow.clockwise") }
                    Button {
                        if let u = model.currentURL { UIApplication.shared.open(u) }
                    } label: { Label("Safari में खोलें", systemImage: "safari") }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 18))
                        .foregroundColor(BZ.ink).frame(width: 40, height: 44)
                }
                .accessibilityLabel("और विकल्प")
            }
            .padding(.horizontal, 4)
            .background(BZ.cream)

            ZStack(alignment: .leading) {
                Rectangle().fill(BZ.line)
                if model.progress > 0 && model.progress < 1 {
                    GeometryReader { g in
                        Rectangle().fill(BZ.saffron).frame(width: g.size.width * model.progress)
                    }
                }
            }
            .frame(height: 2)

            if model.failed {
                Button { model.webView.reload() } label: {
                    Text("पेज लोड नहीं हो सका। इंटरनेट जाँचें और दोबारा कोशिश के लिए टैप करें।")
                        .font(.system(size: 13, weight: .medium)).foregroundColor(BZ.saffronDeep)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                        .background(BZ.tileStrong)
                }
                .buttonStyle(.plain)
            }
            WebViewHost(webView: model.webView)
        }
        .background(BZ.cream.ignoresSafeArea())
    }
}
