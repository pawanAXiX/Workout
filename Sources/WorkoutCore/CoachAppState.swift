import Foundation

/// Explicitly non-secret values supplied by the app; never serialize controllers or credentials.
package struct CoachAppRuntime: Sendable {
  package var videoSource: WorkoutVideoSource = .askAI
  package var videoMatch: WorkoutVideoMatch = .balanced
  package var videoBusy = false
  package var videoCompleted = 0
  package var videoTotal = 0
  package var settingsRetry: WorkoutGuideRetry?
  package var googleConnected = false
  package var googleAutomaticBackup = false
  package var iCloudEnabled = false
  package var nativeAppleAvailable = false
  package init() {}
}

package enum CoachAppState {
  static func value<T: Encodable>(_ value: T?) -> ContextValue {
    guard let value, let data = try? JSONEncoder().encode(value),
      let result = try? JSONDecoder().decode(ContextValue.self, from: data)
    else { return .null }
    return result
  }

  package static func read(
    _ action: CoachAction, log: TrainingLog, workspace: CoachWorkspace?,
    runtime: CoachAppRuntime?, conversationID: UUID?
  ) throws -> String {
    let position = action.position ?? 1
    guard (1...1_000_000).contains(position) else {
      throw FileFormatError.message("Use a page position of 1 or greater.")
    }
    let offset = position - 1
    func next(_ count: Int) -> ContextValue {
      offset + 60 < count ? .number(Double(offset + 61)) : .null
    }
    let privacy = log.coachPrivacy ?? CoachPrivacy()
    let settings = log.settings ?? ProjectionSettings()
    var result: [String: ContextValue] = [
      "toolCount": .number(Double(CoachActionKind.allCases.count)),
      "sharing": value(privacy), "restNotifications": .bool(log.notificationEnabled),
      "appleHealthEnabled": .bool(log.healthEnabled),
      "platePreferences": value(settings.platePreferences ?? PlatePreferences()),
      "providers": .array(
        (log.aiProviders ?? []).map {
          .object([
            "id": .string($0.id.uuidString), "name": .string($0.name),
            "model": .string($0.model), "active": .bool($0.isActive),
          ])
        }),
      "referenceNotes": .array(
        (log.coachReferences ?? []).map {
          .object([
            "id": .string($0.id.uuidString), "enabled": .bool($0.enabled),
            "title": $0.enabled ? .string($0.title) : .null,
          ])
        }),
    ]
    if privacy.program {
      result["trainingPreferences"] = value(settings.trainingPreferences ?? TrainingPreferences())
      result["equipmentProfiles"] = value(log.equipmentProfiles)
      result["selectedEquipmentProfile"] = value(log.selectedEquipmentProfile)
      let filter = action.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let exercises = log.availableExercises.filter {
        filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter)
          || $0.matchesIdentity(filter)
          || ExerciseEquipment.libraryMetadata(name: $0.name, muscles: $0.muscles).contains {
            $0.localizedCaseInsensitiveContains(filter)
          }
      }
      result["matchingLibraryExercises"] = .number(Double(exercises.count))
      result["nextLibraryPosition"] = next(exercises.count)
      result["exerciseLibrary"] = .array(
        exercises.dropFirst(offset).prefix(60).map {
          .object([
            "exerciseID": .string($0.exerciseID.uuidString), "name": .string($0.name),
            "slug": .string($0.slug), "category": .string($0.category.rawValue),
            "muscles": value($0.muscles),
            "equipment": value(ExerciseEquipment.required(for: $0)?.rawValue),
          ])
        })
    }
    if privacy.nutrition {
      result["dailyCalorieTarget"] = value(log.dailyCalorieTarget)
      result["nutritionDefaults"] = value(settings.nutritionDefaults)
    }
    if let workspace, !workspace.conversations.isEmpty || action.entryID != nil {
      result["chats"] = .array(
        workspace.conversations.dropFirst(offset).prefix(60).map {
          .object(["id": .string($0.id.uuidString), "title": .string($0.title)])
        })
      result["chatCount"] = .number(Double(workspace.conversations.count))
      result["nextChatPosition"] = next(workspace.conversations.count)
      let id = action.entryID ?? conversationID ?? workspace.selectedID
      guard let chat = workspace.conversations.first(where: { $0.id == id }) else {
        throw FileFormatError.message("Choose a saved chat by its ID.")
      }
      result["conversationID"] = .string(chat.id.uuidString)
      result["messageCount"] = .number(Double(chat.messages.count))
      result["nextMessagePosition"] = next(chat.messages.count)
      result["messages"] = .array(
        chat.messages.reversed().dropFirst(offset).prefix(60).map {
          .object([
            "id": .string($0.id.uuidString), "role": .string($0.role.rawValue),
            "hasProgramProposal": .bool($0.proposal != nil),
            "canPrepareProgramChanges": .bool($0.canConvert),
            "proposalStatus": $0.proposalStatus.map(ContextValue.string) ?? .null,
            "videoRetryCount": .number(Double($0.videoSearchRetryExercises?.count ?? 0)),
            "videoRetryScope": $0.videoSearchRetryScope.map { .string($0.rawValue) } ?? .null,
            "videoRetryConfidence": $0.videoSearchRetryMatch.map { .string($0.rawValue) } ?? .null,
            "foundVideos": .number(Double($0.videoResults.count)),
          ])
        })
    }
    if let runtime {
      var video: [String: ContextValue] = [
        "source": .string(runtime.videoSource.rawValue),
        "confidence": .string(runtime.videoMatch.rawValue), "busy": .bool(runtime.videoBusy),
        "completed": .number(Double(runtime.videoCompleted)),
        "total": .number(Double(runtime.videoTotal)),
        "settingsRetryCount": .number(Double(runtime.settingsRetry?.exercises.count ?? 0)),
        "settingsRetryScope": runtime.settingsRetry.map { .string($0.scope.rawValue) } ?? .null,
      ]
      if privacy.program {
        video["settingsRetryExercises"] = value(runtime.settingsRetry?.exercises)
      }
      result["videoSearch"] = .object(video)
      result["connections"] = .object([
        "googleConnected": .bool(runtime.googleConnected),
        "googleAutomaticBackup": .bool(runtime.googleAutomaticBackup),
        "iCloudEnabled": .bool(runtime.iCloudEnabled),
        "nativeAppleAvailable": .bool(runtime.nativeAppleAvailable),
      ])
    }
    return String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
  }
}

