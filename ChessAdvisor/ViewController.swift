import UIKit
import WebKit

final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

final class LocalAssetSchemeHandler: NSObject, WKURLSchemeHandler {
    private static let allowedResources: [String: (name: String, ext: String, mimeType: String)] = [
        "/": ("chess_advisor", "html", "text/html; charset=utf-8"),
        "/chess_advisor.html": ("chess_advisor", "html", "text/html; charset=utf-8"),
        "/chess_advisor.css": ("chess_advisor", "css", "text/css; charset=utf-8"),
        "/chess_advisor.js": ("chess_advisor", "js", "application/javascript; charset=utf-8")
    ]

    private let bundle: Bundle
    private let queue = DispatchQueue(label: "ai.arena.chessadvisor.asset-loader", qos: .userInitiated)
    private let lock = NSLock()
    private var stoppedTasks = Set<ObjectIdentifier>()
    private var cache: [String: Data] = [:]

    init(bundle: Bundle = .main) {
        self.bundle = bundle
        super.init()
    }

    static func resourceSpec(for path: String) -> (name: String, ext: String, mimeType: String)? {
        let normalized = path.isEmpty ? "/" : path
        return allowedResources[normalized]
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "LocalAsset", code: 400))
            return
        }

        let taskId = ObjectIdentifier(urlSchemeTask)
        let path = url.path.isEmpty ? "/" : url.path

        guard let spec = Self.resourceSpec(for: path) else {
            deliverNotFound(to: urlSchemeTask, url: url, taskId: taskId)
            return
        }

        queue.async { [weak self] in
            guard let self = self else { return }
            let data = self.loadResourceData(name: spec.name, ext: spec.ext)

            DispatchQueue.main.async {
                guard !self.isStopped(taskId) else {
                    self.clearStopped(taskId)
                    return
                }
                guard let data = data else {
                    self.deliverNotFound(to: urlSchemeTask, url: url, taskId: taskId)
                    return
                }

                let headers: [String: String] = [
                    "Content-Type": spec.mimeType,
                    "Content-Length": "\(data.count)",
                    "Cache-Control": "no-store"
                ]
                guard let resp = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: headers
                ) else {
                    urlSchemeTask.didFailWithError(NSError(domain: "LocalAsset", code: 500))
                    return
                }
                urlSchemeTask.didReceive(resp)
                urlSchemeTask.didReceive(data)
                urlSchemeTask.didFinish()
            }
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        let taskId = ObjectIdentifier(urlSchemeTask)
        lock.lock()
        stoppedTasks.insert(taskId)
        lock.unlock()
    }

    private func loadResourceData(name: String, ext: String) -> Data? {
        let key = "\(name).\(ext)"
        lock.lock()
        if let cached = cache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let fileUrl = bundle.url(forResource: name, withExtension: ext),
              let data = try? Data(contentsOf: fileUrl) else {
            return nil
        }

        lock.lock()
        cache[key] = data
        lock.unlock()
        return data
    }

    private func deliverNotFound(to task: WKURLSchemeTask, url: URL, taskId: ObjectIdentifier) {
        guard !isStopped(taskId) else {
            clearStopped(taskId)
            return
        }
        if let resp = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil) {
            task.didReceive(resp)
            task.didFinish()
        } else {
            task.didFailWithError(NSError(domain: "LocalAsset", code: 404))
        }
    }

    private func isStopped(_ id: ObjectIdentifier) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return stoppedTasks.contains(id)
    }

    private func clearStopped(_ id: ObjectIdentifier) {
        lock.lock()
        stoppedTasks.remove(id)
        lock.unlock()
    }
}

class ViewController: UIViewController, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    private static let appURL = URL(string: "chess://app.local/chess_advisor.html")!
    private static let copyMessageName = "iosCopy"

    private var webView: WKWebView!
    private let bgColor = UIColor(red: 15/255, green: 19/255, blue: 26/255, alpha: 1)

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return .lightContent
    }

    deinit {
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: Self.copyMessageName)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = bgColor

        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(LocalAssetSchemeHandler(), forURLScheme: "chess")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        if #available(iOS 14.0, *) {
            config.defaultWebpagePreferences.allowsContentJavaScript = true
        } else {
            config.preferences.javaScriptEnabled = true
        }

        let ucc = WKUserContentController()
        ucc.add(WeakScriptMessageHandler(delegate: self), name: Self.copyMessageName)
        let clipShim = """
        (function() {
          const origClipboard = navigator.clipboard;
          const origWrite = origClipboard && origClipboard.writeText ? origClipboard.writeText.bind(origClipboard) : null;
          const writeText = function(text) {
            try {
              window.webkit.messageHandlers.iosCopy.postMessage(String(text));
              return Promise.resolve();
            } catch (e) {
              return origWrite ? origWrite(text) : Promise.reject(e);
            }
          };
          try {
            Object.defineProperty(navigator, 'clipboard', {
              value: Object.assign({}, origClipboard || {}, { writeText: writeText }),
              configurable: true
            });
          } catch (e) {
            if (navigator.clipboard) {
              navigator.clipboard.writeText = writeText;
            }
          }
        })();
        """
        ucc.addUserScript(WKUserScript(source: clipShim, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController = ucc

        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.backgroundColor = bgColor
        webView.isOpaque = false
        webView.scrollView.backgroundColor = bgColor
        webView.scrollView.bounces = true
        webView.uiDelegate = self
        webView.navigationDelegate = self
        view.addSubview(webView)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: guide.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: guide.trailingAnchor)
        ])

        loadApp()
    }

    private func loadApp() {
        webView.load(URLRequest(url: Self.appURL))
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == Self.copyMessageName, let text = message.body as? String {
            UIPasteboard.general.string = text
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loadApp()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    private func handleLoadError(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(
            title: "Ошибка загрузки",
            message: error.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Повторить", style: .default) { [weak self] _ in
            self?.loadApp()
        })
        alert.addAction(UIAlertAction(title: "OK", style: .cancel))
        present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = UIAlertController(title: "Шахматы PRO", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }
}
