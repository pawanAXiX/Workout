import Foundation
import Testing
@testable import WorkoutCore

struct CoachReplyFlowTests {
    @Test func retryReusesStoppedPromptAndReplacesOnlyTheFailedAttempt() throws {
        var workspace = CoachWorkspace()
        workspace.newConversation()
        let id = try #require(workspace.selectedID)
        let original = try #require(workspace.current?.replyPlan(for: .send("Review my training")))
        workspace.add(original.prompt, to: id)

        let interrupted = try #require(workspace.current?.replyPlan(for: .retry(original.prompt.id)))
        #expect(interrupted.history.map(\.id) == [original.prompt.id])
        #expect(interrupted.replaces == nil)

        var stopped = CoachMessage(role: .assistant, text: "Reply stopped.")
        stopped.isError = true
        stopped.wasStopped = true
        stopped.replyTo = original.prompt.id
        workspace.completeReply(stopped, in: id, replacing: nil)

        let retry = try #require(workspace.current?.replyPlan(for: .retry(stopped.id)))
        #expect(retry.prompt.id == original.prompt.id)
        #expect(retry.replaces == stopped.id)
        #expect(retry.history.map(\.id) == [original.prompt.id])

        var answer = CoachMessage(role: .assistant, text: "Training review")
        answer.replyTo = retry.prompt.id
        workspace.completeReply(answer, in: id, replacing: retry.replaces)
        #expect(workspace.current?.messages.map(\.id) == [original.prompt.id, answer.id])
        #expect(workspace.current?.recoverableMessageID == nil)
    }

    @Test func regenerationRetainsAnswerAndDoesNotExposeReplacementActions() throws {
        var workspace = CoachWorkspace()
        workspace.newConversation()
        let id = try #require(workspace.selectedID)
        let first = try #require(workspace.current?.replyPlan(for: .send("Review my program")))
        workspace.add(first.prompt, to: id)

        var answer = CoachMessage(role: .assistant, text: "First reply")
        answer.replyTo = first.prompt.id
        answer.actionResults = [0: "Program opened"]
        workspace.completeReply(answer, in: id, replacing: nil)
        let regeneration = try #require(workspace.current?.replyPlan(for: .regenerate(answer.id)))
        #expect(regeneration.alternative)
        #expect(regeneration.replaces == nil)
        #expect(regeneration.history.map(\.id) == [first.prompt.id])

        var alternative = CoachMessage(role: .assistant, text: """
            Another answer.
            ```myworkout-tools
            {"replies":["Tell me more"],"actions":[{"kind":"openScreen","screen":"today"}]}
            ```
            """)
        alternative.replyTo = regeneration.prompt.id
        alternative.isAlternativeReply = true
        workspace.completeReply(alternative, in: id, replacing: nil)

        #expect(workspace.current?.messages.map(\.id) == [first.prompt.id, answer.id, alternative.id])
        #expect(workspace.current?.replyPlan(for: .regenerate(answer.id)) == nil)
        #expect(workspace.current?.regeneratableMessageID == alternative.id)
        #expect(alternative.controls?.actions == nil)
        #expect(alternative.followUps == ["Tell me more"])
        #expect(alternative.proposal == nil)

        let next = try #require(workspace.current?.replyPlan(for: .send("Tell me more")))
        #expect(next.turns.count == 3)
        let assistant = try #require(next.turns.first(where: { $0.role == .assistant }))
        #expect(assistant.text.contains("Program opened"))
        #expect(assistant.text.contains("Another answer."))
    }

    @Test func legacyChatsDecodeAndRetainRecovery() throws {
        let old = """
            {"conversations":[{"id":"A0000000-0000-4000-8000-000000000001","title":"Old chat","createdAt":0,"updatedAt":0,
            "messages":[{"id":"A0000000-0000-4000-8000-000000000002","role":"user","text":"Help","createdAt":0},
            {"id":"A0000000-0000-4000-8000-000000000003","role":"assistant","text":"Network error","createdAt":0,"isError":true}]}],
            "selectedID":"A0000000-0000-4000-8000-000000000001","consentedProviders":[]}
            """
        let workspace = try JSONDecoder().decode(CoachWorkspace.self, from: Data(old.utf8))
        let conversation = try #require(workspace.current)
        let failed = try #require(conversation.recoverableMessageID)
        #expect(conversation.replyPlan(for: .retry(failed))?.prompt.text == "Help")
        #expect(conversation.regeneratableMessageID == nil)
    }
}

extension CoachReplyFlowTests {
    @Test func attachmentContentsAreIncludedOnlyForTheRequestedPrompt() throws {
        var conversation = CoachConversation()
        let attachment = CoachAttachment(kind: .file, name: "notes.txt", content: "private attachment text")
        let initial = try #require(conversation.replyPlan(for: .sendAttached("Review", [attachment], nil)))
        #expect(try #require(initial.turns.last).text.contains("private attachment text"))
        conversation.messages = [initial.prompt]
        let retry = try #require(conversation.replyPlan(for: .retry(initial.prompt.id)))
        #expect(try #require(retry.turns.last).text.contains("private attachment text"))
        let next = try #require(conversation.replyPlan(for: .send("Another question")))
        #expect(!next.turns.contains { $0.text.contains("private attachment text") })
        #expect(next.turns.contains { $0.text.contains("notes.txt") })
        let decoded = try JSONDecoder().decode(CoachMessage.self, from: JSONEncoder().encode(initial.prompt))
        #expect(decoded.attachments?.first?.content == "private attachment text")
    }
}
