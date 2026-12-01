import AppKit

/// The journal projection carried by the existing JSON-lines bridge.
struct ResearchSnapshot: Decodable {
  struct Decision: Decodable {
    struct Option: Decodable {
      let id: String
      let name: String
      let detail: String
      let benefit: String?
      let risk: String?
      let evidenceIds: [String]?
    }

    struct Evidence: Decodable {
      let id: String
      let source: String
      let excerpt: String
    }

    struct Review: Decodable {
      struct Finding: Decodable { let detail: String }
      let severity: String
      let findings: [Finding]
    }

    struct Feedback: Decodable {
      let action: String
      let option: Option?
      let text: String
      let reason: String
      let outcome: String?
      let resolvedAt: Int?
      let revision: String?
    }

    struct Autonomy: Decodable {
      let level: String
      let impact: String
      let reversibility: String
      let independentSources: Int
      let coverage: String
      let disagreement: String
      let consequence: String?
    }

    let autonomy: Autonomy?
    let number: Int
    let phase: String
    let action: String
    let question: String
    let proposal: String
    let reason: String
    let rationale: String
    let options: [Option]
    let recommended: String
    let evidence: [Evidence]
    let review: Review?
    let feedback: Feedback?
  }

  let id: String
  let status: String
  let phase: String?
  let canRetry: Bool
  let completed: [String]
  let pending: Int?
  let decisions: [Decision]

  var current: Decision? { decisions.first { $0.number == pending } }

  var progress: String {
    let phase = Self.phaseName(phase)
    return completed.isEmpty ? phase : "\(phase) · 已完成 \(completed.count) 项"
  }

  static func phaseName(_ phase: String?) -> String {
    switch phase {
    case "scope": return "研究范围"
    case "evidence": return "证据核验"
    case "synthesis": return "综合与审查"
    default: return "准备研究"
    }
  }
}

