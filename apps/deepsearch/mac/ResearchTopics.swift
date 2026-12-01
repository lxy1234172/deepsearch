import Foundation

/// One prior research exchange sent to the runner, in display order.
struct ResearchContextTurn: Encodable, Equatable {
  let question: String
  let report: String
}

/// The research input written to the runner's stdin.
struct ResearchRequest: Encodable {
  enum Mode: String, Encodable {
    case search, sample
    case respond = "research-respond"
    case retry = "research-retry"
  }

  let mode: Mode
  var query: String? = nil
  var topic: String? = nil
  var history: [ResearchContextTurn]? = nil
  var useDshCredential: Bool? = nil
  var taskId: String? = nil
  var response: ResearchFeedback? = nil
}

/// Human choices are scoped to a numbered checkpoint of the existing task.
struct ResearchFeedback: Encodable {
  let number: Int
  let action: String
  let option: String?
  let text: String
  let reason: String
  let preference: String?
}

/// One question or local command and its saved result.
struct ResearchTurn: Codable, Equatable {
  enum State: String, Codable {
    case running, waiting, complete, incomplete, failed, stopped, command
  }

  let question: String
  var state: State = .running
  var report = ""
  var taskID: String?
  /// Library paper IDs whose writes this run reported; absent in files saved before tracking.
  var papers: [String] = []

  init(question: String) {
    self.question = question
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    question = try container.decode(String.self, forKey: .question)
    state = try container.decodeIfPresent(State.self, forKey: .state) ?? .running
    report = try container.decodeIfPresent(String.self, forKey: .report) ?? ""
    taskID = try container.decodeIfPresent(String.self, forKey: .taskID)
    papers = try container.decodeIfPresent([String].self, forKey: .papers) ?? []
  }
}

/// The draft and transcript for one conversation in a research topic.
struct ResearchConversation: Codable {
  var draft = ""
  var turns: [ResearchTurn] = []

  var title: String {
    turns.first(where: { !$0.question.hasPrefix("/") })?.question ?? turns.first?.question ?? "新对话"
  }

  /// Builds a follow-up from up to three reports, within the UTF-8 limits checked by run.mjs.
  func searchRequest(query: String, topic: String?) -> ResearchRequest {
    let eligible = turns.reversed().lazy.filter {
      ($0.state == .complete || $0.state == .incomplete) &&
        !$0.report.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    let newestFirst = eligible.prefix(3).enumerated().map { index, turn in
      ResearchContextTurn(
        question: Self.excerpt(turn.question, byteLimit: 512),
        report: Self.excerpt(turn.report, byteLimit: index == 0 ? 12 * 1024 : 3 * 1024)
      )
    }
    return ResearchRequest(mode: .search, query: query, topic: topic,
      history: newestFirst.isEmpty ? nil : Array(newestFirst.reversed()))
  }

  /// Preserves report openings and trailing references when a UTF-8 excerpt is needed.
  private static func excerpt(_ text: String, byteLimit: Int) -> String {
    let bytes = text.utf8
    guard bytes.count > byteLimit else { return text }
    let marker = "\n[… 内容已截断 …]\n"
    let available = byteLimit - marker.utf8.count
    let tailCount = available / 4
    var headEnd = bytes.index(bytes.startIndex, offsetBy: available - tailCount)
    var tailStart = bytes.index(bytes.endIndex, offsetBy: -tailCount)
    while bytes[headEnd] & 0xc0 == 0x80 { bytes.formIndex(before: &headEnd) }
    while bytes[tailStart] & 0xc0 == 0x80 { bytes.formIndex(after: &tailStart) }
    return String(decoding: bytes[..<headEnd], as: UTF8.self) + marker
      + String(decoding: bytes[tailStart...], as: UTF8.self)
  }
}

/// A topic's conversations in creation order and the conversation last open in that topic.
struct ResearchTopic: Codable, Identifiable {
  let id: UUID
  let title: String
  var conversations = [ResearchConversation()]
  var selectedConversation = 0

  var activeConversation: ResearchConversation { conversations[selectedConversation] }

  /// Library paper IDs recorded across this topic's conversations, in first-seen order.
  var paperIDs: [String] {
    var seen = Set<String>()
    return conversations.flatMap(\.turns).flatMap(\.papers).filter { seen.insert($0).inserted }
  }

  init(title: String) {
    id = UUID()
    self.title = title
  }

  private enum CodingKeys: String, CodingKey {
    case id, title, conversations, selectedConversation, draft, turns
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(UUID.self, forKey: .id)
    title = try container.decode(String.self, forKey: .title)
    if container.contains(.conversations) {
      conversations = try container.decode([ResearchConversation].self, forKey: .conversations)
      selectedConversation = try container.decode(Int.self, forKey: .selectedConversation)
      guard conversations.indices.contains(selectedConversation) else {
        throw DecodingError.dataCorruptedError(forKey: .selectedConversation, in: container,
          debugDescription: "The selected conversation must exist in its topic.")
      }
    } else {
      let draft = try container.decodeIfPresent(String.self, forKey: .draft) ?? ""
      let turns = try container.decodeIfPresent([ResearchTurn].self, forKey: .turns) ?? []
      conversations = [ResearchConversation(draft: draft, turns: turns)]
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(title, forKey: .title)
    try container.encode(conversations, forKey: .conversations)
    try container.encode(selectedConversation, forKey: .selectedConversation)
  }
}

/// A conversation address stays valid because topics and conversations are append-only.
struct ConversationLocation: Equatable {
  let topic: Int
  let conversation: Int
}

/// The topic list and its selection, persisted in research-topics.json.
struct ResearchTopics: Codable {
  var general = ResearchTopic(title: "综合研究")
  var named: [ResearchTopic] = []
  var selected: UUID?

  var rows: [ResearchTopic] { [general] + named }

  subscript(row: Int) -> ResearchTopic {
    get { row == 0 ? general : named[row - 1] }
    set {
      if row == 0 { general = newValue } else { named[row - 1] = newValue }
    }
  }

  subscript(location: ConversationLocation) -> ResearchConversation {
    get { self[location.topic].conversations[location.conversation] }
    set { self[location.topic].conversations[location.conversation] = newValue }
  }

  /// Marks interrupted research in any saved conversation so it can be read on restart.
  mutating func recoverInterruptedTurns() {
    for row in rows.indices {
      var topic = self[row]
      for conversation in topic.conversations.indices {
        for index in topic.conversations[conversation].turns.indices
          where topic.conversations[conversation].turns[index].state == .running {
          topic.conversations[conversation].turns[index].state = .failed
          let hasTask = topic.conversations[conversation].turns[index].taskID != nil
          topic.conversations[conversation].turns[index].report = hasTask
            ? "上次运行已中断。打开「研究记录」查看是否能继续。"
            : "上次运行已中断，可以重新提问。"
        }
      }
      self[row] = topic
    }
  }
}
