import Foundation

/// In-process MCP tool catalog. The chat adapter carries JSON-RPC calls in the provider's text
/// response, so providers need neither an inbound connection to the phone nor a shared tool API.
package enum LocalCoachTools {
    private final class Property: Encodable {
        let type: String
        let items: Property?
        let allowed: [String]?
        let properties: [String: Property]?
        let required: [String]?
        let additionalProperties: Bool?
        enum CodingKeys: String, CodingKey { case type, items, properties, required, additionalProperties; case allowed = "enum" }

        init(type: String, items: Property? = nil, allowed: [String]? = nil,
             properties: [String: Property]? = nil, required: [String]? = nil) {
            self.type = type
            self.items = items
            self.allowed = allowed
            self.properties = properties
            self.required = required
            additionalProperties = properties == nil ? nil : false
        }
    }

    private struct InputSchema: Encodable {
        let type = "object"
        let properties: [String: Property]
        let required: [String]
        let additionalProperties = false
    }

    private struct Tool: Encodable {
        let name: String
        let description: String
        let inputSchema: InputSchema
    }

    private struct ListResponse: Encodable { let tools: [Tool] }

    package static var listJSON: String {
        let tools = CoachActionKind.allCases.map { kind in
            let fields = fields(for: kind)
            return Tool(name: kind.rawValue, description: kind.usage,
                        inputSchema: .init(properties: Dictionary(uniqueKeysWithValues: fields.allowed.map { ($0, property($0)) }),
                                           required: fields.required))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(ListResponse(tools: tools)) else { return "{\"tools\":[]}" }
        return String(decoding: data, as: UTF8.self)
    }

    static func newProgramOutputSchema() throws -> [String: Any] {
        let fields = fields(for: .createProgram)
        let allowed = fields.allowed.filter { $0 != "activateProgram" }
        let schema = InputSchema(
            properties: Dictionary(uniqueKeysWithValues: allowed.map { ($0, property($0)) }),
            required: fields.required
        )
        guard let output = try JSONSerialization.jsonObject(with: JSONEncoder().encode(schema)) as? [String: Any] else {
            throw NetworkFailure.unreadable
        }
        return output
    }

    // Each call uses only the fields registered for its tool. Even a valid parameter for another
    // action cannot be smuggled into this one, and there is no credential tool in the catalog.
    static func decode(_ entry: [String: Any]) -> CoachAction? {
        let name: String
        let arguments: [String: Any]
        if entry["method"] != nil {
            guard entry["jsonrpc"] as? String == "2.0", entry["method"] as? String == "tools/call",
                  entry["id"] is String || entry["id"] is NSNumber,
                  let parameters = entry["params"] as? [String: Any],
                  let tool = parameters["name"] as? String else { return nil }
            name = tool
            if let object = parameters["arguments"] {
                guard let decoded = object as? [String: Any] else { return nil }
                arguments = decoded
            } else { arguments = [:] }
        } else {
            guard let tool = entry["kind"] as? String else { return nil }
            name = tool
            arguments = entry.filter { $0.key != "kind" }
        }
        guard let kind = CoachActionKind(rawValue: name) else { return nil }
        let schema = fields(for: kind)
        guard Set(arguments.keys).isSubset(of: Set(schema.allowed)),
              schema.required.allSatisfy({ arguments[$0] != nil && !(arguments[$0] is NSNull) }) else { return nil }
        if kind == .logSet && (arguments["reps"] == nil || arguments["reps"] is NSNull) && arguments["useSetDefaults"] as? Bool != true { return nil }
        var normalized = arguments
        normalized["kind"] = name
        guard let data = try? JSONSerialization.data(withJSONObject: normalized) else { return nil }
        return try? JSONDecoder().decode(CoachAction.self, from: data)
    }

    package static func read(_ action: CoachAction, from log: TrainingLog, workspace:CoachWorkspace? = nil,
                             runtime:CoachAppRuntime? = nil, conversationID:UUID? = nil) throws -> String {
        switch action.kind {
        case .getExerciseAlternatives, .getSessionEquipment: try CoachEquipmentTools.read(action, log: log)
        case .getAppState: try CoachAppState.read(action,log:log,workspace:workspace,runtime:runtime,conversationID:conversationID)
        case .getProgramWorkspaces: try CoachProgramWorkspaces.read(log)
        case .getPlatePlan, .getWorkoutRecap: try CoachTrainingTools.read(action,log:log)
        case .getWorkoutData: try CoachWorkoutData.read(action: action, log: log)
        case .getSchedule: try CoachSchedule.read(action, log: log)
        case .getCoachModels: try action.cachedCoachModels(in: log)
        case .getWorkoutSetPlan: try CoachSetLogging.read(action, log: log)
        case .getInsights: try CoachInsights.read(action, log: log)
        case .getNutritionData: try CoachTrackingData.nutrition(action, log: log)
        case .getMeasurementData: try CoachTrackingData.measurements(action, log: log)
        default: throw FileFormatError.message("This tool requires confirmation in the app.")
        }
    }

    private static func property(_ field: String) -> Property {
        switch field {
        case "platesKg": return .init(type:"array",items:.init(type:"number"))
        case "equipment": return .init(type:"array",items:.init(type:"string",allowed:TrainingEquipment.allCases.map(\.rawValue)))
        case "trainingGoal": return .init(type:"string",allowed:TrainingGoal.allCases.map(\.rawValue))
        case "experience": return .init(type:"string",allowed:TrainingExperience.allCases.map(\.rawValue))
        case "barKg": return .init(type:"number")
        case "durationMinutes": return .init(type:"integer")
        case "programSteps":
            let lift = Property(type: "object", properties: [
                "name": property("name"), "recommendedReps": property("recommendedReps"), "sets": property("sets"), "low": property("low"), "high": property("high"),
                "category": property("category"), "restSeconds": property("restSeconds"), "perLeg": property("perLeg"),
                "muscles": .init(type: "array", items: .init(type: "string", allowed: Muscle.allCases.map(\.rawValue)))
            ], required: ["name", "sets", "low", "high", "category", "muscles"])
            return .init(type: "array", items: .init(type: "object", properties: [
                "name": property("name"), "focus": property("focus"), "note": property("note"),
                "restStep": property("restStep"), "variant": property("variant"), "exercises": .init(type: "array", items: lift)
            ], required: ["name"]))
        case "clearDefaultFields": return .init(type: "array", items: .init(type: "string", allowed: WorkoutDefaultField.allCases.filter { $0 != .rir }.map(\.rawValue)))
        case "workouts", "exercises", "muscles": return .init(type: "array", items: .init(type: "string"))
        case "closedDays": return .init(type: "array", items: .init(type: "integer"))
        case "variant": return .init(type: "string", allowed: Variant.allCases.map(\.rawValue))
        case "nutrientAmounts": return .init(type: "object")
        case "deload": return .init(type: "boolean")
        case "measurementValue": return .init(type: "number")
        case "nutrientUnit": return .init(type: "string", allowed: ["g", "mg", "mcg"])
        case "nutritionMode": return .init(type: "string", allowed: NutritionMode.allCases.map(\.rawValue))
        case "category": return .init(type: "string", allowed: ExerciseCategory.allCases.map(\.rawValue))
        case "rir", "reps", "recommendedReps", "energy", "soreness", "seconds", "position", "historyOffset", "planOffset", "unfinishedOffset", "exercisePosition", "warmupNumber", "deloadEveryWeeks", "sets", "low", "high", "restSeconds": return .init(type: "integer")
        case "warmupBaseKg", "weightKg", "heightCm", "waistCm", "bodyFatPercent", "kcal", "proteinG", "carbsG", "fatG": return .init(type: "number")
        case "warmup", "goodForm", "permanent", "restart", "startAfterGap", "fromFirst", "skipRestAfterClosedDay", "restStep", "perLeg", "enabled", "clearDevice", "workoutSharing", "programSharing", "nutritionSharing", "measurementSharing", "deriveCalories", "customReplacement", "bodyweight", "useSetDefaults", "showAllModels", "activateProgram": return .init(type: "boolean")
        case "videoScope": return .init(type: "string", allowed: ["missing", "all"])
        case "videoMatch": return .init(type: "string", allowed: WorkoutVideoMatch.allCases.map(\.rawValue))
        case "videoSource": return .init(type: "string", allowed: WorkoutVideoSource.allCases.map(\.rawValue))
        case "format": return .init(type: "string", allowed: CoachFileFormat.allCases.map(\.rawValue))
        case "insight": return .init(type: "string", allowed: CoachInsight.allCases.map(\.rawValue))
        case "strengthMetric": return .init(type: "string", allowed: CoachStrengthMetric.allCases.map(\.rawValue))
        case "screen": return .init(type: "string", allowed: CoachScreen.allCases.map(\.rawValue))
        default: return .init(type: "string")
        }
    }

    private static func fields(for kind: CoachActionKind) -> (allowed: [String], required: [String]) {
        let prescription = ["recommendedReps", "sets", "low", "high", "restSeconds", "category", "perLeg", "muscles"]
        switch kind {
        case .createLibraryExercise: return (["name", "category", "muscles"], ["name", "muscles"])
        case .editLibraryExercise: return (["entryID", "name", "category", "muscles"], ["entryID"])
        case .deleteLibraryExercise: return (["entryID"], ["entryID"])
        case .renameCoachChat: return (["entryID", "name", "label"], ["label"])
        case .editNutrient: return (["nutrientID", "name", "nutrientUnit"], ["nutrientID"])
        case .deleteNutrient: return (["nutrientID"], ["nutrientID"])
        case .editMeasurement: return (["entryID", "measurementValue", "metric", "day"], ["entryID"])
        case .editWorkoutLog: return (["entryID", "name", "day", "note", "energy", "soreness", "deload"], ["entryID"])
        case .deleteWorkoutLog: return (["entryID"], ["entryID"])
        case .saveWorkoutLogSet: return (["entryID", "exercise", "setID", "reps", "weightKg", "bodyweight", "warmup", "goodForm", "recommendedReps"], ["entryID", "exercise"])
        case .deleteWorkoutLogSet: return (["entryID", "exercise", "setID"], ["entryID", "exercise", "setID"])
        case .addWorkoutLogExercise: return (["entryID", "exercise", "name"] + prescription, ["entryID"])
        case .editWorkoutLogExercise: return (["entryID", "exercise", "replacement", "name", "note"] + prescription, ["entryID", "exercise"])
        case .deleteWorkoutLogExercise: return (["entryID", "exercise"], ["entryID", "exercise"])
        case .addNutrient: return (["name", "nutrientID", "nutrientUnit"], ["name", "nutrientID", "nutrientUnit"])
        case .saveEquipmentProfile: return (["name", "entryID", "label", "equipment"], [])
        case .selectEquipmentProfile: return (["name", "entryID", "enabled"], [])
        case .deleteEquipmentProfile: return (["name", "entryID"], [])
        case .getExerciseAlternatives: return (["exercise", "label", "enabled", "position"], ["exercise"])
        case .getSessionEquipment: return ([], [])
        case .setSuperset: return (["exercise", "partner", "enabled", "permanent"], ["exercise"])
        case .shareWorkoutSummary: return (["entryID"], [])
        case .prepareCoachProposal: return (["entryID"],[])
        case .getAppState: return (["label","entryID","position"],[])
        case .retryVideoSearch: return (["name","entryID","videoMatch"],[])
        case .getProgramWorkspaces: return ([],[])
        case .removeSessionExercise: return (["exercise"],["exercise"])
        case .deleteProgram: return (["name","program"],[])
        case .setProgramLock: return (["name","program","enabled"],["enabled"])
        case .setNutritionDefaults: return (["enabled","nutritionMode","kcal","proteinG","carbsG","fatG","deriveCalories"],[])
        case .getPlatePlan: return (["weightKg","barKg","platesKg"],["weightKg"])
        case .getWorkoutRecap: return (["entryID"],[])
        case .setPlatePreferences: return (["barKg","platesKg"],[])
        case .setTrainingPreferences: return (["trainingGoal","experience","equipment","durationMinutes"],[])
        case .setWorkoutNote: return (["entryID","note"],["note"])
        case .setExerciseNote: return (["exercise","program","step","note","permanent"],["exercise","note"])
        case .setAutomaticRest: return (["exercise","program","step","enabled","permanent"],["exercise","enabled"])
        case .applyCoachProposal, .dismissCoachProposal, .copyCoachReply: return (["entryID"], [])
        case .undoCoachProposal: return ([], [])
        case .refreshCoachModels: return (["name", "entryID", "showAllModels"], [])
        case .testCoachConnection: return (["name", "entryID"], [])
        case .getCoachModels: return (["name", "entryID", "label"], [])
        case .configureCoachModel: return (["name", "entryID", "label", "model", "enabled"], [])
        case .copyFileExample: return (["format"], ["format"])
        case .newCoachChat, .stopVideoSearch: return ([], [])
        case .switchCoachChat, .deleteCoachChat: return (["name", "entryID"], [])
        case .applyCoachGuides: return (["entryID"], [])
        case .useCoachGuide: return (["guideURL", "exercise", "entryID"], ["guideURL", "exercise"])
        case .backUpToGoogle, .syncICloud: return ([], [])
        case .setGoogleAutoBackup, .setICloudSync, .setRestNotifications, .setAppleHealth: return (["enabled"], ["enabled"])
        case .deleteICloudBackup: return (["clearDevice"], ["clearDevice"])
        case .setCoachSharing: return (["workoutSharing", "programSharing", "nutritionSharing", "measurementSharing"], [])
        case .saveCoachReference: return (["name", "note", "enabled", "label", "entryID"], [])
        case .deleteCoachReference: return (["name", "entryID"], [])
        case .createProgram: return (["name", "programSteps", "closedDays", "skipRestAfterClosedDay", "deloadEveryWeeks", "activateProgram"], ["name", "programSteps"])
        case .editProgram: return (["program", "name", "closedDays", "skipRestAfterClosedDay", "deloadEveryWeeks"], [])
        case .addProgramStep: return (["program", "name", "focus", "note", "restStep", "variant", "position", "exercise"] + prescription, ["name"])
        case .editProgramStep: return (["program", "step", "name", "focus", "note", "variant"], ["step"])
        case .moveProgramStep: return (["program", "step", "position"], ["step", "position"])
        case .removeProgramStep: return (["program", "step"], ["step"])
        case .addProgramExercise: return (["program", "step", "exercise", "name", "position"] + prescription, ["step"])
        case .editProgramExercise: return (["program", "step", "exercise", "name"] + prescription, ["step", "exercise"])
        case .moveProgramExercise: return (["program", "step", "exercise", "position"], ["step", "exercise", "position"])
        case .removeProgramExercise: return (["program", "step", "exercise"], ["step", "exercise"])
        case .startWorkout, .discardWorkout, .stopRest, .extraRest, .undoExtraRest, .startDeload, .postponeDeload: return ([], [])
        case .logSet: return (["exercise", "reps", "weightKg", "warmup", "goodForm", "bodyweight", "useSetDefaults"], ["exercise"])
        case .getWorkoutSetPlan: return (["exercise", "warmupBaseKg"], [])
        case .undoSet, .addCore, .removeWorkoutGuide: return (["exercise"], ["exercise"])
        case .finishWorkout: return (["energy", "soreness"], [])
        case .addExercise: return (["exercise", "permanent"] + prescription, ["exercise"])
        case .addCustomExercise: return (["name", "permanent"] + prescription, ["name", "muscles"])
        case .setSetSuggestion: return (["exercise", "exercises", "workouts", "program", "step", "reps", "weightKg", "enabled"], [])
        case .setRecommendedReps: return (["exercise", "program", "step", "reps"], ["exercise", "reps"])
        case .setWorkoutDefaults: return (["exercise", "program", "step", "weightKg", "reps", "warmup", "goodForm", "energy", "soreness", "clearDefaultFields"], [])
        case .setExerciseMuscles: return (["exercise", "step", "entryID", "muscles"], ["exercise", "muscles"])
        case .swapExercise: return (["exercise", "replacement", "permanent", "customReplacement"], ["exercise", "replacement"])
        case .adjustRest: return (["seconds"], ["seconds"])
        case .resolveGap: return (["restart", "startAfterGap"], ["restart"])
        case .changeWorkout: return (["day", "step", "position"], [])
        case .setProjection, .getSchedule: return (["day", "fromFirst"], [])
        case .resetProjection: return ([], [])
        case .switchProgram, .duplicateProgram: return (["name"], ["name"])
        case .saveMeasurements: return (["day", "weightKg", "heightCm", "waistCm", "bodyFatPercent"], [])
        case .deleteMeasurement: return (["entryID", "day", "metric"], [])
        case .logNutrition: return (["day", "label", "kcal", "proteinG", "carbsG", "fatG", "nutrientAmounts", "photoAssumptions"], [])
        case .editNutrition: return (["nutrientAmounts", "photoAssumptions", "entryID", "day", "label", "kcal", "proteinG", "carbsG", "fatG", "nutritionMode", "deriveCalories"], ["entryID"])
        case .deleteNutrition: return (["entryID", "day", "label"], [])
        case .setCalorieTarget: return (["kcal"], ["kcal"])
        case .exportFile, .shareFile: return (["format", "program"], ["format"])
        case .importFile, .shareFileExample: return (["format"], ["format"])
        case .openScreen: return (["partner", "screen", "restart", "startAfterGap", "insight", "strengthMetric", "day", "exercise", "name", "program", "step", "position", "fromFirst", "entryID", "label", "note", "enabled", "model", "showAllModels", "metric", "format", "kcal", "proteinG", "carbsG", "fatG", "weightKg", "heightCm", "waistCm", "bodyFatPercent", "energy", "soreness", "reps", "warmup", "goodForm", "bodyweight", "useSetDefaults", "warmupNumber", "warmupBaseKg", "clearDefaultFields", "permanent", "replacement", "customReplacement", "nutritionMode", "deriveCalories"] + prescription, ["screen"])
        case .syncWorkoutVideo: return (["exercise", "workouts", "exercises", "videoScope", "videoMatch"], [])
        case .setVideoPreferences: return (["videoMatch", "videoSource"], [])
        case .getInsights: return (["insight", "exercise", "strengthMetric", "day", "fromDay", "toDay"], ["insight"])
        case .getNutritionData: return (["day", "fromDay", "toDay"], [])
        case .getMeasurementData: return (["day", "fromDay", "toDay", "metric"], [])
        case .getWorkoutData: return (["entryID", "position", "historyOffset", "planOffset", "unfinishedOffset", "exercisePosition", "workouts", "exercises", "program", "day", "fromDay", "toDay"], [])
        case .setWorkoutGuide: return (["exercise", "guideURL"], ["exercise", "guideURL"])
        }
    }
}
