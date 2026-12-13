// Reels-style Varanasi news Shorts and the vertical swipe news view (mirrors Android's
// Shorts.kt and NewsReels.kt).
import SwiftUI
import UIKit
import WebKit

// MARK: - Vertical pager (swipe up / down, one page per screen)

/// Which page is on screen; pages observe it so only the visible Short plays.
final class PagerState: ObservableObject {
    @Published var current: Int
    init(_ start: Int) { current = start }
}

/// UIPageViewController in vertical scroll mode: native, smooth paging on iOS 16 and later.
struct VerticalPager<Page: View>: UIViewControllerRepresentable {
    let count: Int
    @ObservedObject var state: PagerState
    let page: (Int) -> Page

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pvc = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .vertical)
        pvc.view.backgroundColor = .clear
        pvc.dataSource = context.coordinator
        pvc.delegate = context.coordinator
        if let first = context.coordinator.controller(at: state.current) {
            pvc.setViewControllers([first], direction: .forward, animated: false)
        }
        return pvc
    }

    func updateUIViewController(_ pvc: UIPageViewController, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: VerticalPager

        init(_ parent: VerticalPager) { self.parent = parent }

        func controller(at index: Int) -> UIViewController? {
            guard index >= 0, index < parent.count else { return nil }
            let host = UIHostingController(rootView: parent.page(index))
            host.view.backgroundColor = .clear
            host.view.tag = index
            return host
        }

        func pageViewController(_ pvc: UIPageViewController, viewControllerBefore vc: UIViewController) -> UIViewController? {
            controller(at: vc.view.tag - 1)
        }

        func pageViewController(_ pvc: UIPageViewController, viewControllerAfter vc: UIViewController) -> UIViewController? {
            controller(at: vc.view.tag + 1)
        }

        func pageViewController(_ pvc: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            if completed, let vc = pvc.viewControllers?.first { parent.state.current = vc.view.tag }
        }
    }
}

// MARK: - YouTube player

/// YouTube's own embedded player (required by YouTube's terms), scaled to cover the screen.
/// Loaded with a real https base URL so YouTube gets a referrer, otherwise the embed refuses to
/// play. Touches never reach the web view: the overlay above handles taps, the pager handles swipes.
struct YouTubeEmbed: UIViewRepresentable {
    let videoId: String
    let paused: Bool

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false
        web.isUserInteractionEnabled = false
        web.loadHTMLString(reelEmbedHTML(videoId), baseURL: URL(string: "https://prabhat-twr.github.io/"))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        web.evaluateJavaScript("window.setPaused && setPaused(\(paused))", completionHandler: nil)
    }

    static func dismantleUIView(_ web: WKWebView, coordinator: ()) {
        web.stopLoading()
        web.loadHTMLString("", baseURL: nil) // stops the audio straight away
    }
}

func reelEmbedHTML(_ videoId: String) -> String {
    let id = String(videoId.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
    let src = "https://www.youtube.com/embed/\(id)?autoplay=1&playsinline=1&controls=0&rel=0&loop=1" +
        "&playlist=\(id)&modestbranding=1&iv_load_policy=3&fs=0&disablekb=1&enablejsapi=1" +
        "&origin=https://prabhat-twr.github.io"
    return """
    <!DOCTYPE html><html><head>
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <style>html,body{margin:0;width:100%;height:100%;background:transparent;overflow:hidden}
    iframe{position:fixed;left:0;top:0;width:100%;height:100%;border:0}</style>
    </head><body>
    <iframe id="p" src="\(src)" allow="autoplay; encrypted-media"
      referrerpolicy="strict-origin-when-cross-origin"></iframe>
    <script>
    var f=document.getElementById('p');
    function fit(){var w=window.innerWidth,h=window.innerHeight;if(!w||!h)return;
      var vw=Math.max(w,h*9/16),vh=Math.max(h,w*16/9);
      f.style.width=vw+'px';f.style.height=vh+'px';
      f.style.left=((w-vw)/2)+'px';f.style.top=((h-vh)/2)+'px';}
    window.addEventListener('resize',fit);fit();setTimeout(fit,300);setTimeout(fit,1200);
    function setPaused(p){f.contentWindow.postMessage(
      JSON.stringify({event:'command',func:p?'pauseVideo':'playVideo',args:[]}),'*');}
    </script>
    </body></html>
    """
}

// MARK: - Reels player

private func share(_ text: String) {
    let vc = UIActivityViewController(activityItems: [text], applicationActivities: nil)
    let root = UIApplication.shared.connectedScenes
        .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
    var top = root
    while let presented = top?.presentedViewController { top = presented }
    top?.present(vc, animated: true)
}

struct ShortsPlayer: View {
    let shorts: [BuzzShort]
    @StateObject private var pager: PagerState
    let onClose: () -> Void

    init(shorts: [BuzzShort], start: Int, onClose: @escaping () -> Void) {
        self.shorts = shorts
        self.onClose = onClose
        _pager = StateObject(wrappedValue: PagerState(start))
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            VerticalPager(count: shorts.count, state: pager) { i in
                ShortPage(short: shorts[i], index: i, pager: pager)
            }
            .ignoresSafeArea()

            HStack(spacing: 6) {
                Button(action: onClose) {
                    Image(systemName: "chevron.left").font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.white).frame(width: 44, height: 44)
                }
                .accessibilityLabel("वापस")
                Text("बनारस Reels").font(.system(size: 19, weight: .bold)).foregroundColor(.white)
                    .shadow(color: .black.opacity(0.6), radius: 4)
                Spacer()
            }
            .padding(.horizontal, 6)
            .background(LinearGradient(colors: [.black.opacity(0.5), .clear], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .top))
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
    }
}

