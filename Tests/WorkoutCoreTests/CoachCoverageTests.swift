import Foundation
import Testing

@testable import WorkoutCore

private func object(_ text: String) throws -> [String: Any] {
  try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
}

@Test func appStateDiscoveryUsesWhitelistedMetadataAndSharingRules() throws {
  var log = TrainingLog()
  var provider = AIProvider(name: "Configured AI")
  provider.baseURL = "https://private-endpoint.example.com"
  provider.model = "saved-model"
  provider.isActive = true
  log.aiProviders = [provider]
  log.coachReferences = [
    .init(title: "Private disabled title", text: "PRIVATE_DISABLED_TEXT", enabled: false)
  ]
  log.dailyCalorieTarget = 2156
  log.logMetric(79, kind: .weight)
  var settings = ProjectionSettings()
  settings.trainingPreferences = TrainingPreferences()
  log.settings = settings
  var workspace = CoachWorkspace()
  workspace.newConversation()
  let id = try #require(workspace.selectedID)
  workspace.add(.init(role: .assistant, text: "PRIVATE_MESSAGE_BODY"), to: id)
  var runtime = CoachAppRuntime()
  runtime.videoSource = .webSearch
  runtime.videoMatch = .veryLow
  runtime.settingsRetry = .init(scope: .missing, exercises: ["Flat Barbell Bench Press"])
  runtime.googleConnected = true
  let action = CoachAction(kind: .getAppState, label: "bench")
  let result = try LocalCoachTools.read(
    action, from: log, workspace: workspace, runtime: runtime, conversationID: id)
  let json = try object(result)
  #expect(json["trainingPreferences"] != nil && json["dailyCalorieTarget"] as? Int == 2156)
  #expect(json["exerciseLibrary"] is [[String: Any]])
  #expect(json["conversationID"] as? String == id.uuidString)
  #expect(!result.contains("private-endpoint") && !result.contains("PRIVATE_DISABLED_TEXT"))
  #expect(!result.contains("Private disabled title") && !result.contains("PRIVATE_MESSAGE_BODY"))
  var privacy = CoachPrivacy()
  privacy.program = false
  privacy.nutrition = false
  privacy.body = false
  log.coachPrivacy = privacy
  let privateJSON = try object(
    LocalCoachTools.read(action, from: log, workspace: workspace, runtime: runtime))
  #expect(privateJSON["trainingPreferences"] == nil && privateJSON["exerciseLibrary"] == nil)
  #expect(privateJSON["nutritionDefaults"] == nil && privateJSON["dailyCalorieTarget"] == nil)
  let video = try #require(privateJSON["videoSearch"] as? [String: Any])
  #expect(video["settingsRetryExercises"] == nil && video["settingsRetryCount"] as? Int == 1)
}

@Test func videoRetryKeepsExactCheckpointScopeConfidenceAndConversation() throws {
  var workspace = CoachWorkspace()
  workspace.newConversation()
  let chat = try #require(workspace.selectedID)
  var search = CoachMessage(role: .assistant, text: "Found some guides")
  search.videoSearchStatus = "Stopped"
  search.videoSearchRetryExercises = ["Cable Crunch", "Face Pulls"]
  search.videoSearchRetryScope = .missing
  search.videoSearchRetryMatch = .broad
  search.foundVideos = [
    .init(video: .init(videoID: "AbCd0123_-Z"), exercise: "Squat", title: "Squat")
  ]
  workspace.add(search, to: chat)
  let origin = CoachMessage(role: .assistant, text: "Retry action")
  workspace.add(origin, to: chat)
  workspace.newConversation()
  let otherChat = try #require(workspace.selectedID)
  let other = CoachMessage(role: .assistant, text: "Other chat")
  workspace.add(other, to: otherChat)
  let action = CoachAction(kind: .retryVideoSearch)
  let plan = try workspace.guideRetryPlan(originID: origin.id, action: action, settings: nil)
  #expect(plan.messageID == search.id && plan.scope == .missing && plan.match == .broad)
  #expect(plan.exercises == ["Cable Crunch", "Face Pulls"])
  let override = CoachAction(kind: .retryVideoSearch, videoMatch: .veryLow, entryID: search.id)
  #expect(
    try workspace.guideRetryPlan(originID: origin.id, action: override, settings: nil).match
      == .veryLow)
  #expect(throws: FileFormatError.self) {
    try workspace.guideRetryPlan(originID: other.id, action: override, settings: nil)
  }
  let settings = WorkoutGuideRetry(scope: .all, exercises: ["Cable Crunch"])
  let settingsPlan = try workspace.guideRetryPlan(
    originID: origin.id, action: .init(kind: .retryVideoSearch, name: "settings"),
    settings: settings)
  #expect(
    settingsPlan.messageID == nil && settingsPlan.scope == .all
      && settingsPlan.exercises == ["Cable Crunch"])
  #expect(workspace.conversations.first { $0.id == chat }?.messages.first?.foundVideos?.count == 1)
  #expect(throws: FileFormatError.self) {
    try workspace.guideRetryPlan(
      originID: origin.id, action: .init(kind: .retryVideoSearch, name: "settings"), settings: nil)
  }
}

