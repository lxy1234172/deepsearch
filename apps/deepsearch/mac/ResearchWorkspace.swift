import AppKit

private enum ResearchPalette {
  static let canvas = color(0xfdfdfe, 0x191b21)
  static let sidebar = color(0xf0f2f7, 0x22252d)
  static let surface = color(0xffffff, 0x242730)
  static let border = color(0xdfe3eb, 0x3b404d)
  static let accent = color(0x345cce, 0xa6baff)
  static let selected = color(0xe1e8fc, 0x303e63)
  static let hover = color(0xe9edf5, 0x333743)
  static let send = color(0x345cce, 0x3d62d2)

  private static func color(_ light: UInt32, _ dark: UInt32) -> NSColor {
    NSColor(name: nil) { appearance in
      let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
      return NSColor(
        srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
        blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
  }
}

private final class ResearchSurface: NSView {
  let fill: NSColor
  let radius: CGFloat
  let border: NSColor?

  init(_ fill: NSColor, radius: CGFloat = 0, border: NSColor? = nil) {
    self.fill = fill
    self.radius = radius
    self.border = border
    super.init(frame: .zero)
  }

  required init?(coder: NSCoder) { nil }

  override func draw(_ dirtyRect: NSRect) {
    let path = radius == 0
      ? NSBezierPath(rect: bounds)
      : NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
    fill.setFill()
    path.fill()
    if let border {
      border.setStroke()
      path.stroke()
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }
}

final class ResearchButton: NSButton {
  enum Style { case bordered, quiet, primary }
  private let style: Style
  private let content: NSStackView
  private var hovered = false
  private var tracking: NSTrackingArea?

  init(_ title: String, icon: String, style: Style, target: AnyObject?, action: Selector?) {
    self.style = style
    let color: NSColor = style == .primary ? .white : .labelColor
    let caption = label(title, size: 13, weight: .medium, color: color)
    caption.setAccessibilityElement(false)
    content = row([symbol(icon, size: 13, color: color), caption], spacing: 6)
    super.init(frame: .zero)
    self.title = title
    self.target = target
    self.action = action
    isBordered = false
    focusRingType = .exterior
    setButtonType(.momentaryChange)
    setAccessibilityLabel(title)
    mount(content, in: self)
    content.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
    if style == .quiet {
      content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10).isActive = true
    } else {
      content.centerXAnchor.constraint(equalTo: centerXAnchor).isActive = true
    }
  }

  required init?(coder: NSCoder) { nil }

  override var intrinsicContentSize: NSSize {
    NSSize(width: content.fittingSize.width + 24, height: 34)
  }

  override var isEnabled: Bool {
    didSet { content.alphaValue = isEnabled ? 1 : 0.58 }
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    super.hitTest(point) == nil ? nil : self
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
      owner: self)
    addTrackingArea(area)
    tracking = area
  }

  override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
  override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }

  override func draw(_ dirtyRect: NSRect) {
    let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
    let active = isEnabled && (hovered || isHighlighted)
    switch style {
    case .primary:
      ResearchPalette.send.withAlphaComponent(isEnabled ? (active ? 0.84 : 1) : 0.35).setFill()
    case .bordered:
      (active ? ResearchPalette.hover : ResearchPalette.surface).setFill()
    case .quiet:
      (active ? ResearchPalette.hover : .clear).setFill()
    }
    path.fill()
    if style == .bordered {
      ResearchPalette.border.setStroke()
      path.stroke()
    }
  }

  override func drawFocusRingMask() {
    NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()
  }

  override var focusRingMaskBounds: NSRect { bounds }
}

private final class TopicRow: NSTableRowView {
  override func drawSelection(in dirtyRect: NSRect) {
    ResearchPalette.selected.setFill()
    NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 2), xRadius: 8, yRadius: 8).fill()
  }

  override var isEmphasized: Bool {
    get { false }
    set {}
  }
}

