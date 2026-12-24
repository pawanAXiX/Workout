import Foundation

package struct FormatDoc: Identifiable, Sendable {
    package let file: ExportFormat
    package let fieldPath: String
    package let type: String
    package let required: Bool
    package let notes: String
    package var id: String { fieldPath }
}

package enum ExportFormat: String, CaseIterable, Sendable {
    case program = "Program JSON", backup = "Full backup", history = "History JSON", csv = "History CSV"

    package init(coachFormat: CoachFileFormat) throws {
        switch coachFormat {
        case .programJSON: self = .program
        case .backupJSON: self = .backup
        case .historyJSON: self = .history
        case .historyCSV: self = .csv
        case .historyPDF, .nutritionCSV: throw FileFormatError.message("Choose Program JSON, Full backup, History JSON, or History CSV.")
        }
    }

    package var restores: String {
        switch self {
        case .program: "Import in Settings → Programs to add a new program."
        case .backup: "Restore full backup replaces local data after confirmation. API keys are never included."
        case .history: "Read-only export. Use Full backup to restore everything."
        case .csv: "Import history CSV merges sessions and skips duplicate sets."
        }
    }

    package var rules: String {
        if self == .csv {
            return "UTF-8, comma-separated, one row per set. First row must be the header exactly as exported. Use a dot for decimals. Weights are kilograms. Dates are yyyy-MM-dd. true/false for flags. Wrap text containing commas or quotes in double quotes and double any quote inside."
        }
        if self == .program {
            return "Use one JSON object with a name and ordered steps. Each exercise needs its name, category, muscle groups, sets and rep range. Existing exercise definition IDs are optional; the app creates program and placement IDs on import. The example includes all native fields, but generated records and fields marked optional can be omitted."
        }
        return "Use the generated structure and preserve field names and types. UUIDs identify records. Dates use the app's JSON date encoding, seconds since 1 January 2001. Optional values may be omitted. Keep a full backup before replacing local data."
    }
}

