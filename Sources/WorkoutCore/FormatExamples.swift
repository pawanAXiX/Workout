import Foundation

package struct FormatDoc: Identifiable, Sendable {
    package let fieldPath: String
    package let type: String
    package let required: Bool
    package let notes: String
    package var id: String { fieldPath }
}

package enum ExportFormat: String, CaseIterable, Sendable {
    case program = "Program JSON", backup = "Full backup", history = "History JSON", csv = "History CSV"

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

    package static func fields(_ format: ExportFormat, data: Data) -> [FormatDoc] {
        if format == .csv {
            return (WorkoutFiles.columns + ["isExtra"]).map {
                FormatDoc(fieldPath: $0, type: "CSV field", required: $0 != "isExtra", notes: description($0))
            }
        }
        guard let value = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var fields: [String: FormatDoc] = [:]
        func walk(_ value: Any, at path: String) {
            if let object = value as? [String: Any] {
                for (key, child) in object {
                    let full = path.isEmpty ? key : path + "." + key
                    let type: String
                    if child is [String: Any] { type = "object" }
                    else if child is [Any] { type = "array" }
                    else if child is String { type = "string" }
                    else if child is NSNumber { type = "number or boolean" }
                    else { type = "optional" }
                    fields[full] = FormatDoc(fieldPath: full, type: type,
                                             required: !["settings", "dayPlanOverrides", "isExtra", "isOptional", "energy", "soreness"].contains(key),
                                             notes: description(key))
                    walk(child, at: full)
                }
            } else if let array = value as? [Any] {
                for child in array { walk(child, at: path + "[]") }
            }
        }
        walk(value, at: "")
        return fields.values.sorted { $0.fieldPath < $1.fieldPath }
    }

    private static func description(_ key: String) -> String {
        switch key {
        case "id": "UUID identifying this record."
        case "updatedAt": "Last change time in the app's JSON date encoding."
        case "isDeleted": "Soft-delete flag. Preserve for backup fidelity."
        case "Date": "Local calendar date in yyyy-MM-dd. Older ISO timestamp exports are also accepted."
        case "Weight kg", "weight": "Load in kilograms. Empty or omitted for bodyweight."
        case "RIR", "rir": "Reps left in reserve, 0 through 3. The CSV accepts 3+."
        case "Set": "One-based set index within the exercise."
        case "isExtra": "Optional extra-exercise flag."
        case "Warm-up", "isWarmup": "Warm-up flag. Warm-ups are excluded from volume and records."
        case "Good form", "goodForm": "Whether the movement was performed with good form."
        case "Deload", "isDeload": "Whether this was a lighter recovery workout."
        case "Rep min", "low": "Lower end of the prescribed rep range."
        case "Rep max", "high": "Upper end of the prescribed rep range."
        case "Prescribed sets", "sets": "Prescribed set count or logged sets keyed by exercise UUID."
        case "record": "Record identity and change metadata."
        case "states": "Program UUID and cycle progress pairs."
        case "history": "Completed workout and recovery snapshots."
        case "active": "Unfinished workout snapshot."
        case "metrics": "Body measurement records."
        case "programs": "Saved training programs."
        case "notificationEnabled", "healthEnabled": "Stored device preference. iOS permission is still required."
        default: "App field. Preserve the generated value type and key when restoring."
        }
    }
}
