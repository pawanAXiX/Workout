import Foundation

package struct CoachPreset: Identifiable, Equatable, Sendable {
    package let id: String
    package let title: String
    package let symbol: String
    package let accessibilityLabel: String
    package let accessibilityHint: String
    package let request: String

    package init(id: String, title: String, symbol: String, accessibilityLabel: String,
                 accessibilityHint: String, request: String) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityHint = accessibilityHint
        self.request = request
    }

    package static let all: [CoachPreset] = [
        CoachPreset(
            id: "review-history",
            title: "Review all workout history",
            symbol: "clock.arrow.circlepath",
            accessibilityLabel: "Review all workout history",
            accessibilityHint: "Inserts a short editable request to review your history. Nothing is sent until you review and send it.",
            request: "Review all my workout history and tell me what stands out."
        ),
        CoachPreset(
            id: "update-this",
            title: "Update workout",
            symbol: "pencil.line",
            accessibilityLabel: "Update this workout or exercise",
            accessibilityHint: "Inserts a short editable request to update this. Nothing changes until you review and confirm the proposal.",
            request: "Help me update this. Ask what to change, then prepare it for review."
        ),
        CoachPreset(
            id: "change-this",
            title: "Change schedule",
            symbol: "arrow.triangle.2.circlepath",
            accessibilityLabel: "Change this workout or schedule",
            accessibilityHint: "Inserts a short editable request to change this. Ask for details if unclear; changes are reviewed first.",
            request: "Help me change my schedule. Ask which workout or date, then prepare a review."
        ),
        CoachPreset(
            id: "get-review",
            title: "Get review",
            symbol: "checkmark.seal",
            accessibilityLabel: "Get a review of my program",
            accessibilityHint: "Inserts a short editable request for a review. Suggestions stay proposals until you review and confirm them.",
            request: "Review my program and recent training, then suggest improvements for review."
        ),
        CoachPreset(
            id: "add-workout",
            title: "Add workout",
            symbol: "plus.rectangle.on.rectangle",
            accessibilityLabel: "Add a workout to my program",
            accessibilityHint: "Inserts a short editable request to add a workout. Ask for details; nothing is saved until you review and confirm it.",
            request: "Help me add a workout. Ask for details, then prepare a draft to review."
        ),
        CoachPreset(
            id: "add-exercise",
            title: "Add exercise",
            symbol: "dumbbell",
            accessibilityLabel: "Add an exercise to a workout",
            accessibilityHint: "Inserts a short editable request to add an exercise. Ask where if unclear; nothing is saved until you review and confirm it.",
            request: "Help me add an exercise. Ask where if unclear, then prepare it for review."
        )
    ]

    package static func preset(id: String) -> CoachPreset? {
        all.first { $0.id == id }
    }
}
