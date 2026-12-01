import AppKit

func dataDirectory() -> URL {
  if let override = ProcessInfo.processInfo.environment["DEEPSEARCH_DATA_DIR"], !override.isEmpty {
    return URL(fileURLWithPath: override, isDirectory: true).standardizedFileURL
  }
  return FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/DeepSearch", isDirectory: true)
}

private struct ResearchRun {
  let process: Process
  let location: ConversationLocation
  let turnIndex: Int
  var status = "正在启动…"
  var pending = Data()
  var exitStatus: Int32?
  var reachedEOF = false
  var result: (ResearchTurn.State, String)?
  var research: ResearchSnapshot?
  private struct ResearchEvent: Decodable { let value: ResearchSnapshot }
  /// Coordinator text committed so far; shown live and kept when the run stops.
  private(set) var streamed = ""
  /// Paper IDs reported by the run's committed library writes, merged into the turn on completion.
  private(set) var paperIDs: [String] = []

  /// Consumes one stdout chunk; returns whether streamed output grew.
  mutating func consume(_ data: Data) -> Bool {
    var streamedNew = false
    pending.append(data)
    while let index = pending.firstIndex(of: 10) {
      let line = Data(pending.prefix(upTo: index))
      pending.removeSubrange(...index)
      guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
        let type = object["type"] as? String
      else { continue }
      if type == "research" {
        research = (try? JSONDecoder().decode(ResearchEvent.self, from: line))?.value ?? research
        continue
      }
      guard let text = object["text"] as? String else { continue }
      switch type {
      case "paused": result = (.waiting, text)
      case "stopped": result = (.stopped, text)
      case "final": result = (.complete, text)
      case "final_incomplete": result = (.incomplete, text)
      case "error": result = (.failed, text)
      case "cancelled":
        result = (.stopped, streamed.isEmpty ? "已停止本次研究。" : streamed + "\n\n已停止本次研究。")
      case "text":
        streamed += streamed.isEmpty ? text : "\n\n" + text
        streamedNew = true
      case "status": status = text
      case "library-papers":
        if let payload = text.data(using: .utf8),
          let ids = try? JSONSerialization.jsonObject(with: payload) as? [String] {
          for id in ids where !paperIDs.contains(id) { paperIDs.append(id) }
        }
      default: break
      }
    }
    return streamedNew
  }
}

