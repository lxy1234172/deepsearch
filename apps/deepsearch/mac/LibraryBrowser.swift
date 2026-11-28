import AppKit
import WebKit

/// The「文献库」window: lists papers for the selected topic or the whole library and shows an
/// interactive citation graph. Data reloads each time the window is shown.
final class LibraryBrowserController: NSWindowController, NSSearchFieldDelegate, NSTableViewDataSource,
  NSTableViewDelegate {
  private enum Scope { case topic, all }
  private enum DisplayMode { case list, graph }

  /// Paper IDs of the topic currently selected in the main window.
  var topicPapers: () -> [String] = { [] }

  private let reader = LibraryReader()
  private let scopeControl = NSSegmentedControl(
    labels: ["本项目", "全部文献库"], trackingMode: .selectOne, target: nil, action: nil)
  private let displayControl = NSSegmentedControl(
    labels: ["论文列表", "引用图"], trackingMode: .selectOne, target: nil, action: nil)
  private let finderButton = ResearchButton("在 Finder 中显示", icon: "folder", style: .quiet, target: nil, action: nil)
  private let status = NSTextField(labelWithString: " ")
  private let search = NSSearchField()
  private let results = NSTableView()
  private let detail = NSTextView()
  private let panes = NSStackView()
  private let webView = WKWebView(frame: .zero)
  private var papers: [LibraryPaper] = []
  private var relations: [LibraryRelation] = []
  private var scoped: [LibraryPaper] = []
  private var visible: [LibraryPaper] = []
  private var revision = 0
  private var detailRevision = 0
  private var scope: Scope = .topic
  private var displayMode: DisplayMode = .list

  init() {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 980, height: 620),
      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    super.init(window: window)
    window.title = "文献库"
    window.minSize = NSSize(width: 720, height: 460)
    window.isReleasedWhenClosed = false
    scopeControl.target = self
    scopeControl.action = #selector(scopeChanged)
    displayControl.target = self
    displayControl.action = #selector(displayChanged)
    finderButton.target = self
    finderButton.action = #selector(revealInFinder)
    configure(window)
    window.center()
  }

  required init?(coder: NSCoder) { nil }

  override func showWindow(_ sender: Any?) {
    super.showWindow(sender)
    window?.makeKeyAndOrderFront(sender)
    refresh()
  }

  /// Shows the interactive citation graph for one scope: the topic selected in the main window, or the whole library.
  func showGraph(topicScoped: Bool) {
    scope = topicScoped ? .topic : .all
    displayMode = .graph
    showWindow(nil)
    scopeControl.selectedSegment = topicScoped ? 0 : 1
    displayControl.selectedSegment = 1
    updateDisplay()
  }

  private func configure(_ window: NSWindow) {
    guard let content = window.contentView else { return }
    let column = NSStackView()
    column.orientation = .vertical
    column.alignment = .leading
    column.spacing = 12
    column.translatesAutoresizingMaskIntoConstraints = false
    content.addSubview(column)
    NSLayoutConstraint.activate([
      column.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
      column.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
      column.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
      column.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
    ])

    scopeControl.setAccessibilityLabel("论文范围")
    displayControl.setAccessibilityLabel("视图模式")
    let topBar = row([scopeControl, displayControl, finderButton], spacing: 10)
    column.addArrangedSubview(topBar)
    status.textColor = .secondaryLabelColor
    column.addArrangedSubview(status)
    search.placeholderString = "搜索标题、作者或 ID"
    search.setAccessibilityLabel("论文搜索")
    search.delegate = self
    column.addArrangedSubview(search)
    search.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true

    let resultColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("paper"))
    resultColumn.resizingMask = .autoresizingMask
    results.addTableColumn(resultColumn)
    results.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
    results.headerView = nil
    results.rowHeight = 44
    results.dataSource = self
    results.delegate = self
    results.setAccessibilityLabel("论文列表")
    let resultScroll = makeLibraryScrollView(for: results)
    panes.orientation = .horizontal
    panes.alignment = .top
    panes.spacing = 12
    panes.addArrangedSubview(resultScroll)
    resultScroll.widthAnchor.constraint(equalTo: panes.widthAnchor, multiplier: 0.36).isActive = true
    resultScroll.heightAnchor.constraint(equalTo: panes.heightAnchor).isActive = true

    detail.isEditable = false
    detail.isSelectable = true
    detail.isVerticallyResizable = true
    detail.autoresizingMask = [.width]
    detail.textContainer?.widthTracksTextView = true
    detail.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
    detail.textContainerInset = NSSize(width: 14, height: 12)
    detail.setAccessibilityLabel("论文详情")
    let detailScroll = makeLibraryScrollView(for: detail)
    panes.addArrangedSubview(detailScroll)
    detailScroll.heightAnchor.constraint(equalTo: panes.heightAnchor).isActive = true
    show(libraryMessageText("选择一篇论文，查看总结和来源。"))

    webView.setAccessibilityLabel("引用图")
    webView.isHidden = true

    let container = NSView()
    mount(panes, in: container)
    mount(webView, in: container)
    pin(panes, to: container)
    pin(webView, to: container)
    column.addArrangedSubview(container)
    container.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
    container.heightAnchor.constraint(equalToConstant: 460).isActive = true
    panes.widthAnchor.constraint(equalTo: container.widthAnchor).isActive = true

    search.nextKeyView = results
    results.nextKeyView = detail
    window.initialFirstResponder = search
  }

  /// Reloads the library from disk and reapplies the active scope.
  func refresh() {
    revision += 1
    let token = revision
    status.stringValue = "正在读取文献库…"
    reader.read("library-graph") { [weak self] (result: Result<LibraryGraph, Error>) in
      guard let self, token == self.revision else { return }
      switch result {
      case .success(let graph):
        self.papers = graph.papers
        self.relations = graph.relations
        self.applyScope()
      case .failure:
        self.papers = []
        self.relations = []
        self.status.stringValue = "无法读取文献库，请关闭窗口后重试"
        self.scoped = []
        self.applySearch()
      }
    }
  }

  @objc private func scopeChanged() {
    scope = scopeControl.selectedSegment == 1 ? .all : .topic
    applyScope()
  }

  @objc private func displayChanged() {
    displayMode = displayControl.selectedSegment == 1 ? .graph : .list
    updateDisplay()
  }

  @objc private func revealInFinder() {
    let library = dataDirectory().appendingPathComponent("library", isDirectory: true)
    try? FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
    if !NSWorkspace.shared.open(library) {
      show(libraryMessageText("无法打开文献库目录，请检查应用数据目录的访问权限。"))
    }
  }

  private func applyScope() {
    let topicIDs = Set(topicPapers())
    scoped = scope == .all ? papers : papers.filter { topicIDs.contains($0.id) }
    updateStatus()
    applySearch()
    if displayMode == .graph { renderGraph() }
  }

  private func updateStatus() {
    let ids = Set(scoped.map(\.id))
    let edges = relations.filter { ids.contains($0.from) && ids.contains($0.to) }
    if papers.isEmpty {
      status.stringValue = "文献库还是空的。运行一次研究，论文会保存到这里。"
    } else if scoped.isEmpty {
      status.stringValue = "本项目还没有收录论文，切换到「全部文献库」查看已入库论文。"
    } else {
      status.stringValue = "收录 \(scoped.count) 篇论文 · \(edges.count) 条引用关系"
    }
  }

  private func applySearch() {
    let term = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    visible = term.isEmpty ? scoped : scoped.filter { paper in
      [paper.id, paper.title, paper.year].contains { $0.lowercased().contains(term) }
        || paper.authors.contains { $0.lowercased().contains(term) }
    }
    if results.selectedRow >= 0 { show(libraryMessageText("选择一篇论文，查看总结和来源。")) }
    results.deselectAll(nil)
    results.reloadData()
  }

  private func updateDisplay() {
    let graph = displayMode == .graph
    search.isHidden = graph
    panes.isHidden = graph
    webView.isHidden = !graph
    if graph { renderGraph() }
  }

  private func renderGraph() {
    let topicIDs = Set(topicPapers())
    let nodes = scope == .all ? papers : papers.filter { topicIDs.contains($0.id) }
    let ids = Set(nodes.map(\.id))
    let edges = relations.filter { ids.contains($0.from) && ids.contains($0.to) }
    let dark = window?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    let payload = CitationGraphPayload(
      dark: dark,
      papers: nodes.map { .init(id: $0.id, title: $0.title, authors: $0.authors, year: $0.year) },
      relations: edges.map {
        .init(kind: $0.kind, from: $0.from, to: $0.to, author: $0.author ?? "", evidence: $0.evidence ?? "")
      })
    do {
      try webView.loadHTMLString(citationGraphHTML(payload: payload), baseURL: nil)
    } catch {
      status.stringValue = "无法生成引用图：\(error.localizedDescription)"
    }
  }

  func controlTextDidChange(_ notification: Notification) { applySearch() }

  func numberOfRows(in tableView: NSTableView) -> Int { visible.count }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    makePaperCell(visible[row])
  }

  func tableViewSelectionDidChange(_ notification: Notification) {
    detailRevision += 1
    let revision = detailRevision
    let row = results.selectedRow
    guard visible.indices.contains(row) else { return }
    show(libraryMessageText("正在读取论文…"))
    reader.read("paper-detail", fields: ["paperId": visible[row].id]) { [weak self] (result: Result<PaperDetails, Error>) in
      guard let self, self.detailRevision == revision else { return }
      switch result {
      case .success(let entry): self.show(paperDetailText(entry))
      case .failure: self.show(libraryMessageText("无法读取这篇论文。请重新选择后再打开。"))
      }
    }
  }

  private func show(_ text: NSAttributedString) {
    detail.textStorage?.setAttributedString(text)
    detail.scrollRangeToVisible(NSRange(location: 0, length: 0))
  }
}
