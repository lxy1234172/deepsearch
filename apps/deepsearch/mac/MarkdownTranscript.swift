import AppKit
import WebKit

/// Displays saved and streaming turns in the bundled Markdown page, with a plain-text fallback.
final class MarkdownTranscript: NSView, WKNavigationDelegate {
  private let webView: WKWebView
  private let page = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "report")
  private var fallback: NSTextView?
  private var loading: WKNavigation?
  private var ready = false
  private var turns: [ResearchTurn] = []
  private var scrollTarget: Int?
  private var followOutput = false

  init() {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    webView = WKWebView(frame: .zero, configuration: configuration)
    super.init(frame: .zero)
    webView.navigationDelegate = self
    addReader(webView)
    loadPage()
  }

  required init?(coder: NSCoder) { nil }

  func show(_ turns: [ResearchTurn], scrollTo: Int?, followOutput: Bool) {
    guard self.turns != turns || scrollTo != nil else { return }
    self.turns = turns
    scrollTarget = scrollTo ?? scrollTarget
    self.followOutput = followOutput
    updateReader()
  }

  func scrollToQuestion(at index: Int) {
    guard turns.indices.contains(index) else { return }
    scrollTarget = index
    updateReader()
  }

  private func addReader(_ reader: NSView) {
    reader.translatesAutoresizingMaskIntoConstraints = false
    addSubview(reader)
    NSLayoutConstraint.activate([
      reader.leadingAnchor.constraint(equalTo: leadingAnchor),
      reader.trailingAnchor.constraint(equalTo: trailingAnchor),
      reader.topAnchor.constraint(equalTo: topAnchor),
      reader.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
  }

  private func loadPage() {
    ready = false
    loading = page.flatMap { webView.loadFileURL($0, allowingReadAccessTo: $0.deletingLastPathComponent()) }
    if loading == nil {
      showPlainText()
    }
  }

  private func updateReader() {
    if let fallback {
      fallback.string = turns.map { [$0.question, label(for: $0), $0.report].joined(separator: "\n\n") }
        .joined(separator: "\n\n")
      return
    }
    guard ready else { return }
    let target: Any = scrollTarget.map { $0 as Any } ?? NSNull()
    let payload = turns.map {
      ["question": $0.question, "report": $0.report, "state": $0.state.rawValue, "label": label(for: $0)]
    }
    webView.callAsyncJavaScript("DeepSearchReport.updateTranscript(turns, scrollTo, followOutput)",
      arguments: ["turns": payload, "scrollTo": target, "followOutput": followOutput],
      in: nil, in: .page) { [weak self] result in
        if case .failure = result { self?.showPlainText() }
      }
    scrollTarget = nil
    followOutput = false
  }

  private func label(for turn: ResearchTurn) -> String {
    switch turn.state {
    case .running: turn.report.isEmpty ? "" : "正在研究"
    case .waiting: "待人工确认"
    case .complete: "研究报告"
    case .incomplete: "研究报告 · 文献库写入不完整"
    case .stopped: "已停止"
    case .failed: "研究失败"
    case .command: "查询结果"
    }
  }

  private func showPlainText() {
    guard fallback == nil else { return }
    let scroll = NSTextView.scrollableTextView()
    guard let text = scroll.documentView as? NSTextView else { return }
    webView.isHidden = true
    scroll.drawsBackground = false
    text.drawsBackground = false
    text.isEditable = false
    text.font = .systemFont(ofSize: 14)
    text.textColor = .labelColor
    text.textContainerInset = NSSize(width: 6, height: 22)
    text.setAccessibilityLabel("研究对话")
    fallback = text
    addReader(scroll)
    updateReader()
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard let loading, navigation === loading else { return }
    self.loading = nil
    ready = true
    updateReader()
  }

  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    pageFailed(navigation)
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    pageFailed(navigation)
  }

  private func pageFailed(_ navigation: WKNavigation?) {
    guard let loading, navigation === loading else { return }
    self.loading = nil
    showPlainText()
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    if ready { loadPage() } else { showPlainText() }
  }

  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    if action.navigationType == .linkActivated, let url = action.request.url,
      let scheme = url.scheme, ["https", "http"].contains(scheme), url.host != nil {
      NSWorkspace.shared.open(url)
    } else if action.navigationType != .linkActivated, action.targetFrame?.isMainFrame == true,
      let page, action.request.url?.standardizedFileURL == page.standardizedFileURL {
      decisionHandler(.allow)
      return
    }
    decisionHandler(.cancel)
  }
}