/// Displays the pending decision first, then prior decisions and their responses.
@MainActor
func showResearchSheet(
  _ snapshot: ResearchSnapshot, at window: NSWindow, canRun: Bool,
  submit: @escaping (ResearchFeedback?) -> Void
) {
  let alert = NSAlert()
  let current = snapshot.current
  let canRespond = canRun && current != nil
  let canRetry = canRun && snapshot.canRetry
  alert.messageText = current?.autonomy?.level == "L3" ? "需要你做出关键决定" :
    (current == nil ? "研究记录" : "待人工确认")
  alert.informativeText = snapshot.progress
  let submitButton = canRespond ? alert.addButton(withTitle: "提交并继续") : nil
  if canRetry { alert.addButton(withTitle: "恢复研究") }
  alert.addButton(withTitle: "关闭")

  let document = NSMutableAttributedString()
  let names = ["paper-search": "论文检索", "paper-summary": "内容总结", "paper-analysis": "论文分析",
    "paper-relations": "关系抽取", "research-review": "独立审查"]
  let completed = snapshot.completed.compactMap { names[$0] }.joined(separator: "、")
  if !completed.isEmpty { appendLibraryText("已完成　\(completed)\n\n", to: document) }
  let actionNames = ["CONTINUE": "继续", "GATHER_EVIDENCE": "补充证据", "REPLAN": "重新规划",
    "REQUEST_HUMAN": "人工确认", "STOP": "停止",
    "accept": "接受", "reject": "拒绝", "modify": "修改", "research": "进一步调研"]
  let levels = ["L0": "自主", "L1": "自主并通知", "L2": "待人工确认", "L3": "由人工决定"]
  let impacts = ["low": "低", "material": "明显", "high": "高"]
  let reversibility = ["easy": "容易回退", "costly": "回退需返工", "irreversible": "不可逆"]
  let coverage = ["adequate": "充分", "not-required-yet": "当前阶段无需外部来源",
    "insufficient": "不足", "conflicting": "结论冲突"]
  let disagreement = ["supported": "支持", "qualified": "有保留", "opposed": "反对", "objection": "有阻塞问题",
    "unassessed": "当前阶段无独立判断"]
  if snapshot.decisions.isEmpty { appendLibraryText("当前没有已提交的检查点。", to: document) }
  for item in snapshot.decisions.reversed() {
    let action = actionNames[item.action] ?? item.action
    let level = item.autonomy.map { " · \($0.level) \(levels[$0.level] ?? "")" } ?? ""
    appendLibraryText("#\(item.number)  \(ResearchSnapshot.phaseName(item.phase)) · \(action)\(level)\n",
      to: document, font: .systemFont(ofSize: 14, weight: .semibold))
    appendLibraryText("\(item.question)\n\n判断理由　\(item.reason)\nAgent 建议　\(item.proposal)\n", to: document)
    if let autonomy = item.autonomy {
      appendLibraryText("影响 \(impacts[autonomy.impact] ?? autonomy.impact) · \(reversibility[autonomy.reversibility] ?? autonomy.reversibility)\n",
        to: document)
      appendLibraryText("证据 \(coverage[autonomy.coverage] ?? autonomy.coverage) · 独立来源 \(autonomy.independentSources) · 审查 \(disagreement[autonomy.disagreement] ?? autonomy.disagreement)\n",
        to: document)
      if let consequence = autonomy.consequence { appendLibraryText("后果与回退成本　\(consequence)\n", to: document) }
    }
    for option in item.options {
      let marker = option.id == item.recommended ? "（推荐）" : ""
      appendLibraryText("• \(option.name)\(marker)　\(option.detail)\n", to: document)
      if let benefit = option.benefit { appendLibraryText("  收益　\(benefit)\n", to: document) }
      if let risk = option.risk { appendLibraryText("  风险与代价　\(risk)\n", to: document) }
      if let ids = option.evidenceIds, !ids.isEmpty {
        appendLibraryText("  证据　\(ids.joined(separator: "、"))\n", to: document)
      }
    }
    appendLibraryText("推荐理由　\(item.rationale)\n", to: document)
    for source in item.evidence {
      appendLibraryText("\(source.id)　\(source.excerpt)\n\(source.source)\n", to: document, links: true)
    }
    if let review = item.review {
      for finding in review.findings { appendLibraryText("独立审查　\(finding.detail)\n", to: document) }
      if review.severity == "unavailable" { appendLibraryText("本轮未取得有效的独立审查。\n", to: document) }
    }
    if let answer = item.feedback {
      appendLibraryText("用户决定　\(actionNames[answer.action] ?? answer.action) \(answer.option?.name ?? "")\n",
        to: document)
      if !answer.text.isEmpty { appendLibraryText("修改或补充　\(answer.text)\n", to: document) }
      if !answer.reason.isEmpty { appendLibraryText("用户理由　\(answer.reason)\n", to: document) }
      if let resolved = answer.resolvedAt { appendLibraryText("应用检查点　#\(resolved)\n", to: document) }
      if let revision = answer.revision { appendLibraryText("调整内容　\(revision)\n", to: document) }
      if answer.outcome == "unresolved" { appendLibraryText("任务结束时尚未解决此事项。\n", to: document) }
    }
    appendLibraryText("\n", to: document)
  }

  let scroll = NSTextView.scrollableTextView()
  let panel = NSView(frame: NSRect(x: 0, y: 0, width: 430, height: canRespond ? 358 : 270))
  scroll.frame = NSRect(x: 0, y: canRespond ? 125 : 0, width: 430, height: canRespond ? 233 : 270)
  if let reader = scroll.documentView as? NSTextView {
    reader.isEditable = false
    reader.isSelectable = true
    reader.textStorage?.setAttributedString(document)
    reader.setAccessibilityLabel("确认事项与历史决策")
  }
  panel.addSubview(scroll)
  alert.accessoryView = panel

  let form = current.flatMap { decision in
    submitButton.map { ResearchDecisionForm(decision: decision, submit: $0, panel: panel) }
  }
  alert.beginSheetModal(for: window) { answer in
    guard answer == .alertFirstButtonReturn else { return }
    if canRetry { submit(nil) }
    if let feedback = form?.feedback { submit(feedback) }
  }
}

