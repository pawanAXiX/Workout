#if os(iOS)
import SwiftUI
import SafariServices
import WebKit
import WorkoutCore

struct WorkoutGuidePlayback: View {
    let exercise: String
    let video: WorkoutVideo

    var body: some View {
        #if WORKOUT_TEST
        ContentUnavailableView("Offline test playback", systemImage: "play.slash", description: Text("External video playback is disabled in My Workout Test."))
        #else
        if video.webURL == nil {
            WorkoutVideoPlayer(exercise: exercise, video: video)
        } else if let url = video.url {
            GuideBrowser(url: url).ignoresSafeArea()
        }
        #endif
    }
}

private struct GuideBrowser: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

struct WorkoutVideoPlayer: View {
    let exercise: String
    let video: WorkoutVideo
    @Environment(\.dismiss) private var dismiss
    private enum PlaybackState { case loading, ready, failed }
    @State private var playerState = PlaybackState.loading
    @State private var reload = UUID()

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let width = max(1, min(geometry.size.width - 32, 640))
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(exercise).font(Palette.title(.title2)).accessibilityAddTraits(.isHeader)
                        YouTubePlayerView(videoID: video.videoID) { ready in
                            playerState = ready ? .ready : .failed
                        }
                        .id(reload)
                        .frame(width: width, height: max(200, width * 9 / 16))
                        .background(Color.black)
                        .clipShape(.rect(cornerRadius: 12))
                        .accessibilityLabel("YouTube guide player for \(exercise)")
                        if playerState == .loading {
                            ProgressView("Loading YouTube player")
                                .font(.footnote).foregroundStyle(Palette.muted)
                        } else if playerState == .failed {
                            Label("This guide can’t play here. Retry or open it in YouTube.", systemImage: "exclamationmark.circle")
                                .font(.subheadline).foregroundStyle(Palette.muted)
                            Button("Retry player", systemImage: "arrow.clockwise") {
                                playerState = .loading
                                reload = UUID()
                            }.buttonStyle(OutlineAction())
                        }
                        if let url = video.url {
                            Link(destination: url) { Label("Open in YouTube", systemImage: "arrow.up.right") }
                                .buttonStyle(OutlineAction())
                        }
                    }
                    .frame(width: width, alignment: .leading)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity)
                }
            }
            .task(id: reload) {
                do { try await Task.sleep(for: .seconds(18)) }
                catch { return }
                if playerState == .loading { playerState = .failed }
            }
            .background { Palette.backdrop }
            .navigationTitle("Exercise guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

private struct YouTubePlayerView: UIViewRepresentable {
    let videoID: String
    let onState: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onState: onState) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator, name: "playerState")
        let web = WKWebView(frame: .zero, configuration: config)
        #if WORKOUT_TEST
        web.loadHTMLString("<p>Offline test player. No video request is made.</p>", baseURL: nil)
        return web
        #else
        web.navigationDelegate = context.coordinator
        web.backgroundColor = .black
        web.isOpaque = false
        web.scrollView.isScrollEnabled = false
        guard WorkoutVideo.validID(videoID) else { return web }
        let bundle = Bundle.main.bundleIdentifier ?? "com.myworkout.traininglog"
        let appID = bundle.range(of: "^[A-Za-z0-9.-]+$", options: .regularExpression) != nil ? bundle : "com.myworkout.traininglog"
        let origin = "https://\(appID)"
        web.loadHTMLString("""
        <!doctype html>
        <html><head>
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body,iframe{margin:0;width:100%;height:100%;border:0;background:#000;overflow:hidden}</style>
        </head><body>
        <iframe id="guide" title="YouTube exercise guide"
          src="https://www.youtube.com/embed/\(videoID)?playsinline=1&amp;enablejsapi=1&amp;origin=\(origin)"
          allow="encrypted-media; picture-in-picture; fullscreen" allowfullscreen></iframe>
        <script>
        function onYouTubeIframeAPIReady() {
          new YT.Player('guide', {events: {
            onReady: function() { window.webkit.messageHandlers.playerState.postMessage(true); },
            onError: function() { window.webkit.messageHandlers.playerState.postMessage(false); }
          }});
        }
        </script>
        <script src="https://www.youtube.com/iframe_api"></script>
        </body></html>
        """, baseURL: URL(string: origin + "/"))
        return web
        #endif
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.stopLoading()
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "playerState")
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let onState: (Bool) -> Void
        init(onState: @escaping (Bool) -> Void) { self.onState = onState }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, message.name == "playerState", let ready = message.body as? Bool else { return }
            onState(ready)
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
            onState(false)
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { onState(false) }
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            if navigationAction.targetFrame == nil || navigationAction.navigationType == .linkActivated { return .cancel }
            return .allow
        }
    }
}
#endif
