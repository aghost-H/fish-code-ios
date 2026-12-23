import UIKit
import UniformTypeIdentifiers
import WebKit

/// 只顯示 app 內附的頁面；不連網，資料存在 app 私有空間。
final class MainController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, UIDocumentPickerDelegate {
    private static let maxBytes = 20_000_000
    private enum Job { case none, export(isBackup: Bool, folder: URL), importing }

    private let store = Store(dir: FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("FishCode"))
    private var web: WKWebView!
    private var ready = false
    private var queue: [(String, [String: Any])] = []
    private var job = Job.none

    private static let page = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "web")!

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor { t in
            t.userInterfaceStyle == .dark
                ? UIColor(red: 0x0b / 255, green: 0x1b / 255, blue: 0x2a / 255, alpha: 1) : .white
        }
        let conf = WKWebViewConfiguration()
        conf.websiteDataStore = .nonPersistent()
        if let u = Bundle.main.url(forResource: "bridge", withExtension: "js"), let js = try? String(contentsOf: u, encoding: .utf8) {
            conf.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        conf.userContentController.add(self, name: "app")
        web = WKWebView(frame: .zero, configuration: conf)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.isOpaque = false
        web.backgroundColor = .clear
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: g.topAnchor), web.bottomAnchor.constraint(equalTo: g.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: g.leadingAnchor), web.trailingAnchor.constraint(equalTo: g.trailingAnchor)
        ])
        open()
    }

    private func open() {
        ready = false
        web.loadFileURL(Self.page, allowingReadAccessTo: Self.page.deletingLastPathComponent())
    }

    /// 頁面還沒載入完時先排隊
    private func js(_ code: String, _ args: [String: Any] = [:]) {
        guard ready else { queue.append((code, args)); return }
        web.callAsyncJavaScript(code, arguments: args, in: nil, in: .page, completionHandler: nil)
    }

    private func toast(_ s: String) { js("toast(s)", ["s": s]) }

    // MARK: 頁面

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url?.isFileURL == true ? .allow : .cancel)
    }

    /// 手機記憶體不足時系統可能關掉頁面，自動重新載入；資料都已存檔，不會遺失。
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { open() }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        switch prompt {
        case "fishcode:load": completionHandler(store.load())
        case "fishcode:save":
            let s = defaultText ?? ""
            completionHandler(!s.isEmpty && store.save(s) ? "ok:\(s.utf16.count)" : nil)
        case "fishcode:keepBad": store.keepBad(); completionHandler("")
        default: completionHandler(nil)
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let m = message.body as? [String: Any], let act = m["act"] as? String else { return }
        switch act {
        case "ready":
            ready = true
            let q = queue
            queue = []
            q.forEach { js($0.0, $0.1) }
        case "theme":
            let t = m["theme"] as? String
            view.window?.overrideUserInterfaceStyle = t == "dark" ? .dark : t == "light" ? .light : .unspecified
        case "export":
            if let n = m["name"] as? String, let s = m["text"] as? String { export(n, s) }
        case "import":
            guard presentedViewController == nil else { return }
            job = .importing
            pick(UIDocumentPickerViewController(forOpeningContentTypes: [.json, .plainText, .data], asCopy: true))
        case "voice":
            guard presentedViewController == nil else { return }
            let v = VoiceController(words: m["words"] as? [String] ?? []) { [weak self] r in
                switch r {
                case .said(let a): self?.js("heard(a)", ["a": a])
                case .failed(let s): self?.toast(s)
                case .cancelled: break
                }
            }
            present(v, animated: true)
        default: break
        }
    }

    // MARK: 備份、匯出、匯入

    private func pick(_ p: UIDocumentPickerViewController) {
        p.delegate = self
        present(p, animated: true)
    }

    private func export(_ name: String, _ text: String) {
        guard presentedViewController == nil else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = folder.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        } catch { js("exported(false, false)"); return }
        job = .export(isBackup: text.hasPrefix("{"), folder: folder)
        pick(UIDocumentPickerViewController(forExporting: [url], asCopy: true))
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let j = job
        job = .none
        switch j {
        case .export(let isBackup, let folder):
            try? FileManager.default.removeItem(at: folder)
            js("exported(true, b)", ["b": isBackup])
        case .importing:
            guard let u = urls.first else { return }
            let scoped = u.startAccessingSecurityScopedResource()
            defer { if scoped { u.stopAccessingSecurityScopedResource() } }
            let size = (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            let s = size > Self.maxBytes ? nil : (try? Data(contentsOf: u)).flatMap { String(data: $0, encoding: .utf8) }
            js("imported(s)", ["s": s ?? ""])
        case .none: break
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        if case .export(_, let folder) = job { try? FileManager.default.removeItem(at: folder) }
        job = .none
    }
}