/// The native topic sidebar, transcript, and question composer.
final class ResearchWorkspace: NSView {
  let topics = NSTableView()
  let editor = NSTextView()
  let credentials = NSButton(checkboxWithTitle: "使用 DSH 密钥", target: nil, action: nil)
  private(set) var send: NSButton!
  private(set) var stop: NSButton!
  private let heading = NSTextField(wrappingLabelWithString: "")
  private let decisions = NSButton(title: "研究记录", target: nil, action: nil)
  private let paperCount = NSTextField(labelWithString: "")
  private let placeholder = NSTextField(labelWithString: "输入研究问题…")
  private let status = NSTextField(wrappingLabelWithString: "")
  private let activity = NSProgressIndicator()
  private let empty = NSView()
  private let transcript = MarkdownTranscript()
  private let notice = NSTextField(wrappingLabelWithString: "")
  private lazy var noticeHeight = notice.heightAnchor.constraint(equalToConstant: 0)

  init(controller: DeepSearchController) {
    super.init(frame: .zero)
    let sidebar = ResearchSurface(ResearchPalette.sidebar)
    let canvas = ResearchSurface(ResearchPalette.canvas)
    let divider = ResearchSurface(ResearchPalette.border)
    let sidebarWidth = sidebar.widthAnchor.constraint(equalToConstant: 226)
    mount(sidebar, in: self)
    mount(canvas, in: self)
    mount(divider, in: self)
    NSLayoutConstraint.activate([
      sidebarWidth,
      sidebar.leadingAnchor.constraint(equalTo: leadingAnchor),
      sidebar.topAnchor.constraint(equalTo: topAnchor),
      sidebar.bottomAnchor.constraint(equalTo: bottomAnchor),
      divider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
      divider.widthAnchor.constraint(equalToConstant: 1),
      divider.topAnchor.constraint(equalTo: topAnchor),
      divider.bottomAnchor.constraint(equalTo: bottomAnchor),
      canvas.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
      canvas.trailingAnchor.constraint(equalTo: trailingAnchor),
      canvas.topAnchor.constraint(equalTo: topAnchor),
      canvas.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
    configureSidebar(sidebar, controller: controller)
    configureCanvas(canvas, controller: controller)
  }

  required init?(coder: NSCoder) { nil }

  override func layout() {
    super.layout()
    let width = heading.bounds.width
    if width > 0 && heading.preferredMaxLayoutWidth != width {
      heading.preferredMaxLayoutWidth = width
    }
  }

  private func configureSidebar(_ sidebar: NSView, controller: DeepSearchController) {
    let logo = badge("text.magnifyingglass", side: 30, iconSize: 15, radius: 9)
    let name = label("deepsearch", size: 22, weight: .medium)
    let brand = row([logo, name], spacing: 9)
    let create = ResearchButton("新建主题", icon: "plus", style: .bordered, target: controller,
      action: #selector(DeepSearchController.createTopic))
    create.keyEquivalent = "n"
    create.keyEquivalentModifierMask = .command
    let section = label("研究主题", size: 12, weight: .medium, color: .secondaryLabelColor)

    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("topic"))
    column.resizingMask = .autoresizingMask
    topics.addTableColumn(column)
    topics.style = .plain
    topics.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
    topics.headerView = nil
    topics.rowHeight = 34
    topics.intercellSpacing = .zero
    topics.backgroundColor = .clear
    topics.selectionHighlightStyle = .regular
    topics.allowsEmptySelection = false
    topics.setAccessibilityLabel("研究主题")
    topics.dataSource = controller
    topics.delegate = controller
    let list = NSScrollView()
    list.drawsBackground = false
    list.hasVerticalScroller = true
    list.documentView = topics

    let library = ResearchButton("文献库", icon: "books.vertical", style: .quiet, target: controller,
      action: #selector(DeepSearchController.showLibrary))
    let authors = ResearchButton("按作者查询", icon: "person.text.rectangle", style: .quiet, target: controller,
      action: #selector(DeepSearchController.searchAuthors))
    let rule = ResearchSurface(ResearchPalette.border)
    for view in [brand, create, section, list, rule, authors, library] { mount(view, in: sidebar) }
    NSLayoutConstraint.activate([
      brand.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 20),
      brand.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 46),
      create.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 14),
      create.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -14),
      create.topAnchor.constraint(equalTo: brand.bottomAnchor, constant: 20),
      section.leadingAnchor.constraint(equalTo: brand.leadingAnchor),
      section.topAnchor.constraint(equalTo: create.bottomAnchor, constant: 24),
      list.leadingAnchor.constraint(equalTo: create.leadingAnchor),
      list.trailingAnchor.constraint(equalTo: create.trailingAnchor),
      list.topAnchor.constraint(equalTo: section.bottomAnchor, constant: 8),
      list.bottomAnchor.constraint(equalTo: rule.topAnchor, constant: -12),
      rule.leadingAnchor.constraint(equalTo: create.leadingAnchor),
      rule.trailingAnchor.constraint(equalTo: create.trailingAnchor),
      rule.heightAnchor.constraint(equalToConstant: 1),
      rule.bottomAnchor.constraint(equalTo: authors.topAnchor, constant: -8),
      authors.leadingAnchor.constraint(equalTo: create.leadingAnchor),
      authors.trailingAnchor.constraint(equalTo: create.trailingAnchor),
      authors.bottomAnchor.constraint(equalTo: library.topAnchor),
      library.leadingAnchor.constraint(equalTo: create.leadingAnchor),
      library.trailingAnchor.constraint(equalTo: create.trailingAnchor),
      library.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -11),
    ])
  }

  private func configureCanvas(_ canvas: NSView, controller: DeepSearchController) {
    let folder = symbol("folder", size: 15, color: ResearchPalette.accent)
    heading.font = .systemFont(ofSize: 16, weight: .medium)
    heading.maximumNumberOfLines = 3
    heading.lineBreakMode = .byWordWrapping
    heading.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    heading.setContentHuggingPriority(.defaultLow, for: .horizontal)
    let sample = ResearchButton("离线样例", icon: "chevron.down", style: .bordered, target: controller,
      action: #selector(DeepSearchController.showSamples(_:)))
    sample.toolTip = "查看内置报告或运行候选论文样例"
    sample.setContentCompressionResistancePriority(.required, for: .horizontal)
    sample.setContentHuggingPriority(.required, for: .horizontal)
    paperCount.font = .systemFont(ofSize: 12)
    paperCount.textColor = .secondaryLabelColor
    paperCount.setAccessibilityLabel("当前主题收录论文数")
    paperCount.isHidden = true
    paperCount.setContentCompressionResistancePriority(.required, for: .horizontal)
    decisions.target = controller
    decisions.action = #selector(DeepSearchController.showResearchDecisions(_:))
    decisions.isHidden = true
    decisions.setContentCompressionResistancePriority(.required, for: .horizontal)
    let rule = ResearchSurface(ResearchPalette.border)

    let composer = ResearchSurface(ResearchPalette.surface, radius: 16, border: ResearchPalette.border)
    configureComposer(composer, controller: controller)
    let reader = NSView()
    configureWelcome(controller: controller)
    let header = NSView()
    for view in [folder, heading, paperCount, decisions, sample] { mount(view, in: header) }
    let compactHeader = header.heightAnchor.constraint(equalToConstant: 34)
    compactHeader.priority = .defaultLow
    for view in [header, rule, reader, composer, notice] { mount(view, in: canvas) }
    for view in [transcript, empty] { mount(view, in: reader) }
    notice.font = .systemFont(ofSize: 12)
    notice.textColor = .systemRed
    notice.isSelectable = true
    NSLayoutConstraint.activate([
      header.leadingAnchor.constraint(equalTo: canvas.leadingAnchor, constant: 24),
      header.trailingAnchor.constraint(equalTo: canvas.trailingAnchor, constant: -22),
      header.topAnchor.constraint(equalTo: canvas.topAnchor, constant: 28),
      compactHeader,
      folder.leadingAnchor.constraint(equalTo: header.leadingAnchor),
      folder.centerYAnchor.constraint(equalTo: header.centerYAnchor),
      heading.leadingAnchor.constraint(equalTo: folder.trailingAnchor, constant: 10),
      heading.trailingAnchor.constraint(equalTo: paperCount.leadingAnchor, constant: -12),
      heading.topAnchor.constraint(greaterThanOrEqualTo: header.topAnchor),
      heading.centerYAnchor.constraint(equalTo: header.centerYAnchor),
      sample.trailingAnchor.constraint(equalTo: header.trailingAnchor),
      sample.topAnchor.constraint(greaterThanOrEqualTo: header.topAnchor),
      sample.centerYAnchor.constraint(equalTo: header.centerYAnchor),
      paperCount.trailingAnchor.constraint(equalTo: decisions.leadingAnchor, constant: -8),
      decisions.centerYAnchor.constraint(equalTo: header.centerYAnchor),
      decisions.trailingAnchor.constraint(equalTo: sample.leadingAnchor, constant: -8),
      paperCount.centerYAnchor.constraint(equalTo: header.centerYAnchor),
      rule.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 12),
      rule.leadingAnchor.constraint(equalTo: canvas.leadingAnchor),
      rule.trailingAnchor.constraint(equalTo: canvas.trailingAnchor),
      rule.heightAnchor.constraint(equalToConstant: 1),
      reader.topAnchor.constraint(equalTo: rule.bottomAnchor),
      reader.bottomAnchor.constraint(equalTo: composer.topAnchor, constant: -14),
      composer.heightAnchor.constraint(equalToConstant: 118),
      composer.bottomAnchor.constraint(equalTo: notice.topAnchor, constant: -8),
      noticeHeight,
      notice.leadingAnchor.constraint(equalTo: composer.leadingAnchor),
      notice.trailingAnchor.constraint(equalTo: composer.trailingAnchor),
      notice.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -16),
    ])
    centerColumn(reader, in: canvas)
    composer.leadingAnchor.constraint(equalTo: reader.leadingAnchor).isActive = true
    composer.trailingAnchor.constraint(equalTo: reader.trailingAnchor).isActive = true
    pin(transcript, to: reader)
    pin(empty, to: reader)
  }

  private func configureWelcome(controller: DeepSearchController) {
    let emblem = badge("books.vertical", side: 52, iconSize: 24, radius: 15)
    let heading = label("你想研究什么？", size: 30, weight: .medium)
    let description = label("检索论文、梳理研究进展，或追踪引文关系。\n输入 /summary、/stats、/visualize 查看文献库内容，/clear 清空当前对话。", size: 14, color: .secondaryLabelColor)
    let suggestions = [
      ("检索代表论文", "doc.text.magnifyingglass"),
      ("梳理研究进展", "point.topleft.down.to.point.bottomright.curvepath"),
      ("比较研究方法", "square.split.2x1"),
    ].enumerated().map { index, idea in
      let button = ResearchButton(idea.0, icon: idea.1, style: .bordered, target: controller,
        action: #selector(DeepSearchController.useSuggestion(_:)))
      button.tag = index
      return button
    }
    let ideas = row(suggestions, spacing: 8)
    let group = NSStackView(views: [emblem, heading, description, ideas])
    group.orientation = .vertical
    group.alignment = .centerX
    group.spacing = 10
    group.setCustomSpacing(16, after: emblem)
    group.setCustomSpacing(22, after: description)
    mount(group, in: empty)
    NSLayoutConstraint.activate([
      group.centerXAnchor.constraint(equalTo: empty.centerXAnchor),
      group.centerYAnchor.constraint(equalTo: empty.centerYAnchor),
      group.leadingAnchor.constraint(greaterThanOrEqualTo: empty.leadingAnchor),
      group.topAnchor.constraint(greaterThanOrEqualTo: empty.topAnchor, constant: 12),
      group.bottomAnchor.constraint(lessThanOrEqualTo: empty.bottomAnchor, constant: -12),
    ])
  }

  private func configureComposer(_ composer: NSView, controller: DeepSearchController) {
    configureTextView(editor)
    editor.isRichText = false
    editor.allowsUndo = true
    editor.font = .systemFont(ofSize: 15)
    editor.textColor = .labelColor
    editor.delegate = controller
    editor.setAccessibilityLabel("研究问题")
    let input = NSScrollView()
    input.drawsBackground = false
    input.hasVerticalScroller = true
    input.documentView = editor
    placeholder.font = editor.font
    placeholder.textColor = .placeholderTextColor
    placeholder.setAccessibilityElement(false)
    credentials.font = .systemFont(ofSize: 12)
    credentials.toolTip = "勾选后使用本机 DSH 保存的 API 密钥，默认使用 DeepSearch 独立配置"
    send = ResearchButton("发送", icon: "arrow.up", style: .primary, target: controller,
      action: #selector(DeepSearchController.ask))
    send.keyEquivalent = "\r"
    send.keyEquivalentModifierMask = .command
    send.toolTip = "发送问题（⌘↩）"
    stop = ResearchButton("停止", icon: "stop.circle", style: .bordered, target: controller,
      action: #selector(DeepSearchController.stopResearch))
    stop.toolTip = "停止当前研究"
    stop.isHidden = true
    stop.setContentCompressionResistancePriority(.required, for: .horizontal)
    activity.style = .spinning
    activity.controlSize = .small
    activity.isDisplayedWhenStopped = false
    status.font = .systemFont(ofSize: 12)
    status.textColor = .secondaryLabelColor
    status.maximumNumberOfLines = 2
    let progress = row([activity, status], spacing: 5)
    let spacer = NSView()
    let actions = row([credentials, spacer, progress, stop, send], spacing: 10)
    spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
    credentials.setContentCompressionResistancePriority(.required, for: .horizontal)
    send.setContentCompressionResistancePriority(.required, for: .horizontal)
    for view in [placeholder, input, actions] { mount(view, in: composer) }
    NSLayoutConstraint.activate([
      input.topAnchor.constraint(equalTo: composer.topAnchor, constant: 14),
      input.leadingAnchor.constraint(equalTo: composer.leadingAnchor, constant: 14),
      input.trailingAnchor.constraint(equalTo: composer.trailingAnchor, constant: -12),
      input.bottomAnchor.constraint(equalTo: actions.topAnchor, constant: -4),
      placeholder.topAnchor.constraint(equalTo: input.topAnchor),
      placeholder.leadingAnchor.constraint(equalTo: input.leadingAnchor, constant: 5),
      actions.leadingAnchor.constraint(equalTo: composer.leadingAnchor, constant: 14),
      actions.trailingAnchor.constraint(equalTo: composer.trailingAnchor, constant: -10),
      actions.bottomAnchor.constraint(equalTo: composer.bottomAnchor, constant: -9),
    ])
  }

  func showTopic(_ topic: ResearchTopic) {
    heading.stringValue = topic.title
    heading.toolTip = topic.title
    let conversation = topic.activeConversation
    editor.string = conversation.draft
    editor.undoManager?.removeAllActions()
    editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
    renderTurns(conversation.turns, scrollToQuestion: true)
    showPaperCount(topic.paperIDs.count)
  }

  /// Shows how many library papers the displayed topic has recorded.
  func showPaperCount(_ count: Int) {
    paperCount.stringValue = count > 0 ? "\(count) 篇论文" : ""
    paperCount.isHidden = count == 0
  }

  func updateResearchDecisions(available: Bool, pending: Int) {
    decisions.title = pending > 0 ? "待确认（\(pending)）" : "研究记录"
    decisions.isHidden = !available
  }

  func updateComposer(busy: Bool, message: String, showProgress: Bool) {
    placeholder.isHidden = !editor.string.isEmpty
    send.isEnabled = !busy && !editor.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    credentials.isEnabled = !busy
    stop.isHidden = !busy
    status.stringValue = message
    status.isHidden = message.isEmpty
    activity.isHidden = !showProgress
    if showProgress { activity.startAnimation(nil) } else { activity.stopAnimation(nil) }
  }

  func showNotice(_ message: String) {
    notice.stringValue = message
    noticeHeight.isActive = message.isEmpty
  }

  func scrollToQuestion(at index: Int) {
    transcript.scrollToQuestion(at: index)
  }

  func renderTurns(_ turns: [ResearchTurn], scrollToQuestion: Bool = false, followOutput: Bool = false) {
    empty.isHidden = !turns.isEmpty
    transcript.isHidden = turns.isEmpty
    let target = scrollToQuestion && !turns.isEmpty ? turns.count - 1 : nil
    transcript.show(turns, scrollTo: target, followOutput: followOutput)
  }

  func topicRow() -> NSTableRowView { TopicRow() }

  func topicCell(_ title: String, topic: Int, controller: DeepSearchController) -> NSView {
    let accessibilityTitle = "在「\(title)」中新建对话"
    let add = NSButton()
    add.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)?
      .withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
    add.imagePosition = .imageOnly
    add.contentTintColor = ResearchPalette.accent
    add.isBordered = false
    add.tag = topic
    add.target = controller
    add.action = #selector(DeepSearchController.createConversation(_:))
    add.toolTip = accessibilityTitle
    add.setAccessibilityLabel(accessibilityTitle)
    return sidebarCell(title, icon: "folder", indent: 10, action: add)
  }

  func conversationCell(_ title: String) -> NSView {
    sidebarCell(title, icon: "bubble.left", indent: 27)
  }

  private func sidebarCell(_ title: String, icon: String, indent: CGFloat, action: NSButton? = nil) -> NSView {
    let glyph = symbol(icon, size: 14, color: .secondaryLabelColor)
    let text = label(title, size: 13)
    text.lineBreakMode = .byTruncatingTail
    text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let cell = NSTableCellView()
    let content = row([glyph, text], spacing: 9)
    cell.toolTip = title
    cell.textField = text
    mount(content, in: cell)
    NSLayoutConstraint.activate([
      content.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: indent),
      content.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
    ])
    if let action {
      mount(action, in: cell)
      NSLayoutConstraint.activate([
        action.widthAnchor.constraint(equalToConstant: 28),
        action.heightAnchor.constraint(equalToConstant: 28),
        action.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -3),
        action.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        content.trailingAnchor.constraint(lessThanOrEqualTo: action.leadingAnchor, constant: -4),
      ])
    } else {
      content.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -8).isActive = true
    }
    return cell
  }
}