package struct CoachGuideRetryPlan: Sendable {
  package let messageID: UUID?
  package let exercises: [String]
  package let scope: WorkoutVideoScope
  package let match: WorkoutVideoMatch?
}

extension CoachWorkspace {
  package func guideRetryPlan(originID: UUID, action: CoachAction, settings: WorkoutGuideRetry?)
    throws -> CoachGuideRetryPlan
  {
    if action.name == "settings" {
      guard action.entryID == nil, let settings, !settings.exercises.isEmpty else {
        throw FileFormatError.message("There is no remaining Settings guide search to retry.")
      }
      return .init(
        messageID: nil, exercises: settings.exercises, scope: settings.scope,
        match: action.videoMatch)
    }
    guard action.name == nil || action.name == "chat" else {
      throw FileFormatError.message("Choose chat or settings for the retry source.")
    }
    guard let chat = conversations.first(where: { $0.messages.contains { $0.id == originID } }),
      let message = chat.messages.last(where: { candidate in
        if let id = action.entryID { return candidate.id == id }
        return candidate.videoSearchStatus != nil
      }), message.role == .assistant,
      let names = message.videoSearchRetryExercises, !names.isEmpty
    else {
      throw FileFormatError.message(
        "Choose a guide-search reply in this chat with remaining exercises.")
    }
    return .init(
      messageID: message.id, exercises: names, scope: message.videoSearchRetryScope ?? .all,
      match: action.videoMatch ?? message.videoSearchRetryMatch)
  }
}
