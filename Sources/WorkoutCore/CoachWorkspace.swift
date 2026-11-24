import Foundation

package struct CoachMessage: Codable, Identifiable, Sendable {
    package var id = UUID()
    package var role: ChatTurn.Role
    package var text: String
    package var createdAt = Date()
    package var proposalJSON: String?
    package var proposalStatus: String?
    package var isError: Bool?

    package init(role: ChatTurn.Role, text: String) { self.role = role; self.text = text }

    package var proposal: ChangeProposal? {
        if let proposalJSON { return try? JSONDecoder().decode(ChangeProposal.self, from: Data(proposalJSON.utf8)) }
        return ProgramChanges.extract(text).proposal
    }

    package var displayText: String { ProgramChanges.extract(text).displayText }
    package var canConvert: Bool {
        let lower = text.lowercased()
        return role == .assistant && isError != true && proposal == nil && text.count > 200
            && ["sets", "reps", "add ", "replace", "swap", "increase", "reduce", "remove", "rest time"].contains { lower.contains($0) }
    }
}

package struct CoachConversation: Codable, Identifiable, Sendable {
    package var id = UUID()
    package var title = "New chat"
    package var createdAt = Date()
    package var updatedAt = Date()
    package var messages: [CoachMessage] = []
    package init() {}
}

package struct CoachWorkspace: Codable, Sendable {
    package var conversations: [CoachConversation] = []
    package var selectedID: UUID?
    package var consentedProviders: Set<UUID> = []
    package var lastProgramSnapshot: Program?
    package var lastAppliedMessageID: UUID?
    package var lastAppliedProgramRevision: Date?
    package init() {}

    package var current: CoachConversation? { conversations.first { $0.id == selectedID } }

    package mutating func newConversation() {
        let conversation = CoachConversation()
        conversations.append(conversation)
        selectedID = conversation.id
    }

    package mutating func add(_ message: CoachMessage, to id: UUID) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        if message.role == .user && conversations[index].messages.isEmpty {
            conversations[index].title = String(message.text.prefix(40))
        }
        conversations[index].messages.append(message)
        conversations[index].messages = Array(conversations[index].messages.suffix(200))
        conversations[index].updatedAt = .now
    }

    package mutating func updateMessage(_ message: CoachMessage) {
        for index in conversations.indices {
            if let position = conversations[index].messages.firstIndex(where: { $0.id == message.id }) {
                conversations[index].messages[position] = message
                conversations[index].updatedAt = .now
                return
            }
        }
    }

    package mutating func clearCurrent() {
        guard let id = selectedID else { return }
        conversations.removeAll { $0.id == id }
        selectedID = conversations.last?.id
    }
}
