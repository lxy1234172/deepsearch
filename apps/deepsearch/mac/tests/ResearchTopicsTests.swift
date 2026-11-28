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
    print("Verified legacy migration, separate conversations, and restart recovery.")
  }
}