private struct ShortPage: View {
    let short: BuzzShort
    let index: Int
    @ObservedObject var pager: PagerState
    @State private var paused = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            Color.black
            if let t = short.thumbnail, let u = URL(string: t) {
                AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { Color.black }
            }
            // Only the page on screen gets a live player, so one Short plays at a time.
            if pager.current == index {
                YouTubeEmbed(videoId: short.id, paused: paused)
                    .onDisappear { paused = false }
            }
            // Tap to pause / play; swipes pass through to the pager.
            Color.clear.contentShape(Rectangle())
                .onTapGesture { paused.toggle() }
            if paused && pager.current == index {
                Image(systemName: "play.fill").font(.system(size: 40)).foregroundColor(.white)
                    .frame(width: 84, height: 84).background(Color.black.opacity(0.4)).clipShape(Circle())
                    .allowsHitTesting(false)
            }
            overlay
        }
        .clipped()
        .ignoresSafeArea()
    }

    private var overlay: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                .frame(height: 260)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .allowsHitTesting(false)
            bottomBar
        }
    }

    private var bottomBar: some View {
        VStack {
            Spacer()
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(String(short.channel.prefix(1)).uppercased())
                            .font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                            .frame(width: 32, height: 32).background(BZ.saffron).clipShape(Circle())
                        Text(short.channel).font(.system(size: 15, weight: .bold)).foregroundColor(.white).lineLimit(1)
                    }
                    Text(short.title).font(.system(size: 15)).foregroundColor(.white).lineLimit(2)
                    let meta = [short.views > 0 ? compactViews(short.views) + " views" : "", timeAgoHi(short.published)]
                        .filter { !$0.isEmpty }.joined(separator: " • ")
                    if !meta.isEmpty {
                        Text(meta).font(.system(size: 12)).foregroundColor(.white.opacity(0.85))
                    }
                }
                .shadow(color: .black.opacity(0.7), radius: 4)
                Spacer(minLength: 16)
                VStack(spacing: 18) {
                    ReelAction(icon: "square.and.arrow.up", label: "शेयर") {
                        share(short.title + "\n" + (short.watchURL?.absoluteString ?? ""))
                    }
                    ReelAction(icon: "play.rectangle.fill", label: "YouTube") {
                        if let u = short.watchURL { openURL(u) }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 34)
        }
    }
}

private struct ReelAction: View {
    let icon: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 26, weight: .semibold))
                Text(label).font(.system(size: 11, weight: .semibold))
            }
            .foregroundColor(.white)
            .shadow(color: .black.opacity(0.6), radius: 4)
            .frame(width: 60)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Home strip

struct ShortsRow: View {
    @ObservedObject var store: BuzzStore

