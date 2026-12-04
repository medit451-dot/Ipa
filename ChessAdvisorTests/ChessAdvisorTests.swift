import XCTest
import WebKit
@testable import ChessAdvisor

private final class MockURLSchemeTask: NSObject, WKURLSchemeTask {
    let request: URLRequest
    var receivedResponse: URLResponse?
    var receivedData = Data()
    var didFinishCalled = false
    var receivedError: Error?
    var onFinish: (() -> Void)?

    init(url: URL) {
        self.request = URLRequest(url: url)
        super.init()
    }

    func didReceive(_ response: URLResponse) {
        receivedResponse = response
    }

    func didReceive(_ data: Data) {
        receivedData.append(data)
    }

    func didFinish() {
        didFinishCalled = true
        onFinish?()
    }

    func didFailWithError(_ error: Error) {
        receivedError = error
        onFinish?()
    }
}

private final class DummyMessageHandler: NSObject, WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {}
}

final class ChessAdvisorTests: XCTestCase {
    func testResourceSpecMapping() {
        XCTAssertEqual(LocalAssetSchemeHandler.resourceSpec(for: "")?.name, "chess_advisor")
        XCTAssertEqual(LocalAssetSchemeHandler.resourceSpec(for: "/")?.ext, "html")
        XCTAssertEqual(LocalAssetSchemeHandler.resourceSpec(for: "/chess_advisor.html")?.mimeType, "text/html; charset=utf-8")
        XCTAssertEqual(LocalAssetSchemeHandler.resourceSpec(for: "/chess_advisor.css")?.mimeType, "text/css; charset=utf-8")
        XCTAssertEqual(LocalAssetSchemeHandler.resourceSpec(for: "/chess_advisor.js")?.mimeType, "application/javascript; charset=utf-8")
        XCTAssertNil(LocalAssetSchemeHandler.resourceSpec(for: "/unknown.txt"))
        XCTAssertNil(LocalAssetSchemeHandler.resourceSpec(for: "/../Info.plist"))
    }

    func testSchemeHandlerServesHTMLAnd404() {
        let handler = LocalAssetSchemeHandler(bundle: Bundle(for: ViewController.self))
        let webView = WKWebView(frame: .zero)

        let okExpectation = expectation(description: "HTML served with 200")
        let htmlTask = MockURLSchemeTask(url: URL(string: "chess://app.local/chess_advisor.html")!)
        htmlTask.onFinish = { okExpectation.fulfill() }
        handler.webView(webView, start: htmlTask)
        wait(for: [okExpectation], timeout: 5.0)

        let httpResp = htmlTask.receivedResponse as? HTTPURLResponse
        XCTAssertEqual(httpResp?.statusCode, 200)
        XCTAssertEqual(httpResp?.value(forHTTPHeaderField: "Content-Type"), "text/html; charset=utf-8")
        XCTAssertFalse(htmlTask.receivedData.isEmpty)
        XCTAssertTrue(htmlTask.didFinishCalled)

        let notFoundTask = MockURLSchemeTask(url: URL(string: "chess://app.local/does-not-exist")!)
        handler.webView(webView, start: notFoundTask)
        let notFoundResp = notFoundTask.receivedResponse as? HTTPURLResponse
        XCTAssertEqual(notFoundResp?.statusCode, 404)
        XCTAssertTrue(notFoundTask.didFinishCalled)
    }

    func testWeakScriptMessageHandlerDoesNotRetainDelegate() {
        var delegate: DummyMessageHandler? = DummyMessageHandler()
        let proxy = WeakScriptMessageHandler(delegate: delegate!)
        XCTAssertNotNil(proxy.delegate)
        delegate = nil
        XCTAssertNil(proxy.delegate)
    }
}
