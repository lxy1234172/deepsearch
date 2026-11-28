import AppKit

/// The「按作者查询」window: searches the local library by author and shows paper details.
final class AuthorLibraryController: NSWindowController, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
  private let search = NSSearchField()
  private let status = NSTextField(labelWithString: " ")
  private let results = NSTableView()
  private let detail = NSTextView()
  private let reader = LibraryReader()
  private var papers: [LibraryPaper] = []
  private var pendingSearch: DispatchWorkItem?
  private var searchRevision = 0
  private var detailRevision = 0

  init() {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 860, height: 580),
      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    super.init(window: window)
    window.title = "按作者查询"
    window.minSize = NSSize(width: 640, height: 440)
    window.isReleasedWhenClosed = false
    configure(window)
    window.center()
  }

  required init?(coder: NSCoder) { nil }

  override func showWindow(_ sender: Any?) {
    super.showWindow(sender)
    window?.makeKeyAndOrderFront(sender)
    window?.makeFirstResponder(search)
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

    search.placeholderString = "输入作者姓名"
    search.setAccessibilityLabel("作者姓名")
    search.delegate = self
    search.target = self
    search.action = #selector(submitSearch)
    search.sendsWholeSearchString = true
    column.addArrangedSubview(search)
    search.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
    status.textColor = .secondaryLabelColor
    column.addArrangedSubview(status)

    let panes = NSStackView()
    panes.orientation = .horizontal
    panes.alignment = .top
    panes.spacing = 12
    column.addArrangedSubview(panes)
    panes.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true

    let resultColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("paper"))
    resultColumn.resizingMask = .autoresizingMask
    results.addTableColumn(resultColumn)
    results.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
    results.headerView = nil
    results.rowHeight = 44
    results.dataSource = self
    results.delegate = self
    results.setAccessibilityLabel("匹配论文")
    let resultScroll = makeLibraryScrollView(for: results)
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
    detail.setAccessibilityLabel("论文总结和来源")
    let detailScroll = makeLibraryScrollView(for: detail)
    panes.addArrangedSubview(detailScroll)
    detailScroll.heightAnchor.constraint(equalTo: panes.heightAnchor).isActive = true
    showMessage("选择一篇论文，查看总结和来源。")

    search.nextKeyView = results
    results.nextKeyView = detail
    window.initialFirstResponder = search
  }

  func controlTextDidChange(_ notification: Notification) { queueSearch(delay: 0.22) }

  @objc private func submitSearch() { queueSearch(delay: 0) }

  private func queueSearch(delay: TimeInterval) {
    pendingSearch?.cancel()
    searchRevision += 1
    detailRevision += 1
    let revision = searchRevision
    let author = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    papers = []
    results.reloadData()
    status.stringValue = author.isEmpty ? " " : "正在查询文献库…"
    showMessage("选择一篇论文，查看总结和来源。")
    guard !author.isEmpty else { return }

    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.reader.read("author-search", fields: ["query": author]) { (result: Result<[LibraryPaper], Error>) in
        guard self.searchRevision == revision else { return }
        switch result {
        case .success(let papers):
          self.papers = papers
          self.results.reloadData()
          self.status.stringValue = papers.isEmpty ? "没有匹配的已入库论文" : "找到 \(papers.count) 篇论文"
        case .failure:
          self.status.stringValue = "无法读取文献库，请按回车重试"
        }
      }
    }
    pendingSearch = work
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
  }

  func numberOfRows(in tableView: NSTableView) -> Int { papers.count }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    makePaperCell(papers[row])
  }

  func tableViewSelectionDidChange(_ notification: Notification) {
    detailRevision += 1
    let revision = detailRevision
    let row = results.selectedRow
    guard papers.indices.contains(row) else { return }
    showMessage("正在读取论文…")
    reader.read("paper-detail", fields: ["paperId": papers[row].id]) { [weak self] (result: Result<PaperDetails, Error>) in
      guard let self, self.detailRevision == revision else { return }
      switch result {
      case .success(let entry): self.showPaper(entry)
      case .failure: self.showMessage("无法读取这篇论文。请重新查询后再打开。")
      }
    }
  }

  private func showMessage(_ message: String) {
    show(libraryMessageText(message))
  }

  private func showPaper(_ entry: PaperDetails) {
    show(paperDetailText(entry))
  }

  private func show(_ text: NSAttributedString) {
    detail.textStorage?.setAttributedString(text)
    detail.scrollRangeToVisible(NSRange(location: 0, length: 0))
  }
}