    var body: some View {
        if !store.shorts.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionTitle(text: "🎬 बनारस Reels")
                    Spacer()
                    Button("▶ देखें") { store.playingShort = 0 }
                        .font(.system(size: 14, weight: .semibold)).foregroundColor(BZ.saffron)
                        .padding(.trailing, 16)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(store.shorts.prefix(15).enumerated()), id: \.element.id) { i, s in
                            Button { store.playingShort = i } label: { ShortCard(short: s) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }
}

private struct ShortCard: View {
    let short: BuzzShort
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color(hex: 0x1E1410)
            if let t = short.thumbnail, let u = URL(string: t) {
                AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { Color(hex: 0x1E1410) }
                    .frame(width: 124, height: 220).clipped()
            }
            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                Text(short.title).font(.system(size: 12.5, weight: .semibold)).foregroundColor(.white)
                    .lineLimit(2).multilineTextAlignment(.leading)
                if short.views > 0 {
                    Text(compactViews(short.views) + " views").font(.system(size: 10.5)).foregroundColor(.white.opacity(0.85))
                }
            }
            .padding(8)
            Image(systemName: "play.fill").font(.system(size: 11)).foregroundColor(.white)
                .frame(width: 24, height: 24).background(Color.black.opacity(0.4)).clipShape(Circle())
                .padding(6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .frame(width: 124, height: 220)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Vertical swipe news

struct NewsReelsButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text("📲").font(.system(size: 22))
                VStack(alignment: .leading, spacing: 1) {
                    Text("वाराणसी खबरें — स्वाइप करके पढ़ें").font(.system(size: 15, weight: .bold))
                    Text("एक स्क्रीन, एक खबर").font(.system(size: 12.5)).opacity(0.92)
                }
                Spacer()
                Text("→").font(.system(size: 20, weight: .bold))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(LinearGradient(colors: [BZ.saffron, BZ.gold], startPoint: .leading, endPoint: .trailing))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct NewsReels: View {
    let news: [BuzzNews]
    @StateObject private var pager: PagerState
    let onClose: () -> Void

    init(news: [BuzzNews], start: Int, onClose: @escaping () -> Void) {
        self.news = news
        self.onClose = onClose
        _pager = StateObject(wrappedValue: PagerState(start))
    }

    var body: some View {
        ZStack(alignment: .top) {
            BZ.cream.ignoresSafeArea()
            VerticalPager(count: news.count, state: pager) { i in
                NewsPage(n: news[i], index: i, total: news.count)
            }
            .ignoresSafeArea()

            HStack(spacing: 6) {
                Button(action: onClose) {
                    Image(systemName: "chevron.left").font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.white).frame(width: 44, height: 44)
                }
                .accessibilityLabel("वापस")
                Text("वाराणसी खबरें").font(.system(size: 19, weight: .bold)).foregroundColor(.white)
                Spacer()
                Button {
                    let n = news[min(pager.current, news.count - 1)]
                    share([n.title, n.sourceUrl ?? ""].filter { !$0.isEmpty }.joined(separator: "\n"))
                } label: {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 19, weight: .semibold))
                        .foregroundColor(.white).frame(width: 44, height: 44)
                }
                .accessibilityLabel("शेयर")
            }
            .padding(.horizontal, 6)
            .shadow(color: .black.opacity(0.5), radius: 4)
            .background(LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .top))
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
    }
}

private struct NewsPage: View {
    let n: BuzzNews
    let index: Int
    let total: Int
    @Environment(\.openURL) private var openURL

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                ZStack(alignment: .bottomLeading) {
                    PhotoOrScene(url: n.imageUrl, mood: [SceneMood.dawn, .dusk, .night][index % 3])
                        .frame(width: geo.size.width, height: geo.size.height * 0.42).clipped()
                    if n.isBreaking {
                        Text("ब्रेकिंग").font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                            .padding(.horizontal, 8).padding(.vertical, 3).background(BZ.heart)
                            .clipShape(RoundedRectangle(cornerRadius: 6)).padding(14).padding(.bottom, 18)
                    }
                }
                .frame(height: geo.size.height * 0.42)

                VStack(alignment: .leading, spacing: 12) {
                    Text(n.title).font(.system(size: 22, weight: .heavy)).foregroundColor(BZ.ink)
                        .lineLimit(4).fixedSize(horizontal: false, vertical: true)
                    Text(n.summary).font(.system(size: 16.5)).foregroundColor(BZ.inkSoft).lineSpacing(5)
                    Spacer(minLength: 0)
                    Text([n.sourceName, timeAgoHi(n.firstSeen)].filter { !$0.isEmpty }.joined(separator: " • "))
                        .font(.system(size: 12.5)).foregroundColor(BZ.muted)
                    HStack {
                        if let s = n.sourceUrl, let u = URL(string: s) {
                            Button { openURL(u) } label: {
                                Text("पूरी खबर पढ़ें  →").font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                                    .padding(.horizontal, 18).padding(.vertical, 11)
                                    .background(BZ.saffron).clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                        Text("\(index + 1) / \(total)").font(.system(size: 12)).foregroundColor(BZ.muted)
                    }
                    Text("↑ अगली खबर के लिए ऊपर स्वाइप करें").font(.system(size: 11.5)).foregroundColor(BZ.muted)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 34)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(.top, -20)
            }
        }
        .background(Color.white)
        .ignoresSafeArea()
    }
}
