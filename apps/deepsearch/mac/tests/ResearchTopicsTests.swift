import Foundation

@main
struct ResearchTopicsTests {
  static func main() throws {
    let legacy = Data("""
      {
        "general": {
          "id": "11111111-1111-1111-1111-111111111111",
          "title": "综合研究",
          "draft": "",
          "turns": []
        },
        "named": [{
          "id": "22222222-2222-2222-2222-222222222222",
          "title": "llm幻觉",
          "draft": "旧对话的草稿",
          "turns": [
            {"question": "原始问题", "state": "complete", "report": "**原始报告**", "papers": ["paper-a"]},
            {"question": "中断的问题", "state": "running"}
          ]
        }],
        "selected": "22222222-2222-2222-2222-222222222222"
      }
      """.utf8)
    var topics = try JSONDecoder().decode(ResearchTopics.self, from: legacy)
    let earlier = ConversationLocation(topic: 1, conversation: 0)
    let later = ConversationLocation(topic: 1, conversation: 1)
    precondition(topics.selected == topics[1].id)
    precondition(topics[1].conversations.count == 1)
    precondition(topics[earlier].draft == "旧对话的草稿")
    precondition(topics[earlier].turns[0].report == "**原始报告**")

    topics[1].conversations.append(ResearchConversation())
    topics[1].selectedConversation = 1
    precondition(topics[later].turns.isEmpty && topics[later].draft.isEmpty)
    precondition(topics[later].searchRequest(query: "新问题", topic: topics[1].title).history == nil)
    topics[later].draft = "新对话的草稿"
    var turn = ResearchTurn(question: "新问题")
    turn.state = .complete
    turn.papers = ["paper-a", "paper-b"]
    topics[later].turns.append(turn)
    topics[earlier].turns[0].report = "旧对话中的回复"

    let saved = try JSONEncoder().encode(topics)
    var reopened = try JSONDecoder().decode(ResearchTopics.self, from: saved)
    reopened.recoverInterruptedTurns()
    precondition(reopened[1].selectedConversation == 1)
    precondition(reopened[1].activeConversation.draft == "新对话的草稿")
    precondition(reopened[1].paperIDs == ["paper-a", "paper-b"])
    precondition(reopened[earlier].title == "原始问题")
    precondition(reopened[earlier].draft == "旧对话的草稿")
    precondition(reopened[earlier].turns[0].report == "旧对话中的回复")
    precondition(reopened[earlier].turns[1].state == .failed)
    precondition(reopened[later].turns == [turn])
    let followUp = reopened[earlier].searchRequest(query: "详细讲讲第二篇论文", topic: reopened[1].title)
    precondition(followUp.history == [ResearchContextTurn(question: "原始问题", report: "旧对话中的回复")])
    let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(followUp)) as? [String: Any]
    precondition(payload?["mode"] as? String == "search")
    precondition(payload?["query"] as? String == "详细讲讲第二篇论文")
    precondition(payload?["topic"] as? String == reopened[1].title)
    precondition(payload?["history"] as? [[String: String]] == [["question": "原始问题", "report": "旧对话中的回复"]])
    reopened[earlier].turns = []
    precondition(reopened[earlier].searchRequest(query: "清空后的问题", topic: nil).history == nil)

    verifyBoundedHistory()
    print("Verified legacy migration, separate conversations, restart recovery, and bounded follow-up history.")
  }

  private static func verifyBoundedHistory() {
    let report = "1. 第一篇\n2. 第二篇\n" + String(repeating: "论文🔬", count: 2_000) + "\n来源：https://example.org/paper"
    var conversation = ResearchConversation()
    for index in 0..<4 {
      var turn = ResearchTurn(question: "第\(index)轮 " + String(repeating: "问题", count: 100))
      turn.state = index == 3 ? .incomplete : .complete
      turn.report = report
      conversation.turns.append(turn)
    }
    for state: ResearchTurn.State in [.command, .failed, .stopped, .running, .complete] {
      var turn = ResearchTurn(question: "排除的记录")
      turn.state = state
      turn.report = state == .complete ? " \n" : "诊断信息或部分输出"
      conversation.turns.append(turn)
    }
    let history = conversation.searchRequest(query: "详细讲讲第二篇论文", topic: nil).history ?? []
    precondition(history.count == 3)
    for (index, turn) in history.enumerated() {
      precondition(turn.question.hasPrefix("第\(index + 1)轮 "))
      precondition(turn.question.utf8.count <= 512)
      precondition(turn.report.utf8.count <= (index == 2 ? 12 : 3) * 1024)
      precondition(turn.report.hasPrefix("1. 第一篇\n2. 第二篇"))
      precondition(turn.report.hasSuffix("来源：https://example.org/paper"))
      precondition(!turn.report.contains("\u{FFFD}"))
    }
    precondition(history[2].report.utf8.count > history[1].report.utf8.count)
  }
}