func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular,
  color: NSColor = .labelColor) -> NSTextField {
  let view = NSTextField(labelWithString: text)
  view.font = .systemFont(ofSize: size, weight: weight)
  view.textColor = color
  return view
}

func symbol(_ name: String, size: CGFloat, color: NSColor) -> NSImageView {
  let view = NSImageView()
  view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
    .withSymbolConfiguration(.init(pointSize: size, weight: .medium))
  view.contentTintColor = color
  view.setContentHuggingPriority(.required, for: .horizontal)
  view.setContentCompressionResistancePriority(.required, for: .horizontal)
  view.setAccessibilityElement(false)
  return view
}

private func badge(_ name: String, side: CGFloat, iconSize: CGFloat, radius: CGFloat) -> NSView {
  let background = ResearchSurface(ResearchPalette.selected, radius: radius)
  let icon = symbol(name, size: iconSize, color: ResearchPalette.accent)
  mount(icon, in: background)
  NSLayoutConstraint.activate([
    background.widthAnchor.constraint(equalToConstant: side),
    background.heightAnchor.constraint(equalToConstant: side),
    icon.centerXAnchor.constraint(equalTo: background.centerXAnchor),
    icon.centerYAnchor.constraint(equalTo: background.centerYAnchor),
  ])
  return background
}