@Test func exactMeasurementDeletionUsesReturnedIDAmongSameDayReadings() throws {
  var log = TrainingLog()
  let date = try #require(DayKey.date(from: "2026-11-26"))
  log.logMetric(70, kind: .weight, on: date)
  log.logMetric(71, kind: .weight, on: date)
  let first = log.metrics[0]
  let read = try object(
    LocalCoachTools.read(.init(kind: .getMeasurementData, day: "2026-11-26"), from: log))
  let entries = try #require(read["latestMeasurements"] as? [[String: Any]])
  #expect(entries.contains { $0["id"] as? String == first.id.uuidString })
  let action = try #require(
    LocalCoachTools.decode(["kind": "deleteMeasurement", "entryID": first.id.uuidString]))
  let changed = try action.applying(to: log, now: date).0
  #expect(changed.metrics[0].record.isDeleted && !changed.metrics[1].record.isDeleted)
}

@Test func coachAddsLibraryExerciseByCanonicalIDAndReadsPlannedDefaults() throws {
  var log = TrainingLog()
  try log.reconcileExerciseCatalog()
  let session = log.program.steps[0]
  let candidate = try #require(
    log.availableExercises.first { lift in
      !session.exercises.contains { $0.exerciseID == lift.exerciseID } && !lift.muscles.isEmpty
    })
  let action = try #require(
    LocalCoachTools.decode([
      "kind": "addProgramExercise", "step": session.id.uuidString,
      "exercise": candidate.exerciseID.uuidString, "position": 1, "recommendedReps": 13,
    ]))
  log = try action.applying(to: log).0
  let added = log.program.steps[0].exercises[0]
  #expect(added.exerciseID == candidate.exerciseID && added.name == candidate.name)
  #expect(added.id != candidate.id && added.repRecommendation == 13)
  #expect(throws: FileFormatError.self) { try action.applying(to: log) }
  let defaults = CoachAction(
    kind: .setWorkoutDefaults, program: log.program.id.uuidString, step: session.id.uuidString,
    reps: 7, weightKg: 35)
  log = try defaults.applying(to: log).0
  let response = try LocalCoachTools.read(
    .init(kind: .getWorkoutData, program: log.program.id.uuidString), from: log)
  #expect(response.contains("loggingDefaults") && response.contains("recoveryDefaults"))
}

@Test func coachCanRenameProviderWithoutChangingItsCredentialConfiguration() throws {
  var log = TrainingLog()
  var provider = AIProvider(name: "Old display name")
  provider.model = "model-one"
  provider.isActive = true
  log.aiProviders = [provider]
  let action = try #require(
    LocalCoachTools.decode([
      "kind": "configureCoachModel", "entryID": provider.id.uuidString, "label": "My coach",
    ]))
  let saved = try action.applying(to: log).0.aiProviders?.first
  #expect(saved?.name == "My coach" && saved?.id == provider.id)
  #expect(saved?.baseURL == provider.baseURL && saved?.model == provider.model)
}

