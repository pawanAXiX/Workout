import Foundation

package enum CoachNavigation {
    /// A deterministic path for common explicit commands, including when Coach is offline.
    package static func command(_ text: String, today: Date = .now, calendar: Calendar = .current) -> CoachAction? {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count <= 140,
              let prefix = normalized.range(of: #"(?i)^(?:(?:can|could|would) you\s+)?(?:please\s+)?(?:open|go to|switch to|take me to|show me)\s+(?:the\s+)?"#, options: .regularExpression) else { return nil }
        var destination = String(normalized[prefix.upperBound...]).lowercased()
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!?")))
        if let tail = destination.range(of: #"\s+(?:directly|for me)$"#, options: .regularExpression) { destination.removeSubrange(tail) }
        var day: String?
        if let suffix = destination.range(of: #" (?:for |on |from )?(today|yesterday|tomorrow|[0-9]{4}-[0-9]{2}-[0-9]{2})$"#, options: .regularExpression) {
            let token = destination[suffix].split(separator: " ").last.map(String.init) ?? ""
            guard let resolved = relativeDay(token, today: today, calendar: calendar) else { return nil }
            day = resolved
            if destination != "today" { destination.removeSubrange(suffix) }
        }
        for ending in [" screen", " tab", " page", " window", " modal", " section"] where destination.hasSuffix(ending) {
            destination.removeLast(ending.count)
            break
        }
        let screen: CoachScreen
        switch destination {
        case "today", "home", "dashboard": screen = .today
        case "program", "cycle", "training cycle": screen = .cycle
        case "history", "workout history": screen = .history
        case "logged workout", "last workout": screen = .historyDetail
        case "workout plan", "planned workout": screen = .workoutDetail
        case "workout volume", "training volume": return CoachAction(kind: .openScreen, day: day, screen: .insight, insight: .workoutVolume)
        case "weekly volume", "weekly training volume": return CoachAction(kind: .openScreen, day: day, screen: .insight, insight: .weeklyVolume)
        case "lift progress": return CoachAction(kind: .openScreen, day: day, screen: .insight, insight: .liftProgress)
        case "training consistency": return CoachAction(kind: .openScreen, day: day, screen: .insight, insight: .trainingConsistency)
        case "muscle coverage": return CoachAction(kind: .openScreen, day: day, screen: .insight, insight: .muscleCoverage)
        case "personal records": return CoachAction(kind: .openScreen, day: day, screen: .insight, insight: .personalRecords)
        case "nutrition trends": return CoachAction(kind: .openScreen, day: day, screen: .insight, insight: .nutritionTrend)
        case "progress", "insights", "stats", "training insights": screen = .insights
        case "coach", "chat", "ai chat": screen = .coach
        case "chat history", "coach history": screen = .coachHistory
        case "coach videos", "chat videos": screen = .coachVideos
        case "settings", "app settings": screen = .settings
        case "equipment", "equipment profiles", "equipment locations", "equipment settings": screen = .equipmentProfiles
        case "session equipment", "session substitutions": screen = .sessionEquipment
        case "superset", "supersets", "configure superset": screen = .superset
        case "providers", "manage providers", "provider settings", "ai coach provider": screen = .providerManagement
        case "muscle workload", "seven day workload", "7-day workload": return CoachAction(kind: .openScreen, day: day, screen: .insight, insight: .muscleWorkload)
        case "profile", "profile & settings", "profile and settings", "my profile", "personal profile": screen = .profile
        case "accounts", "accounts & sync", "accounts and sync", "connections", "connected accounts", "apple sync": screen = .connections
        case "data and files", "data & files", "backups and exports": screen = .dataFiles
        case "manage programs", "program manager", "programs": screen = .programManager
        case "manage saved data", "saved data", "data manager": screen = .savedData
        case "exercise library", "movement library": screen = .exerciseLibrary
        case "food photo", "food camera", "scan food", "food scanner", "upload food photo", "photo nutrition": screen = .foodPhoto
        case "nutrients", "manage nutrients", "nutrient catalog", "tracked nutrients": screen = .nutrients
        case "daily nutrition defaults", "nutrition defaults": screen = .nutritionDefaults
        case "plate calculator", "barbell plates": screen = .plateCalculator
        case "training preferences", "training profile": screen = .trainingPreferences
        case "nutrition", "nutrition log", "calories", "calorie log", "food log", "my nutrition": screen = .nutrition
        case "add calories", "add food", "log calories", "new food entry": screen = .addNutrition
        case "calorie target", "nutrition settings", "nutrition preferences": screen = .calorieTarget
        case "measurements", "body measurements", "body metrics": screen = .measurements
        case "body trends", "measurement history", "measurement trends": screen = .bodyTrends
        case "workout", "active workout", "workout logger": screen = .workout
        case "return to training", "training gap": screen = .returnToTraining
        case "finish workout", "recovery check-in": screen = .finishWorkout
        case "change workout", "day override": screen = .changeWorkout
        case "program editor", "edit program": screen = .programEditor
        case "new program", "create program": screen = .newProgram
        case "add exercise", "exercise catalog": screen = .addExercise
        case "custom exercise", "create custom exercise", "exercise details": screen = .exerciseDetails
        case "workout defaults", "logging defaults": screen = .workoutDefaults
        case "swap exercise": screen = .swapExercise
        case "next four weeks from step 1", "projection from step 1":
            return CoachAction(kind: .openScreen, day: day, fromFirst: true, screen: .projection)
        case "next four weeks", "projection", "four-week view": screen = .projection
        case "training guide", "guide": screen = .guide
        case "glossary": screen = .glossary
        case "google backup": screen = .googleBackup
        case "google restore", "restore from google": screen = .googleRestore
        case "icloud", "icloud backup", "icloud sync": screen = .iCloudBackup
        case "icloud restore", "restore from icloud": screen = .iCloudRestore
        case "coach settings", "ai coach settings", "coach privacy", "sharing settings": screen = .coachSettings
        case "reference note", "new reference note": screen = .referenceNote
        case "coach provider", "ai provider": screen = .coachProvider
        case "coach model", "model picker", "choose model": screen = .coachModelPicker
        case "file formats": screen = .fileFormats
        case "recommended reps", "rep targets": screen = .recommendedReps
        case "workout videos", "video guides", "video guide settings", "video settings", "sync workout video": screen = .workoutVideos
        default: return nil
        }
        return CoachAction(kind: .openScreen, day: day, screen: screen)
    }

    static func relativeDay(_ token: String, today: Date, calendar: Calendar) -> String? {
        switch token {
        case "today": DayKey.string(from: today, calendar: calendar)
        case "yesterday", "tomorrow":
            calendar.date(byAdding: .day, value: token == "yesterday" ? -1 : 1, to: today)
                .map { DayKey.string(from: $0, calendar: calendar) }
        default: DayKey.date(from: token, calendar: calendar) == nil ? nil : token
        }
    }

    package static func isExplicit(_ text: String) -> Bool {
        let pattern = #"(?i)^\s*(?:(?:can|could|would) you\s+)?(?:please\s+)?(?:open|go to|switch to|take me to|show me)\s+"#
        return text.range(of: pattern, options: .regularExpression) != nil
    }
}


extension CoachScreen {
    package var needsMainNavigation: Bool {
        switch self {
        case .today, .cycle, .history, .insights, .coach, .guide, .historyDetail, .workoutDetail: true
        default: false
        }
    }
}
