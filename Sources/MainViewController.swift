import UIKit
import WebKit

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(_ delegate: WKScriptMessageHandler) { self.delegate = delegate }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

final class MainViewController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    private static let savedUrlKey = "pulse_target_url_v1"

    private var webView: WKWebView!
    private var touchOverlay: TouchOverlayView!
    private let hitsoundEngine = NativeHitsoundEngine()

    private var pendingExportUrl: URL?
    private var pendingExportHandle: FileHandle?

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 6/255, green: 9/255, blue: 17/255, alpha: 1)

        setupWebView()
        setupTouchOverlay()
        setupSettingsGesture()
        loadInitialURL()
    }

    private func setupWebView() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.suppressesIncrementalRendering = false

        let ucc = WKUserContentController()
        let verScript = WKUserScript(
            source: "window.__pulseNativeShellVersion='1.3.0';",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        ucc.addUserScript(verScript)
        ucc.add(WeakScriptMessageHandler(self), name: "pulseNative")
        config.userContentController = ucc

        let wv = WKWebView(frame: view.bounds, configuration: config)
        wv.translatesAutoresizingMaskIntoConstraints = false
        wv.isOpaque = true
        wv.backgroundColor = UIColor(red: 6/255, green: 9/255, blue: 17/255, alpha: 1)
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.scrollView.bounces = false
        wv.scrollView.isScrollEnabled = false
        wv.allowsBackForwardNavigationGestures = false

        view.addSubview(wv)
        NSLayoutConstraint.activate([
            wv.topAnchor.constraint(equalTo: view.topAnchor),
            wv.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            wv.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        self.webView = wv
    }

    private func setupTouchOverlay() {
        let overlay = TouchOverlayView(frame: view.bounds)
        overlay.translatesAutoresizingMaskIntoConstraints = false
        overlay.onBatch = { [weak self] batch, activeCount in
            self?.forwardTouchBatchToJS(batch, activeCount: activeCount)
        }
        view.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.topAnchor.constraint(equalTo: view.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        self.touchOverlay = overlay
    }

    /// 3-finger long press (1.2s) in menu/non-playing state opens URL & cache menu.
    private func setupSettingsGesture() {
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(handleShellMenuGesture(_:)))
        lp.numberOfTouchesRequired = 3
        lp.minimumPressDuration = 1.2
        lp.cancelsTouchesInView = false
        view.addGestureRecognizer(lp)
    }

    @objc private func handleShellMenuGesture(_ gr: UILongPressGestureRecognizer) {
        guard gr.state == .began, !touchOverlay.gameplayActive else { return }
        showShellMenuAlert(isFirstLaunch: false)
    }

    private func currentTargetURLString() -> String {
        if let saved = UserDefaults.standard.string(forKey: Self.savedUrlKey), !saved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return saved
        }
        if let plistUrl = Bundle.main.object(forInfoDictionaryKey: "PULSEDefaultURL") as? String, !plistUrl.isEmpty {
            return plistUrl
        }
        return "https://YOUR_USERNAME.github.io/YOUR_REPO/"
    }

    private func loadInitialURL() {
        let urlStr = currentTargetURLString()
        if urlStr.contains("YOUR_USERNAME") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.showShellMenuAlert(isFirstLaunch: true)
            }
            return
        }
        loadURLString(urlStr, ignoreCache: false)
    }

    private func loadURLString(_ raw: String, ignoreCache: Bool) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "https://" + s
        }
        guard let url = URL(string: s) else { return }
        let policy: URLRequest.CachePolicy = ignoreCache ? .reloadIgnoringLocalAndRemoteCacheData : .useProtocolCachePolicy
        webView.load(URLRequest(url: url, cachePolicy: policy, timeoutInterval: 30))
    }

    private func showShellMenuAlert(isFirstLaunch: Bool) {
        let title = isFirstLaunch ? "配置 PULSE 网址" : "PULSE 原生壳 v1.3 设置"
        let msg = isFirstLaunch
            ? "请输入你的 PULSE GitHub Pages 网址（以后可在非游玩界面三指长按修改）："
            : "可修改 PULSE 网址或强制清缓存刷新（游玩期间三指长按不会触发）。"
        let alert = UIAlertController(title: title, message: msg, preferredStyle: .alert)
        alert.addTextField { tf in
            tf.placeholder = "https://用户名.github.io/仓库名/"
            let cur = self.currentTargetURLString()
            tf.text = cur.contains("YOUR_USERNAME") ? "" : cur
            tf.keyboardType = .URL
            tf.autocapitalizationType = .none
            tf.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "保存并加载", style: .default) { [weak self] _ in
            guard let self = self, let text = alert.textFields?.first?.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            UserDefaults.standard.set(text.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.savedUrlKey)
            self.loadURLString(text, ignoreCache: true)
        })
        if !isFirstLaunch {
            alert.addAction(UIAlertAction(title: "清缓存并刷新", style: .default) { [weak self] _ in
                guard let self = self else { return }
                let types = Set([WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache, WKWebsiteDataTypeFetchCache, WKWebsiteDataTypeServiceWorkerRegistrations])
                WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: Date(timeIntervalSince1970: 0)) {
                    self.loadURLString(self.currentTargetURLString(), ignoreCache: true)
                }
            })
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        }
        present(alert, animated: true)
    }

    // MARK: - Fast Native -> JS Touch Dispatch
    private func forwardTouchBatchToJS(_ batch: [[Double]], activeCount: Int) {
        var parts: [String] = []
        parts.reserveCapacity(batch.count)
        for ev in batch {
            // [phase, id, x, y, ageMs, rx, ry]
            parts.append(String(
                format: "[%d,%d,%.1f,%.1f,%.2f,%.1f,%.1f]",
                Int(ev[0]), Int(ev[1]), ev[2], ev[3], ev[4], ev[5], ev[6]
            ))
        }
        let js = "window.__pulseNativeTouchBatch&&window.__pulseNativeTouchBatch([" + parts.joined(separator: ",") + "],\(activeCount));"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: - Native Chunked File Export (UIActivityViewController)
    private func closePendingExport() {
        if let fh = pendingExportHandle {
            try? fh.close()
            pendingExportHandle = nil
        }
    }

    private func sanitizeFileName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let badChars = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = trimmed.components(separatedBy: badChars).joined(separator: "_")
        return cleaned.isEmpty ? "PULSE_Export.bin" : cleaned
    }

    private func handleExportStart(fileName: String) {
        closePendingExport()
        let safeName = sanitizeFileName(fileName)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
        try? FileManager.default.removeItem(at: url)
        FileManager.default.createFile(atPath: url.path, contents: nil, attributes: nil)
        if let fh = try? FileHandle(forWritingTo: url) {
            pendingExportUrl = url
            pendingExportHandle = fh
        }
    }

    private func handleExportChunk(base64: String) {
        guard let fh = pendingExportHandle,
              let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters) else { return }
        fh.write(data)
    }

    private func handleExportFinish() {
        closePendingExport()
        guard let url = pendingExportUrl else { return }
        pendingExportUrl = nil
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let ac = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            if let pop = ac.popoverPresentationController {
                pop.sourceView = self.view
                pop.sourceRect = CGRect(x: self.view.bounds.midX, y: self.view.bounds.midY, width: 1, height: 1)
                pop.permittedArrowDirections = []
            }
            self.present(ac, animated: true)
        }
    }

    // MARK: - WKScriptMessageHandler (JS -> Native)
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "pulseNative", let body = message.body as? [String: Any] else { return }
        guard let type = body["type"] as? String else { return }

        switch type {
        case "gameplayState":
            let active = (body["active"] as? Bool) ?? false
            var rects: [CGRect] = []
            if let arr = body["passthroughRects"] as? [[String: Any]] {
                for item in arr {
                    let x = (item["x"] as? NSNumber)?.doubleValue ?? 0
                    let y = (item["y"] as? NSNumber)?.doubleValue ?? 0
                    let w = (item["w"] as? NSNumber)?.doubleValue ?? 0
                    let h = (item["h"] as? NSNumber)?.doubleValue ?? 0
                    if w > 0 && h > 0 {
                        rects.append(CGRect(x: x, y: y, width: w, height: h))
                    }
                }
            }
            touchOverlay.passthroughRects = rects
            touchOverlay.gameplayActive = active

        case "keepAwake":
            let enabled = (body["enabled"] as? Bool) ?? false
            UIApplication.shared.isIdleTimerDisabled = enabled

        case "initHitsounds":
            let sr = (body["sampleRate"] as? NSNumber)?.doubleValue ?? 24000
            let b64 = (body["pcmBase64"] as? String) ?? ""
            let manifestRaw = (body["manifest"] as? [String: [NSNumber]]) ?? [:]
            var manifest: [String: [Int]] = [:]
            for (k, v) in manifestRaw {
                manifest[k] = v.map { $0.intValue }
            }
            let ok = hitsoundEngine.loadSamples(sampleRate: sr, pcmBase64: b64, manifest: manifest)
            webView.evaluateJavaScript("window.__pulseNativeAudioReady=\(ok ? "true" : "false");", completionHandler: nil)

        case "playHit":
            if let key = body["key"] as? String {
                let gain = (body["gain"] as? NSNumber)?.floatValue ?? 1.0
                hitsoundEngine.play(key: key, gain: gain)
            }

        case "exportStart":
            let name = (body["fileName"] as? String) ?? "PULSE_Export.bin"
            handleExportStart(fileName: name)

        case "exportChunk":
            if let b64 = body["base64"] as? String {
                handleExportChunk(base64: b64)
            }

        case "exportFinish":
            handleExportFinish()

        default:
            break
        }
    }

    // MARK: - WKNavigationDelegate
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        touchOverlay.gameplayActive = false
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        touchOverlay.gameplayActive = false
        UIApplication.shared.isIdleTimerDisabled = false
        webView.reload()
    }

    // MARK: - WKUIDelegate (JS alert / confirm support)
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: "PULSE", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: "PULSE", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
        present(alert, animated: true)
    }
}