/// Owns topic and conversation selection and saves results to their originating conversations.
final class DeepSearchController: NSObject, NSWindowDelegate, NSApplicationDelegate, NSTableViewDataSource,
  NSTableViewDelegate, NSTextViewDelegate {
  private enum SidebarItem: Equatable {
    case topic(Int)
    case conversation(ConversationLocation)
  }

  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 1050, height: 720),
    styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
    backing: .buffered, defer: false)
  private lazy var workspace = ResearchWorkspace(controller: self)
  private lazy var authorLibrary = AuthorLibraryController()
  private lazy var libraryBrowser: LibraryBrowserController = {
    let browser = LibraryBrowserController()
    browser.topicPapers = { [weak self] in self?.topicPaperIDs ?? [] }
    return browser
  }()
  private var topics = ResearchTopics()
  private var row = 0
  private var location: ConversationLocation {
    ConversationLocation(topic: row, conversation: topics[row].selectedConversation)
  }
  private var sidebarItems: [SidebarItem] = []
  private var updatingSidebar = false
  private var run: ResearchRun?
  private var researchStatuses: [String: String] = [:]
  private var pendingCommands: [UUID: ConversationLocation] = [:]
  private let reader = LibraryReader()
  private var canSave = true
  private let directory = dataDirectory()
  private var topicsFile: URL { directory.appendingPathComponent("research-topics.json") }

  override init() {
    super.init()
    window.title = "deepsearch"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.contentMinSize = NSSize(width: 700, height: 520)
    window.isMovableByWindowBackground = true
    window.delegate = self
    window.contentView = workspace
    window.initialFirstResponder = workspace.editor
    loadTopics()
    let selectedRow = topics.rows.firstIndex { $0.id == topics.selected } ?? 0
    selectTopic(selectedRow)
  }

  private func loadTopics() {
    do {
      topics = try JSONDecoder().decode(ResearchTopics.self, from: Data(contentsOf: topicsFile))
      topics.recoverInterruptedTurns()
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
      return
    } catch {
      canSave = false
      workspace.showNotice("无法读取已保存的研究主题，本次更改仅保留在当前窗口。")
    }
  }

  private func saveTopics() {
    guard canSave else { return }
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
      try JSONEncoder().encode(topics).write(to: topicsFile, options: .atomic)
      workspace.showNotice("")
    } catch {
      workspace.showNotice("无法保存研究主题，请检查应用数据目录的写入权限。")
    }
  }

  private func saveDraft() {
    topics[location].draft = workspace.editor.string
  }

  private func selectTopic(_ index: Int, conversation: Int? = nil, highlightTopic: Bool = false) {
    row = index
    topics.selected = topics[index].id
    if let conversation { topics[index].selectedConversation = conversation }
    reloadSidebar(revealSelection: true, highlightTopic: highlightTopic)
    workspace.showTopic(topics[index])
    updateComposer()
  }

  private func reloadSidebar(revealSelection: Bool = false, highlightTopic: Bool = false) {
    updatingSidebar = true
    defer { updatingSidebar = false }
    sidebarItems = topics.rows.indices.flatMap { index -> [SidebarItem] in
      let topic: SidebarItem = .topic(index)
      guard index == row, topics[index].conversations.count > 1 else { return [topic] }
      let history = topics[index].conversations.indices.reversed().map {
        SidebarItem.conversation(ConversationLocation(topic: index, conversation: $0))
      }
      return [topic] + history
    }
    workspace.topics.reloadData()
    let expanded = topics[row].conversations.count > 1
    let selected: SidebarItem = expanded && !highlightTopic ? .conversation(location) : .topic(row)
    if let sidebarRow = sidebarItems.firstIndex(of: selected) {
      workspace.topics.selectRowIndexes(IndexSet(integer: sidebarRow), byExtendingSelection: false)
      if revealSelection { workspace.topics.scrollRowToVisible(sidebarRow) }
    }
  }

  private func topicIndex(for title: String) -> Int {
    if let existing = topics.rows.firstIndex(where: { $0.title == title }) { return existing }
    topics.named.append(ResearchTopic(title: title))
    return topics.named.count
  }

  @objc func createConversation(_ sender: NSButton) {
    saveDraft()
    let topic = sender.tag
    let conversation = topics[topic].conversations.count
    topics[topic].conversations.append(ResearchConversation())
    selectTopic(topic, conversation: conversation)
    saveTopics()
    window.makeFirstResponder(workspace.editor)
  }

  @objc func createTopic() {
    let dialog = NSAlert()
    dialog.messageText = "新建研究主题"
    dialog.informativeText = "为要研究的方向起一个名字。"
    let create = dialog.addButton(withTitle: "创建")
    create.isEnabled = false
    dialog.addButton(withTitle: "取消")
    let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
    input.placeholderString = "例如：多模态大模型"
    input.setAccessibilityLabel("主题名称")
    dialog.accessoryView = input
    dialog.window.initialFirstResponder = input
    let observation = NotificationCenter.default.addObserver(
      forName: NSControl.textDidChangeNotification, object: input, queue: .main
    ) { [weak input, weak create] _ in
      MainActor.assumeIsolated {
        guard let title = input?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        create?.isEnabled = !title.isEmpty
      }
    }
    dialog.beginSheetModal(for: window) { [weak self] response in
      NotificationCenter.default.removeObserver(observation)
      guard let self, response == .alertFirstButtonReturn else { return }
      let title = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !title.isEmpty else { return }
      self.saveDraft()
      self.selectTopic(self.topicIndex(for: title))
      self.saveTopics()
      self.window.makeFirstResponder(self.workspace.editor)
    }
  }

  func numberOfRows(in tableView: NSTableView) -> Int { sidebarItems.count }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    switch sidebarItems[row] {
    case .topic(let topic): workspace.topicCell(topics[topic].title, topic: topic, controller: self)
    case .conversation(let location): workspace.conversationCell(topics[location].title)
    }
  }

  func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
    workspace.topicRow()
  }

  func tableViewSelectionDidChange(_ notification: Notification) {
    let index = workspace.topics.selectedRow
    guard !updatingSidebar, sidebarItems.indices.contains(index) else { return }
    saveDraft()
    switch sidebarItems[index] {
    case .topic(let topic): selectTopic(topic, highlightTopic: true)
    case .conversation(let location): selectTopic(location.topic, conversation: location.conversation)
    }
    saveTopics()
  }

  func textDidChange(_ notification: Notification) { updateComposer() }

  func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
    guard commandSelector == #selector(NSResponder.insertNewline(_:)),
      let event = NSApp.currentEvent, !event.modifierFlags.contains(.shift),
      !textView.hasMarkedText() else { return false }
    ask()
    return true
  }

  @objc func useSuggestion(_ sender: NSButton) {
    let subject = row == 0 ? "【研究方向】" : "「\(topics[row].title)」"
    let suggestions = [
      "请检索\(subject)的代表性论文，说明每篇论文的主要贡献。",
      "请梳理\(subject)近三年的研究进展，指出仍待解决的问题。",
      "请比较\(subject)中常用的研究方法，说明各自的优点、局限和适用场景。",
    ]
    let editor = workspace.editor
    window.makeFirstResponder(editor)
    let range = NSRange(location: editor.string.utf16.count, length: 0)
    editor.setSelectedRange(range)
    editor.insertText((editor.string.isEmpty ? "" : "\n") + suggestions[sender.tag], replacementRange: range)
    if row == 0, let placeholder = editor.string.range(of: subject, options: .backwards) {
      editor.setSelectedRange(NSRange(placeholder, in: editor.string))
    }
    updateComposer()
  }

  @objc func ask() {
    let question = workspace.editor.string.trimmingCharacters(in: .whitespacesAndNewlines)
    guard run == nil, !question.isEmpty, pendingResearchCount == 0 else { return }
    workspace.editor.string = ""
    workspace.editor.undoManager?.removeAllActions()
    saveDraft()
    // Setting `.string` does not raise textDidChange, so restore the composer placeholder here.
    updateComposer()
    if question.hasPrefix("/") {
      runCommand(question)
    } else {
      let request = topics[location].searchRequest(query: question, topic: row == 0 ? nil : topics[row].title)
      startResearch(request, question: question)
    }
  }

  /// Library commands handled locally when input starts with `/` instead of starting a research run.
  private func runCommand(_ input: String) {
    let command = input.split(whereSeparator: \.isWhitespace).first.map(String.init)?.lowercased() ?? input
    switch command {
    case "/clear": clearConversation()
    case "/summary": appendSummary()
    case "/stats": appendStats()
    case "/visualize": openCitationGraph()
    default:
      workspace.showNotice("未知命令 \(command)。支持 /clear 清空对话、/summary 论文总结、/stats 文献库统计、/visualize 引用关系图。")
    }
  }

  /// Empties the selected conversation and discards its outstanding command replies.
  private func clearConversation() {
    let cleared = location
    pendingCommands = pendingCommands.filter { $0.value != cleared }
    topics[cleared].turns = []
    saveTopics()
    reloadSidebar()
    workspace.renderTurns(topics[cleared].turns)
    workspace.showPaperCount(topics[row].paperIDs.count)
    workspace.showNotice("已清空当前对话，其他对话和文献库仍保留。")
  }

  /// Appends a `/stats` reply with library-wide counts and the current topic's share.
  private func appendStats() {
    let token = UUID()
    pendingCommands[token] = location
    reader.read("library-graph") { [weak self] (result: Result<LibraryGraph, Error>) in
      guard let self, let origin = self.pendingCommands.removeValue(forKey: token) else { return }
      let report: String
      switch result {
      case .success(let graph): report = self.libraryStatsReport(graph, topicRow: origin.topic)
      case .failure: report = "无法读取文献库，请稍后重试。"
      }
      self.appendCommandTurn(at: origin, question: "/stats", report: report)
    }
  }

  private func libraryStatsReport(_ graph: LibraryGraph, topicRow: Int) -> String {
    let topicIDs = Set(topics[topicRow].paperIDs)
    let topicCount = graph.papers.filter { topicIDs.contains($0.id) }.count
    let citations = graph.relations.filter { $0.kind == "cites" }.count
    let sharedAuthors = graph.relations.filter { $0.kind == "shared_author" }.count
    return """
      ### 文献库统计

      - 论文总数：\(graph.papers.count) 篇
      - 当前主题收录：\(topicCount) 篇
      - 引用关系：\(citations) 条
      - 共同作者关系：\(sharedAuthors) 条
      """
  }

  /// Appends a `/summary` reply with saved content summaries for the topic's papers, or the whole library.
  private func appendSummary() {
    let token = UUID()
    pendingCommands[token] = location
    reader.read("library-summaries") { [weak self] (result: Result<LibrarySummaries, Error>) in
      guard let self, let origin = self.pendingCommands.removeValue(forKey: token) else { return }
      let report: String
      switch result {
      case .success(let library): report = self.librarySummaryReport(library, topicRow: origin.topic)
      case .failure: report = "无法读取文献库，请稍后重试。"
      }
      self.appendCommandTurn(at: origin, question: "/summary", report: report)
    }
  }

  private func librarySummaryReport(_ library: LibrarySummaries, topicRow: Int) -> String {
    let topicIDs = Set(topics[topicRow].paperIDs)
    let scoped = library.papers.filter { topicIDs.contains($0.id) }
    guard !library.papers.isEmpty else { return "文献库还是空的。运行一次研究，论文和内容总结会保存到这里。" }
    let papers = scoped.isEmpty ? library.papers : scoped
    let scope = scoped.isEmpty
      ? "当前主题还没有收录论文，以下是文献库全部 \(papers.count) 篇论文的总结。"
      : "以下是当前主题收录的 \(papers.count) 篇论文的总结。"
    let summaries = Dictionary(library.summaries.map { ($0.paperId, $0) }, uniquingKeysWith: { first, _ in first })
    let entries = papers.flatMap { paper -> [String] in
      let metadata = ([paper.year].filter { !$0.isEmpty } + paper.authors).joined(separator: " · ")
      let body = summaries[paper.id].flatMap { $0.content.isEmpty ? nil : $0.content } ?? "还没有保存内容总结。"
      return ["", "**\(paper.title)**", metadata, "", body]
    }
    return (["### 论文总结", "", scope] + entries).joined(separator: "\n")
  }

  /// Opens the citation graph for the current topic, or the whole library when the topic has no papers.
  private func openCitationGraph() {
    let topicCount = topics[row].paperIDs.count
    libraryBrowser.showGraph(topicScoped: topicCount > 0)
    let scope = topicCount > 0 ? "当前主题的 \(topicCount) 篇论文" : "全部文献库"
    appendCommandTurn(at: location, question: "/visualize",
      report: "已打开引用关系图（\(scope)）。实线为引用关系（引用方 → 被引方），虚线为共同作者关系；可在窗口中切换范围。")
  }

  /// Records a local command reply in the conversation that submitted it.
  private func appendCommandTurn(at origin: ConversationLocation, question: String, report: String) {
    var turn = ResearchTurn(question: question)
    turn.state = .command
    turn.report = report
    topics[origin].turns.append(turn)
    saveTopics()
    if origin.topic == row { reloadSidebar() }
    if origin == location {
      workspace.renderTurns(topics[origin].turns, scrollToQuestion: true)
    }
  }

  @objc func showSamples(_ sender: NSButton) {
    let menu = NSMenu()
    menu.autoenablesItems = false
    let report = menu.addItem(withTitle: "LLM 幻觉研究报告", action: #selector(openHallucinationSample),
      keyEquivalent: "")
    report.target = self
    let live = menu.addItem(withTitle: "运行候选论文样例（需要模型密钥）", action: #selector(runSample),
      keyEquivalent: "")
    live.target = self
    live.isEnabled = run == nil
    let y = sender.isFlipped ? sender.bounds.maxY + 4 : sender.bounds.minY - 4
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: y), in: sender)
  }

  @objc private func openHallucinationSample() {
    guard let file = Bundle.main.url(forResource: "llm-hallucination", withExtension: "md"),
      let report = try? String(contentsOf: file, encoding: .utf8), !report.isEmpty
    else {
      workspace.showNotice("无法读取内置研究报告，请重新安装 DeepSearch。")
      return
    }
    let title = "llm幻觉"
    var turn = ResearchTurn(question: "请检索「\(title)」的代表性论文，说明每篇论文的主要贡献。")
    turn.state = .complete
    turn.report = report
    saveDraft()
    let topic = topicIndex(for: title)
    let conversation: Int
    let turnIndex: Int
    if let existing = topics[topic].conversations.firstIndex(where: { $0.turns.contains(turn) }),
      let index = topics[topic].conversations[existing].turns.firstIndex(of: turn) {
      conversation = existing
      turnIndex = index
    } else {
      conversation = topics[topic].selectedConversation
      let sample = ConversationLocation(topic: topic, conversation: conversation)
      turnIndex = topics[sample].turns.count
      topics[sample].turns.append(turn)
    }
    selectTopic(topic, conversation: conversation)
    workspace.scrollToQuestion(at: turnIndex)
    saveTopics()
  }

  @objc private func runSample() {
    guard run == nil else { return }
    startResearch(ResearchRequest(mode: .sample), question: "运行候选论文样例")
  }

  @objc func showLibrary() {
    libraryBrowser.showWindow(nil)
  }

  @objc func searchAuthors() {
    authorLibrary.showWindow(nil)
  }

  /// Paper IDs recorded for the topic currently selected in the sidebar.
  var topicPaperIDs: [String] { topics[row].paperIDs }

  @objc func stopResearch() {
    guard let task = run?.process, task.isRunning else { return }
    run?.status = "正在停止…"
    updateComposer()
    // SIGTERM lets run.mjs forward the stop to the backend and report `cancelled`.
    task.terminate()
  }

  private var pendingResearchCount: Int {
    topics[location].turns.filter { turn in
      if let id = turn.taskID, let status = researchStatuses[id] { return status == "awaiting_human" }
      return turn.state == .waiting
    }.count
  }

  @objc func showResearchDecisions(_ sender: NSButton) {
    let turns = topics[location].turns
    let indices = turns.indices.reversed().filter { turns[$0].taskID != nil }
    if indices.count == 1, let index = indices.first {
      openResearchDecision(at: index)
      return
    }
    let menu = NSMenu()
    for index in indices {
      let turn = turns[index]
      let waiting = turn.state == .waiting ? "待确认 · " : ""
      let item = NSMenuItem(title: waiting + String(turn.question.prefix(55)),
        action: #selector(openResearchDecisionFromMenu(_:)), keyEquivalent: "")
      item.target = self
      item.tag = index
      menu.addItem(item)
    }
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
  }

  @objc private func openResearchDecisionFromMenu(_ item: NSMenuItem) {
    openResearchDecision(at: item.tag)
  }

  private func openResearchDecision(at index: Int) {
    let origin = location
    guard topics[origin].turns.indices.contains(index), let id = topics[origin].turns[index].taskID else { return }
    reader.read("research-status", fields: ["taskId": id]) { [weak self] (result: Result<ResearchSnapshot, Error>) in
      guard let self, self.location == origin, self.window.attachedSheet == nil,
        self.topics[origin].turns.indices.contains(index), self.topics[origin].turns[index].taskID == id
      else { return }
      guard case let .success(snapshot) = result else {
        self.workspace.showNotice("无法读取研究状态，请检查本地研究日志。")
        return
      }
      self.researchStatuses[id] = snapshot.status
      self.updateComposer()
      showResearchSheet(snapshot, at: self.window, canRun: self.run == nil) { [weak self] answer in
        guard let self, self.run == nil else { return }
        if let answer, answer.action == "modify", answer.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          self.workspace.showNotice("请填写修改内容，再提交确认。")
          return
        }
        self.saveDraft()
        self.topics[origin].turns[index].state = .running
        self.saveTopics()
        let request = ResearchRequest(mode: answer == nil ? .retry : .respond, taskId: id, response: answer)
        self.launchResearch(request, at: origin, turnIndex: index)
      }
    }
  }

  private func updateComposer() {
    let current = run?.location == location
    let pending = pendingResearchCount
    let message = current ? [run?.status, run?.research?.progress].compactMap { $0 }.joined(separator: " · ")
      : (run != nil ? "另一个对话正在研究" : (pending > 0 ? "等待人工确认" : ""))
    workspace.updateComposer(busy: run != nil, message: message, showProgress: current)
    if pending > 0 { workspace.send.isEnabled = false }
    workspace.updateResearchDecisions(available: topics[location].turns.contains { $0.taskID != nil }, pending: pending)
  }

  private func startResearch(_ request: ResearchRequest, question: String) {
    saveDraft()
    let origin = location
    let turnIndex = topics[origin].turns.count
    var turn = ResearchTurn(question: question)
    var payload = request
    if request.mode == .search {
      payload.taskId = UUID().uuidString.lowercased()
      turn.taskID = payload.taskId
    }
    if workspace.credentials.state == .on { payload.useDshCredential = true }
    topics[origin].turns.append(turn)
    saveTopics()
    reloadSidebar()
    workspace.renderTurns(topics[origin].turns, scrollToQuestion: true)
    launchResearch(payload, at: origin, turnIndex: turnIndex)
  }

  private func launchResearch(_ request: ResearchRequest, at origin: ConversationLocation, turnIndex: Int) {
    let task: Process
    do {
      task = try makeDeepSearchTask()
    } catch {
      completeResearch(at: origin, turnIndex: turnIndex, result: (.failed, "应用资源缺失，请重新安装 DeepSearch。"))
      return
    }
    let input = Pipe()
    let pipe = Pipe()
    task.standardInput = input
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    run = ResearchRun(process: task, location: origin, turnIndex: turnIndex)
    updateComposer()

    pipe.fileHandleForReading.readabilityHandler = { [weak self, weak task] handle in
      let data = handle.availableData
      if data.isEmpty { handle.readabilityHandler = nil }
      DispatchQueue.main.async { [weak self, weak task] in
        guard let self, let task, self.run?.process === task else { return }
        if data.isEmpty {
          self.run?.reachedEOF = true
        } else {
          if self.run?.consume(data) == true { self.refreshStream() }
          if let snapshot = self.run?.research { self.researchStatuses[snapshot.id] = snapshot.status }
          self.updateComposer()
        }
        self.finishIfReady()
      }
    }
    task.terminationHandler = { [weak self] task in
      DispatchQueue.main.async {
        guard let self, self.run?.process === task else { return }
        self.run?.exitStatus = task.terminationStatus
        self.finishIfReady()
      }
    }

    do {
      let data = try JSONEncoder().encode(request)
      try task.run()
      try input.fileHandleForWriting.write(contentsOf: data + Data([10]))
      try input.fileHandleForWriting.close()
    } catch {
      let failure: (ResearchTurn.State, String) = (.failed, "启动失败：\(error.localizedDescription)")
      if task.isRunning {
        run?.result = failure
        task.terminate()
      } else {
        pipe.fileHandleForReading.readabilityHandler = nil
        run = nil
        completeResearch(at: origin, turnIndex: turnIndex, result: failure)
      }
    }
  }

  private func finishIfReady() {
    guard let run, run.reachedEOF, let exitStatus = run.exitStatus else { return }
    let recordedPapers = run.paperIDs
    self.run = nil
    let result = run.pending.isEmpty ? run.result : nil
    completeResearch(at: run.location, turnIndex: run.turnIndex, result: result ?? (.failed,
      exitStatus == 0 ? "未收到完整报告，可以重新提问。" : "运行失败（\(exitStatus)），请检查配置后重试。"),
      papers: recordedPapers)
  }

  /// Shows coordinator text as it arrives so a long research run streams its progress.
  private func refreshStream() {
    guard let run else { return }
    guard topics[run.location].turns[run.turnIndex].report != run.streamed else { return }
    topics[run.location].turns[run.turnIndex].report = run.streamed
    if run.location == location {
      workspace.renderTurns(topics[run.location].turns, followOutput: true)
    }
  }

  /// Commits the run outcome and its paper IDs to the turn that started it.
  private func completeResearch(
    at origin: ConversationLocation, turnIndex: Int, result: (ResearchTurn.State, String), papers: [String] = []
  ) {
    var turn = topics[origin].turns[turnIndex]
    turn.state = result.0
    turn.report = result.1
    for id in papers where !turn.papers.contains(id) {
      turn.papers.append(id)
    }
    topics[origin].turns[turnIndex] = turn
    saveDraft()
    saveTopics()
    if origin.topic == row {
      workspace.showPaperCount(topics[row].paperIDs.count)
    }
    if origin == location {
      workspace.renderTurns(topics[origin].turns, scrollToQuestion: false)
    }
    updateComposer()
  }

  func windowWillClose(_ notification: Notification) { NSApplication.shared.terminate(nil) }

  func applicationWillTerminate(_ notification: Notification) {
    saveDraft()
    saveTopics()
    if let task = run?.process, task.isRunning { task.terminate() }
  }
}

@main
private struct DeepSearchApplication {
  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let mainMenu = NSMenu()
    let appItem = NSMenuItem()
    mainMenu.addItem(appItem)
    let appMenu = NSMenu()
    appMenu.addItem(
      withTitle: "退出 DeepSearch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    let editItem = NSMenuItem()
    mainMenu.addItem(editItem)
    let editMenu = NSMenu(title: "编辑")
    editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
    let redo = editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "z")
    redo.keyEquivalentModifierMask = [.command, .shift]
    editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    editItem.submenu = editMenu
    app.mainMenu = mainMenu
    let controller = DeepSearchController()
    app.delegate = controller
    controller.window.center()
    controller.window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)
    app.run()
  }
}