@Test func everyRegisteredToolHasAUniqueStrictSchemaAndRejectsSecretArguments() throws {
  let tools = try #require(object(LocalCoachTools.listJSON)["tools"] as? [[String: Any]])
  #expect(tools.count == CoachActionKind.allCases.count)
  #expect(Set(tools.compactMap { $0["name"] as? String }).count == tools.count)
  for tool in tools {
    let name = try #require(tool["name"] as? String)
    let kind = try #require(CoachActionKind(rawValue: name))
    let schema = try #require(tool["inputSchema"] as? [String: Any])
    #expect(schema["additionalProperties"] as? Bool == false)
    #expect(LocalCoachTools.decode(["kind": name, "apiKey": "secret"]) == nil)
    #expect(LocalCoachTools.decode(["kind": name, "credentials": "secret"]) == nil)
    #expect(!kind.usage.isEmpty)
  }
  #expect(CoachActionKind.getAppState.isReadOnly && !CoachActionKind.retryVideoSearch.isReadOnly)
  let request = CoachToolExchange.Request(
    action: .init(kind: .getAppState), id: .string("state-lookup"))
  let results = CoachToolExchange.results(
    for: [request], log: TrainingLog(), runtime: CoachAppRuntime())
  #expect(results.contains("state-lookup") && results.contains("toolCount"))
}

@Test func adviceConversionSelectsAnEarlierReplyInItsOwnConversation() throws {
  var workspace = CoachWorkspace()
  workspace.newConversation()
  let chat = try #require(workspace.selectedID)
  let advice = CoachMessage(
    role: .assistant,
    text: String(repeating: "Consider three sets and eight reps for your training. ", count: 6))
  workspace.add(advice, to: chat)
  let origin = CoachMessage(role: .assistant, text: "I can prepare that advice.")
  workspace.add(origin, to: chat)
  #expect(try workspace.replyForConversion(originID: origin.id, selector: nil).id == advice.id)
  workspace.newConversation()
  let other = CoachMessage(role: .assistant, text: "Other chat")
  workspace.add(other, to: try #require(workspace.selectedID))
  #expect(throws: FileFormatError.self) {
    try workspace.replyForConversion(originID: other.id, selector: advice.id)
  }
  #expect(throws: FileFormatError.self) {
    try workspace.replyForConversion(originID: origin.id, selector: origin.id)
  }
}

@Test func stateDiscoveryCanReachOlderMessageMetadataWithoutExposingBodies() throws {
  var workspace = CoachWorkspace()
  workspace.newConversation()
  let chat = try #require(workspace.selectedID)
  for index in 0..<70 {
    workspace.add(.init(role: .user, text: "private-message-\(index)"), to: chat)
  }
  let first = try object(
    LocalCoachTools.read(.init(kind: .getAppState), from: TrainingLog(), workspace: workspace))
  #expect(first["nextMessagePosition"] as? Int == 61)
  let second = try object(
    LocalCoachTools.read(
      .init(kind: .getAppState, position: 61), from: TrainingLog(), workspace: workspace))
  let messages = try #require(second["messages"] as? [[String: Any]])
  #expect(messages.count == 10)
  #expect(messages.last?["id"] as? String == workspace.current?.messages.first?.id.uuidString)
  #expect(throws: FileFormatError.self) {
    try LocalCoachTools.read(.init(kind: .getAppState, position: 0), from: TrainingLog())
  }
}

@Test func coachLibraryDiscoveryFindsEquipmentAndMuscleMatches() throws {
  var log = TrainingLog()
  try log.createLibraryExercise(name: "Dumbbell Test Press", category: .compound, muscles: [.chest])
  for query in ["Dumbbells", "Chest"] {
    let action = CoachAction(kind: .getAppState, label: query)
    let json = try object(LocalCoachTools.read(action, from: log))
    let rows = try #require(json["exerciseLibrary"] as? [[String: Any]])
    #expect(rows.contains {
      $0["name"] as? String == "Dumbbell Test Press" && $0["equipment"] as? String == "Dumbbells"
    })
  }
}
