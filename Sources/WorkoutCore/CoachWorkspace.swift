import Foundation

package struct CoachMessage: Codable, Identifiable, Sendable {
    package var id = UUID()
    package var role: ChatTurn.Role
    package var text: String
    package var createdAt = Date()
    package var proposalJSON: String?
    package var proposalStatus: String?
    var proposalProgramID: UUID?
    var proposalProgramRevision: Date?
    package var isError: Bool?
    package var usesVerifiedGuideResults: Bool?
    package var videoSearchStatus: String?
    package var videoSearchRetryExercises: [String]?
    package var videoSearchRetryMatch: WorkoutVideoMatch?
    package var videoSearchRetryScope: WorkoutVideoScope?
    package var foundVideos: [CoachVideoResult]?
    package var generatedFollowUps: [String]?
    package var actionResults: [Int: String]?
    package var failedActions: [Int: String]?
    package var appActionsCollapsed: Bool?
    var carriedActions: [CoachAction]?
    var carriedSequenceComplete: Bool?
    package var actionWorkoutID: UUID?
    package var actionProgramID: UUID?
    package var actionDay: String?
    var actionNutrientCatalog: [NutrientDefinition]?
    var actionLibraryRevisions: [UUID: Date]?
    var actionHistoryRevisions: [UUID: Date]?
    var actionMetricRevisions: [UUID: Date]?
    var actionEquipmentState: String?
    var actionWorkoutRevision: Date?
    var actionProgramRevisions: [UUID: Date]?
    var actionProgramIDsByName: [String: UUID]?

    package init(role: ChatTurn.Role, text: String) { self.role = role; self.text = text }

    package static func guideSearch(_ action: CoachAction) -> Self {
        var message = CoachMessage(role: .assistant, text: "I’ll check for exercise guides. You can review the results before saving them.")
        message.carriedActions = [action]
        message.usesVerifiedGuideResults = true
        return message
    }

    package static func foodPhoto(_ entry: NutritionEntry, catalog: [NutrientDefinition]) -> Self {
        var action = CoachAction(kind: .logNutrition, day: entry.dayKey, label: entry.label)
        action.kcal = entry.kcal
        // Keep partial breakdowns optional until the reviewed photo action is saved.
        action.nutrientAmounts = entry.nutrientAmounts
        action.photoAssumptions = entry.photoAssumptions
        action.proteinG = entry.proteinG; action.carbsG = entry.carbsG; action.fatG = entry.fatG
        let lines = catalog.map { definition in
            let value: Double? = switch definition.id {
            case "protein": entry.proteinG
            case "carbs": entry.carbsG
            case "fat": entry.fatG
            default: entry.nutrientAmounts?[definition.id]
            }
            return definition.name + ": " + (value.map { $0.formatted() + " " + definition.unit } ?? "Unknown")
        }.joined(separator: "\n")
        var message = Self(role: .assistant, text: "Estimated \(entry.label ?? "food"): \(entry.kcal.formatted()) kcal\n" + lines + "\n\n" + (entry.photoAssumptions ?? "") + "\n\nSave this to nutrition for \(entry.dayKey)?")
        message.carriedActions = [action]
        return message
    }

    package var proposal: ChangeProposal? {
        if let proposalJSON { return try? JSONDecoder().decode(ChangeProposal.self, from: Data(proposalJSON.utf8)) }
        return ProgramChanges.extract(CoachActionProtocol.parse(text).body).proposal
    }

    package var controls: CoachReplyControls? {
        guard role == .assistant, isError != true else { return nil }
        var parsed = CoachActionProtocol.parse(text).controls
        if let carriedActions {
            if parsed == nil { parsed = CoachReplyControls() }
            parsed?.actions = carriedActions
            parsed?.completeActionSequence = carriedSequenceComplete
            parsed?.callIDs = nil
        }
        return parsed
    }

    package var followUps: [String] {
        let supplied = controls?.suggestions ?? []
        return supplied.isEmpty ? generatedFollowUps ?? [] : supplied
    }

    package var displayText: String {
        guard role == .assistant else { return text }
        return CoachVideoResults.parse(ProgramChanges.extract(CoachActionProtocol.parse(text).body).displayText).body
    }

    package var videoResults: [CoachVideoResult] {
        guard role == .assistant, isError != true else { return [] }
        if usesVerifiedGuideResults == true { return foundVideos ?? [] }
        let parsed = CoachVideoResults.parse(ProgramChanges.extract(CoachActionProtocol.parse(text).body).displayText).results
        return CoachVideoResults.merge((foundVideos ?? []) + parsed)
    }

    package var contextText: String {
        let results = (actionResults ?? [:]).sorted { $0.key < $1.key }.map { "[App action \($0.key + 1): \($0.value)]" }
        let failures = (failedActions ?? [:]).sorted { $0.key < $1.key }.map { "[App action \($0.key + 1) failed: \($0.value)]" }
        var parts = [text]
        if let carriedActions, let data = try? JSONEncoder().encode(carriedActions) {
            parts.append("[App actions prepared earlier in this turn] " + String(decoding: data, as: UTF8.self))
        }
        return (parts + results + failures).joined(separator: "\n")
    }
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
    package var videoAssignments: [String: String]?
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

    package func conversation(_ action: CoachAction, fallbackID: UUID? = nil) throws -> CoachConversation {
        let matches = conversations.filter { chat in
            if let id = action.entryID { return chat.id == id }
            if let title = action.name { return chat.title.caseInsensitiveCompare(title) == .orderedSame }
            return chat.id == fallbackID
        }
        guard matches.count == 1, let chat = matches.first else {
            throw FileFormatError.message("Choose one saved conversation by its exact title or ID.")
        }
        return chat
    }

    package mutating func clearCurrent() {
        if let selectedID { deleteConversation(selectedID) }
    }

    package mutating func deleteConversation(_ id: UUID) {
        guard let chat = conversations.first(where: { $0.id == id }) else { return }
        let messageIDs = Set(chat.messages.map { $0.id.uuidString })
        videoAssignments = videoAssignments?.filter { key, _ in
            guard let end = key.firstIndex(of: "|") else { return true }
            return !messageIDs.contains(String(key[..<end]))
        }
        conversations.removeAll { $0.id == id }
        if selectedID == id { selectedID = conversations.last?.id }
    }
}