package enum FormatExamples {
    package static func exampleLog() -> TrainingLog {
        var first = TrainingPlan.sessions[0]
        first.exercises = Array(first.exercises.prefix(1))
        var program = Program(name: "Example program", steps: [first, TrainingPlan.sessions[4]])
        program.closedDays = []
        var log = TrainingLog(program: program)
        let date = DayKey.date(from: "2026-01-01")!
        log.advance(on: date)
        if let lift = log.active?.session.exercises.first {
            for _ in 0..<3 { log.record(.init(reps: 8, weight: 20, rir: 2), for: lift.id, at: date) }
        }
        log.finish(on: date)
        log.reconcile(on: Calendar.current.date(byAdding: .day, value: 2, to: date)!)
        log.logMetric(70, kind: .weight, on: date)
        log.saveNutrition(.init(date: date, label: "Lunch", mode: .macros, directKcal: nil, protein: 30, carbs: 50, fat: 10))
        return log
    }

    package static func data(_ format: ExportFormat) throws -> Data {
        let log = exampleLog()
        switch format {
        case .program: return try WorkoutFiles.json(log.program)
        case .backup: return try WorkoutFiles.json(log)
        case .history: return try WorkoutFiles.json(log.visibleHistory)
        case .csv: return WorkoutFiles.historyCSV(log)
        }
    }

    // This schema documents optional keys as well as the keys present in the generated example.
    package static func fields(_ format: ExportFormat, data: Data) -> [FormatDoc] {
        var result: [FormatDoc] = []
        func add(_ path: String, _ type: String, _ required: Bool = true, _ notes: String) {
            result.append(FormatDoc(file: format, fieldPath: path, type: type, required: required, notes: notes))
        }
        func record(_ path: String, generated: Bool = false) {
            add(path, "object", !generated, generated ? "Optional; the app generates a new record when omitted." : "Record identity, update time and deletion state.")
            add(path + ".id", "UUID string", true, "Stable record identifier. Required if a record is included.")
            add(path + ".updatedAt", "number", true, "Seconds since 1 January 2001. Required if a record is included.")
            add(path + ".isDeleted", "boolean", true, "Soft-deleted records are retained for backup and sync fidelity. Required if a record is included.")
        }
        func exercise(_ path: String) {
            record(path + ".record", generated: format == .program)
            add(path + ".definitionID", "UUID string", false, "Shared exercise definition ID. Omit for a new exercise or to match an existing exercise by its canonical name.")
            add(path + ".name", "string", true, "Exercise name; must contain letters or numbers.")
            add(path + ".sets", "integer", true, "Prescribed working sets, 1–30.")
            add(path + ".low", "integer", true, "Minimum prescribed reps, 1–999.")
            add(path + ".high", "integer", true, "Maximum reps, at least low and at most 999.")
            add(path + ".restSeconds", "integer", format != .program, "Rest between working sets, 15–900 seconds. Program import defaults to 150 for compounds, 75 for isolation.")
            add(path + ".perLeg", "boolean", format != .program, "Reps apply to each leg; defaults to false on program import.")
            add(path + ".category", "string", true, "Compound or Isolation, including capitalization.")
            add(path + ".muscles", "string array", true, "Names from the app's existing nine muscle groups.")
            add(path + ".aliases", "string array", format != .program, "Normalized names linking exercise history after swaps. Defaults to empty.")
            add(path + ".isOptional", "boolean", false, "Added work excluded from the planned-set target.")
            add(path + ".isExtra", "boolean", false, "Marks an exercise added through Add exercise.")
            add(path + ".note", "string", false, "Exercise-specific instructions.")
            add(path + ".recommendedReps", "integer", false, "Optional recommendation, 1–999.")
            add(path + ".automaticRest", "boolean", false, "Override automatic rest timer behavior.")
            add(path + ".machineWeightIncrement", "boolean", false, "Use the 5 kg machine increment instead of the default 2.5 kg.")
            add(path + ".supersetID", "UUID string", false, "Shared by exercises paired in the same workout; remapped on import.")
        }
        func step(_ path: String) {
            record(path + ".record", generated: format == .program); record(path + ".templateRecord", generated: format == .program)
            add(path + ".name", "string", true, "Workout or recovery step title.")
            add(path + ".focus", "string", format != .program, "Description of the session's focus.")
            add(path + ".symbol", "string", format != .program, "SF Symbol name for this step.")
            add(path + ".note", "string", false, "Training notes.")
            add(path + ".isRest", "boolean", format != .program, "Rest steps have no exercises. Defaults to false.")
            add(path + ".variant", "string", format != .program, "Standard, A · Heavy, or B · Volume. Defaults to Standard.")
            add(path + ".exercises", "array", true, "Ordered exercise prescriptions; empty for recovery.")
            exercise(path + ".exercises[]")
        }
        func program(_ path: String) {
            let p = path.isEmpty ? "" : path + "."
            record(p + "record", generated: format == .program)
            add(p + "name", "string", true, "Program name.")
            add(p + "closedDays", "integer array", format != .program, "Gym closure weekdays: 1 Sunday through 7 Saturday. Defaults to Saturday.")
            add(p + "skipRestAfterClosedDay", "boolean", format != .program, "Skip a natural recovery step immediately after a closure. Defaults to true.")
            add(p + "deloadEveryWeeks", "integer", format != .program, "Deload reminder interval, 6–8 weeks. Defaults to 7.")
            add(p + "isBuiltIn", "boolean", format != .program, "Whether this program receives built-in template upgrades. Imports are always custom programs.")
            add(p + "isLocked", "boolean", false, "Deletion protection. New imports are unlocked.")
            add(p + "planRevision", "integer", false, "Built-in plan revision used for additive plan upgrades.")
            add(p + "steps", "array", true, "One to sixty ordered workout and recovery steps, including a workout.")
            step(p + "steps[]")
        }
        func workout(_ path: String) {
            record(path + ".record")
            add(path + ".programID", "UUID string", true, "The program containing the original session.")
            add(path + ".step", "integer", true, "Original zero-based cycle step.")
            add(path + ".cycle", "integer", true, "Nonnegative cycle index.")
            add(path + ".started", "number", true, "Start time in seconds since 1 January 2001.")
            add(path + ".completed", "number", false, "Completion time; omitted for an unfinished session.")
            add(path + ".session", "object", true, "Saved prescription snapshot, preserved when the program changes.")
            step(path + ".session")
            add(path + ".isDeload", "boolean", true, "Lighter recovery-week session.")
            add(path + ".energy", "integer", false, "Optional energy rating, 1–5.")
            add(path + ".soreness", "integer", false, "Optional soreness rating, 1–5.")
            add(path + ".sets", "object", true, "Exercise UUID strings mapped to arrays of logged sets.")
            let setPath = path + ".sets.<exerciseID>[]"
            record(setPath + ".record")
            add(setPath + ".reps", "integer", true, "Logged reps. CSV imports allow zero through 200; live logging requires positive reps.")
            add(setPath + ".weight", "number", false, "Kilograms, omitted for bodyweight.")
            add(setPath + ".recommendedReps", "integer", false, "Target at logging time for estimated RIR. Older manually rated records omit it.")
            add(setPath + ".rir", "integer", false, "RIR value, 0–3. Three represents 3+. New logged sets use a rep-target estimate.")
            add(setPath + ".isWarmup", "boolean", true, "Warm-ups do not count toward working volume or records.")
            add(setPath + ".goodForm", "boolean", true, "Only good-form weighted working sets qualify for personal records.")
        }
        switch format {
        case .csv:
            let notes = ["Local day yyyy-MM-dd; older ISO timestamps are accepted.", "Workout title.", "Exercise name.",
                         "One-based set number.", "Integer reps, 0–200.", "Kilograms, 0–1000, or empty for bodyweight.",
                         "0–3, 3+, or empty.", "true or false.", "true or false.", "true or false.",
                         "Working-set prescription, 1–30.", "Minimum reps, 1–999.", "Maximum reps, at least minimum and at most 999.",
                         "Optional trailing true/false extra-exercise flag."]
            for (index, name) in (WorkoutFiles.columns + ["isExtra"]).enumerated() {
                add(name, "CSV field", name != "isExtra", notes[index])
            }
        case .program: program("")
        case .history: workout("[]")
        case .backup:
            add("formatVersion", "integer", true, "Must be 2 for this backup schema; application version is separate.")
            record("record")
            add("programs", "array", true, "All saved programs, with at least one non-deleted program.")
            program("programs[]")
            add("selectedProgramID", "UUID string", true, "Identifier of an existing non-deleted program.")
            add("states", "array", true, "Swift Codable UUID dictionary: alternating program UUID and progress object values.")
            record("states[].record")
            for key in ["pointer", "cycleCount", "restartedCycles", "pausedDays"] {
                add("states[]." + key, "integer", true, key == "pointer" ? "Zero-based current step index, within the program's steps." : "Nonnegative cycle or rest counter.")
            }
            add("states[].extraRestDays", "number array", true, "Extra rest dates in the app's JSON date encoding.")
            for key in ["lastCompletedDate", "lastDeloadDate", "firstTrainingDate", "deloadUntil", "remindDeloadAfter", "restReadyOn", "gapAcknowledgedFor"] {
                add("states[]." + key, "number", false, "Optional training-state date in seconds since 1 January 2001.")
            }
            add("history", "array", true, "Completed workout and recovery snapshots."); workout("history[]")
            add("active", "object", false, "Unfinished session snapshot."); workout("active")
            add("restDeadline", "number", false, "Rest timer deadline in the app's JSON date encoding.")
            add("metrics", "array", true, "Body measurements."); record("metrics[].record")
            add("metrics[].date", "number", true, "Measurement date in the app's JSON date encoding.")
            add("metrics[].kind", "string", true, "Weight, Height, Waist, or Body fat, including capitalization.")
            add("metrics[].value", "number", true, "Weight in kg (1–1000), waist in cm (1–600), body fat percentage (0.1–100).")
            for key in ["notificationEnabled", "healthEnabled"] { add(key, "boolean", true, "Stored preference; iOS authorization is still required.") }
            add("healthSynced", "UUID array", true, "Workout IDs already written to Apple Health.")
            add("settings", "object", false, "Saved projection preferences.")
            add("settings.projectionStartDayKey", "string", false, "Local day yyyy-MM-dd; omitted means today.")
            add("settings.projectionStartMode", "string", false, "current or step1; omitted means current.")
            add("dayPlanOverrides", "array", false, "One planned workout change per local day.")
            add("dayPlanOverrides[].dayKey", "string", true, "Local day yyyy-MM-dd.")
            add("dayPlanOverrides[].stepIndex", "integer", true, "Zero-based step in the active program.")
            add("dayPlanOverrides[].createdAt", "number", true, "Time the override was created.")
            add("dayPlanOverrides[].stepID", "UUID string", false, "Stable step identity used when the program is reordered.")
            add("dailyCalorieTarget", "integer", false, "Daily goal in kcal, 1–10000.")
            add("workoutVideos", "object", false, "Saved YouTube video references keyed by normalized exercise name. Search credentials are excluded.")
            add("workoutVideos.<exercise>.videoID", "string", true, "YouTube video identifier.")
            add("nutritionEntries", "array", false, "Individual calorie or macro entries.")
            add("nutritionEntries[].reportedKcal", "number", false, "Optional reported calories in a macro entry. When present, these calories are used instead of calculating energy from the macros.")
            for (key, type, required, notes) in [
                ("id", "UUID string", true, "Stable entry ID."), ("dayKey", "string", true, "Local day yyyy-MM-dd."),
                ("createdAt", "number", true, "Entry creation time in seconds since 1 January 2001."),
                ("label", "string", false, "Optional meal label, up to 40 characters."),
                ("mode", "string", true, "calories or macros."), ("kcal", "number", true, "Positive total up to 10000 kcal."),
                ("proteinG", "number", false, "Protein grams, 0–1000."), ("carbsG", "number", false, "Carbohydrate grams, 0–1000."),
                ("fatG", "number", false, "Fat grams, 0–1000. Macro entries use kcal = 4p + 4c + 9f.")
            ] { add("nutritionEntries[]." + key, type, required, notes) }
            add("aiProviders", "array", false, "Provider settings only. API keys and chat conversations are never exported.")
            for (key, type, required, notes) in [
                ("id", "UUID string", true, "Provider ID used to locate a separately stored key."),
                ("name", "string", true, "Display name."), ("kind", "string", true, "openai, anthropic, gemini, or openai_compatible."),
                ("baseURL", "string", true, "HTTPS API URL without embedded credentials, query or fragment."),
                ("model", "string", true, "Selected provider model ID."), ("isActive", "boolean", true, "At most one provider is active."),
                ("cachedModels", "array", false, "Cached model picker data."), ("modelsFetchedAt", "number", false, "Cache refresh time.")
            ] { add("aiProviders[]." + key, type, required, notes) }
            add("aiProviders[].cachedModels[].id", "string", true, "Provider model ID.")
            add("aiProviders[].cachedModels[].displayName", "string", false, "Readable model name.")
            add("aiProviders[].cachedModels[].created", "number", false, "Model release or creation date.")
            add("coachPrivacy", "object", false, "Which data sections may be shared after provider consent.")
            for key in ["workouts", "body", "nutrition", "program"] { add("coachPrivacy." + key, "boolean", true, "Include this section in the Coach context.") }
            add("coachReferences", "array", false, "User-written reference notes, at most three enabled.")
            for (key, type, notes) in [("id", "UUID string", "Stable note ID."), ("title", "string", "Reference title."),
                                      ("text", "string", "Reference text, up to 8000 characters."), ("enabled", "boolean", "Include this note in Coach instructions.")] {
                add("coachReferences[]." + key, type, true, notes)
            }
        }
        return result
    }
}