func row(_ views: [NSView], spacing: CGFloat) -> NSStackView {
  let stack = NSStackView(views: views)
  stack.orientation = .horizontal
  stack.alignment = .centerY
  stack.spacing = spacing
  return stack
}

func mount(_ child: NSView, in parent: NSView) {
  child.translatesAutoresizingMaskIntoConstraints = false
  parent.addSubview(child)
}

func pin(_ child: NSView, to parent: NSView) {
  NSLayoutConstraint.activate([
    child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
    child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
    child.topAnchor.constraint(equalTo: parent.topAnchor),
    child.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
  ])
}

private func centerColumn(_ child: NSView, in parent: NSView) {
  let fill = child.widthAnchor.constraint(equalTo: parent.widthAnchor, constant: -44)
  fill.priority = .defaultHigh
  NSLayoutConstraint.activate([
    fill,
    child.widthAnchor.constraint(lessThanOrEqualTo: parent.widthAnchor, constant: -44),
    child.widthAnchor.constraint(lessThanOrEqualToConstant: 720),
    child.centerXAnchor.constraint(equalTo: parent.centerXAnchor),
  ])
}

private func configureTextView(_ view: NSTextView) {
  view.drawsBackground = false
  view.isHorizontallyResizable = false
  view.isVerticallyResizable = true
  view.autoresizingMask = [.width]
  view.textContainer?.widthTracksTextView = true
  view.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
}
