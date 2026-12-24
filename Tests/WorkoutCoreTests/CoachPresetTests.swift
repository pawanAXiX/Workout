import Testing
@testable import WorkoutCore

@Test func coachPresetsExposeTheSixShortQuickActions() {
    let presets = CoachPreset.all
    #expect(presets.count == 6)
    let titles = presets.map { $0.title.lowercased() }
    for expected in ["review all workout history", "update workout", "change schedule", "get review", "add workout", "add exercise"] {
        #expect(titles.contains { $0.contains(expected) })
    }
}

@Test func coachPresetsHaveUniqueStableIdentifiers() {
    let ids = CoachPreset.all.map(\.id)
    #expect(Set(ids).count == ids.count)
    for id in ids {
        #expect(!id.isEmpty)
        #expect(id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        #expect(CoachPreset.preset(id: id)?.id == id)
    }
    #expect(CoachPreset.preset(id: "missing-preset") == nil)
}

@Test func coachPresetsUseDistinctSymbolsAndShortTitles() {
    let presets = CoachPreset.all
    let symbols = presets.map(\.symbol)
    #expect(symbols.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
    #expect(Set(symbols).count == symbols.count)
    for preset in presets {
        #expect(!preset.title.isEmpty)
        #expect(preset.title.count <= 28)
        #expect(!preset.title.contains("\n"))
    }
}

@Test func coachPresetsHaveDescriptiveAccessibleMetadata() {
    let presets = CoachPreset.all
    let labels = presets.map(\.accessibilityLabel)
    #expect(labels.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
    #expect(Set(labels).count == labels.count)
    for preset in presets {
        #expect(!preset.accessibilityHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        #expect(preset.accessibilityLabel != preset.id)
        #expect(preset.accessibilityLabel.count > preset.id.count)
        #expect(!preset.accessibilityHint.contains("\n"))
    }
}

@Test func coachPresetRequestsAreShortDistinctAndReviewOriented() {
    let presets = CoachPreset.all
    let requests = presets.map(\.request)
    #expect(Set(requests).count == requests.count)
    for preset in presets {
        #expect(!preset.request.isEmpty)
        #expect(preset.request.count <= 90)
        #expect(!preset.request.contains("\n"))
        #expect(!preset.request.contains("Create a new workout program"))
        #expect(!preset.request.contains("How many calories should I eat?"))
        #expect(!preset.request.contains("What should I change on Pull day?"))
    }
    for preset in presets where preset.id != "review-history" {
        let request = preset.request.lowercased()
        #expect(request.contains("review") || request.contains("ask") || request.contains("confirm") || request.contains("prepare"))
    }
}