/// Keeps drafts in the confirmation sheet while validating the selected action.
@MainActor
private final class ResearchDecisionForm: NSObject, NSTextFieldDelegate {
  let decision: ResearchSnapshot.Decision
  let submit: NSButton
  let action = NSPopUpButton(frame: NSRect(x: 0, y: 89, width: 148, height: 26), pullsDown: false)
  let option = NSPopUpButton(frame: NSRect(x: 153, y: 89, width: 277, height: 26), pullsDown: false)
  let text = NSTextField(frame: NSRect(x: 0, y: 60, width: 430, height: 22))
  let reason = NSTextField(frame: NSRect(x: 0, y: 32, width: 430, height: 22))
  let preference = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26), pullsDown: false)

  init(decision: ResearchSnapshot.Decision, submit: NSButton, panel: NSView) {
    self.decision = decision
    self.submit = submit
    super.init()
    action.addItems(withTitles: ["选择操作", "接受", "拒绝", "修改", "进一步调研"])
    option.addItem(withTitle: "选择候选方案")
    option.addItems(withTitles: decision.options.enumerated().map { "\($0.offset + 1). \($0.element.name)" })
    let explicit = decision.autonomy?.level == "L3"
    action.selectItem(at: explicit ? 0 : 1)
    option.selectItem(at: explicit ? 0 : (decision.options.firstIndex { $0.id == decision.recommended } ?? 0) + 1)
    text.placeholderString = "修改内容或补充的条件"
    reason.placeholderString = "决定理由"
    preference.addItems(withTitles: ["相似任务沿用默认策略", "相似任务优先咨询我", "相似任务优先自主执行"])
    preference.selectItem(at: 0)
    action.setAccessibilityLabel("人工操作")
    option.setAccessibilityLabel("接受的候选方案")
    text.setAccessibilityLabel("修改内容或补充的条件")
    reason.setAccessibilityLabel("决定理由")
    preference.setAccessibilityLabel("相似任务偏好")
    for control in [action, option] {
      control.target = self
      control.action = #selector(updateSubmit)
    }
    text.delegate = self
    reason.delegate = self
    for view in [action, option, text, reason, preference] as [NSView] { panel.addSubview(view) }
    updateSubmit()
  }

  private var selectedAction: String? {
    let actions = ["accept", "reject", "modify", "research"]
    let index = action.indexOfSelectedItem - 1
    return actions.indices.contains(index) ? actions[index] : nil
  }

  var feedback: ResearchFeedback? {
    guard let choice = selectedAction else { return nil }
    let index = option.indexOfSelectedItem - 1
    let responseText = text.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    let responseReason = reason.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    if choice == "accept" && !decision.options.indices.contains(index) { return nil }
    if choice == "modify" && responseText.isEmpty { return nil }
    if decision.autonomy != nil && ["reject", "modify"].contains(choice) && responseReason.isEmpty { return nil }
    if responseText.utf16.count > 4000 || responseReason.utf16.count > 4000 { return nil }
    let preferences: [String?] = [nil, "consult", "autonomous"]
    let selection = preference.indexOfSelectedItem
    return ResearchFeedback(number: decision.number, action: choice,
      option: choice == "accept" ? decision.options[index].id : nil,
      text: responseText, reason: responseReason, preference: preferences.indices.contains(selection) ? preferences[selection] : nil)
  }

  @objc private func updateSubmit() {
    let needsReason = decision.autonomy != nil && ["reject", "modify"].contains(selectedAction ?? "")
    reason.placeholderString = needsReason ? "拒绝或修改理由（必填）" : "决定理由（可选）"
    option.isEnabled = selectedAction == "accept"
    submit.isEnabled = feedback != nil
  }

  func controlTextDidChange(_ notification: Notification) { updateSubmit() }
}
