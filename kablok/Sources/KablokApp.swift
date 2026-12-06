import SwiftUI
import WebKit
import AVFoundation

let voidColor = UIColor(red: 6/255, green: 25/255, blue: 29/255, alpha: 1)

@main
struct KablokApp: App {
    init() {
        // Game sounds respect the silent switch and mix with the player's music.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    var body: some Scene {
        WindowGroup {
            GameView()
                .ignoresSafeArea()
                .background(Color(voidColor))
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
                .preferredColorScheme(.dark)
        }
    }
}

struct GameView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.dataDetectorTypes = []

        // Give the game its version number for the About screen.
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        let label = build.isEmpty ? version : "\(version) (\(build))"
        let script = WKUserScript(
            source: "window.APP_VERSION = \"\(label)\";",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(script)
        // Lets the About screen's Copy button put the support email on the clipboard.
        config.userContentController.add(context.coordinator, name: "copy")

        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        context.coordinator.webView = web
        web.isOpaque = false
        web.backgroundColor = voidColor
        web.scrollView.backgroundColor = voidColor
        web.scrollView.isScrollEnabled = false
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsLinkPreview = false
        web.allowsBackForwardNavigationGestures = false

        if let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Game") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?

        // Tell the game when the app leaves and comes back, so the music restarts
        // after the app was swiped away to the background.
        override init() {
            super.init()
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(appActive),
                               name: UIApplication.didBecomeActiveNotification, object: nil)
            center.addObserver(self, selector: #selector(appInactive),
                               name: UIApplication.willResignActiveNotification, object: nil)
            center.addObserver(self, selector: #selector(audioInterrupted(_:)),
                               name: AVAudioSession.interruptionNotification, object: nil)
        }

        @objc func appActive() {
            try? AVAudioSession.sharedInstance().setActive(true)
            webView?.evaluateJavaScript("window.appResumed && window.appResumed()", completionHandler: nil)
        }

        @objc func appInactive() {
            webView?.evaluateJavaScript("window.appPaused && window.appPaused()", completionHandler: nil)
        }

        // A phone call or alarm can cut the sound while the app stays open.
        @objc func audioInterrupted(_ note: Notification) {
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            DispatchQueue.main.async {
                if type == .began {
                    self.appInactive()
                } else if UIApplication.shared.applicationState == .active {
                    self.appActive()
                }
            }
        }

        // If iOS closes the game page in the background, load it again.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            webView.reload()
        }

        // Web and email links open in Safari and Mail; the game itself stays in the app.
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(),
               ["http", "https", "mailto"].contains(scheme) {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            if message.name == "copy", let text = message.body as? String {
                UIPasteboard.general.string = text
            }
        }
    }
}
