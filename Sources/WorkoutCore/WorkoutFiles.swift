import Foundation

package struct CSVImportPreview: Sendable {
    package var entries: [WorkoutEntry]
    package var duplicates: Int
    package var warnings: [String]
    package var errors: [String]
    package var workouts: Int { entries.count }
    package var sets: Int { entries.reduce(0) { $0 + $1.sets.values.reduce(0) { $0 + $1.count } } }
}

package enum WorkoutFiles {
    package static let maximumImportBytes = 50_000_000

    package static func readImportFile(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile != false else {
            throw FileFormatError.message("Choose a file, not a folder.")
        }
        if let size = values.fileSize, size > maximumImportBytes {
            throw FileFormatError.message("Choose a file no larger than 50 MB.")
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while let chunk = try handle.read(upToCount: min(1_048_576, maximumImportBytes + 1 - data.count)),
              !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= maximumImportBytes else {
                throw FileFormatError.message("Choose a file no larger than 50 MB.")
            }
        }
        return data
    }

    package static func decodeProgram(_ data: Data) throws -> Program {
        guard data.count <= maximumImportBytes else {
            throw FileFormatError.message("Choose a file no larger than 50 MB.")
        }
        // A program is a new plan, not a backup of the database. A single
        // program object is required; generated identity and presentation
        // metadata may be omitted when authoring a plan outside the app.
        let root: Any
        do { root = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) }
        catch { throw FileFormatError.message("This file is not valid JSON. Choose an actual program JSON file, not a web page or download link.") }
        let object: Any
        if let wrapped = root as? String {
            // Some share/download flows save the JSON document as a JSON string.
            // Unwrap exactly one layer, then enforce the same strict schema.
            guard let decoded = try? JSONSerialization.jsonObject(with: Data(wrapped.utf8), options: .fragmentsAllowed) else {
                throw FileFormatError.message("Expected a program JSON object, but this file contains a text value.")
            }
            object = decoded
        } else { object = root }
        guard var plan = object as? [String: Any] else {
            if object is [Any] {
                throw FileFormatError.message("Expected one program JSON object, but this file contains an array. Workout history JSON cannot be imported as a program.")
            }
            throw FileFormatError.message("Expected one program JSON object at the root of the file.")
        }
        if plan["programs"] != nil || plan["history"] != nil {
            throw FileFormatError.message("This is a full backup, not a program file. Use Restore full backup if you intend to replace your saved data.")
        }
        func record() -> [String: Any] {
            ["id": UUID().uuidString, "updatedAt": Date().timeIntervalSinceReferenceDate, "isDeleted": false]
        }
        func defaults(_ values: [String: Any], in object: inout [String: Any]) {
            for (key, value) in values where object[key] == nil { object[key] = value }
        }
        defaults(["record": record(), "closedDays": [7], "skipRestAfterClosedDay": true,
                  "deloadEveryWeeks": 7, "isBuiltIn": false], in: &plan)
        if var steps = plan["steps"] as? [[String: Any]] {
            for index in steps.indices {
                let rest = steps[index]["isRest"] as? Bool == true
                defaults(["record": record(), "templateRecord": record(), "focus": "",
                          "symbol": rest ? "moon.zzz" : "dumbbell", "isRest": false,
                          "variant": Variant.standard.rawValue], in: &steps[index])
                if var lifts = steps[index]["exercises"] as? [[String: Any]] {
                    for lift in lifts.indices {
                        let category = (lifts[lift]["category"] as? String).flatMap(ExerciseCategory.init(rawValue:))
                        defaults(["record": record(), "perLeg": false, "aliases": [String]()], in: &lifts[lift])
                        if let category {
                            defaults(["restSeconds": category.restSeconds], in: &lifts[lift])
                        }
                    }
                    steps[index]["exercises"] = lifts
                }
            }
            plan["steps"] = steps
        }
        let program: Program = try decodeJSON(JSONSerialization.data(withJSONObject: plan), label: "program")
        guard program.isValid, !program.record.isDeleted else {
            throw FileFormatError.message("This program has an invalid name, schedule, exercise prescription or record ID.")
        }
        return program
    }

    package static func decodeBackup(_ data: Data) throws -> TrainingLog {
        let backup: TrainingLog = try decodeJSON(data, label: "full backup")
        guard backup.isValid else {
            throw FileFormatError.message("This backup is invalid or requires a newer version.")
        }
        return backup
    }

    private static func decodeJSON<T: Decodable>(_ data: Data, label: String) throws -> T {
        guard data.count <= maximumImportBytes else {
            throw FileFormatError.message("Choose a file no larger than 50 MB.")
        }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch let error as DecodingError {
            let context: DecodingError.Context
            let detail: String
            switch error {
            case let .keyNotFound(key, value): context = value; detail = "Missing field \(key.stringValue)."
            case let .typeMismatch(type, value): context = value; detail = "Incorrect field type (expected \(type)). \(value.debugDescription)"
            case let .valueNotFound(_, value): context = value; detail = "Missing value."
            case let .dataCorrupted(value): context = value; detail = "Invalid JSON or field value."
            @unknown default: throw FileFormatError.message("Choose a valid \(label) JSON file.")
            }
            let path = context.codingPath.reduce("") { path, key in
                if let index = key.intValue { return path + "[\(index)]" }
                return path.isEmpty ? key.stringValue : path + "." + key.stringValue
            }
            throw FileFormatError.message("Choose a valid \(label) JSON file. \(detail) Location: \(path.isEmpty ? "file root" : path).")
        }
    }

    package static let columns = ["Date", "Session", "Exercise", "Set", "Reps", "Weight kg", "RIR",
                                  "Warm-up", "Good form", "Deload", "Prescribed sets", "Rep min", "Rep max"]

    package static func json<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(value)
    }

    package static func historyCSV(_ log: TrainingLog) -> Data {
        var rows = [columns + ["isExtra"]]
        for entry in log.visibleHistory {
            for lift in entry.session.exercises {
                for (index, set) in entry.visibleSets(for: lift).enumerated() {
                    rows.append([DayKey.string(from: entry.started), entry.session.name, lift.name, String(index + 1),
                                 String(set.reps), set.weight.map { String($0) } ?? "",
                                 set.reportedRIR.map { $0 == 3 ? "3+" : String($0) } ?? "",
                                 String(set.isWarmup), String(set.goodForm), String(entry.isDeload),
                                 String(lift.sets), String(lift.low), String(lift.high), String(lift.isExtra == true)])
                }
            }
        }
        return encodeCSV(rows)
    }

    package static func encodeCSV(_ rows: [[String]]) -> Data {
        Data(rows.map { $0.map { field in
            let guarded = field.first.map { "=+-@\t\r".contains($0) } == true ? "'" + field : field
            return "\"" + guarded.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }.joined(separator: ",") }.joined(separator: "\r\n").utf8)
    }

    package static func parseCSV(_ text: String) throws -> [[String]] {
        enum Mode { case field, quoted, afterQuote }
        var mode = Mode.field
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var previousCR = false
        for char in text.drop(while: { $0 == "\u{feff}" }) {
            if previousCR {
                previousCR = false
                if char == "\n" { continue }
            }
            switch mode {
            case .quoted:
                if char == "\"" { mode = .afterQuote } else { field.append(char) }
            case .afterQuote:
                if char == "\"" { field.append(char); mode = .quoted }
                else if char == "," { row.append(field); field = ""; mode = .field }
                else if char == "\r" || char == "\n" || char == "\r\n" {
                    row.append(field); rows.append(row); row = []; field = ""; mode = .field
                    previousCR = char == "\r"
                } else { throw FileFormatError.message("Unexpected text after a quoted field.") }
            case .field:
                if char == "\"" {
                    guard field.isEmpty else { throw FileFormatError.message("Quote inside an unquoted field.") }
                    mode = .quoted
                } else if char == "," { row.append(field); field = "" }
                else if char == "\r" || char == "\n" || char == "\r\n" {
                    row.append(field); rows.append(row); row = []; field = ""
                    previousCR = char == "\r"
                } else { field.append(char) }
            }
        }
        guard mode != .quoted else { throw FileFormatError.message("Unclosed quoted field.") }
        if !row.isEmpty || !field.isEmpty || mode == .afterQuote { row.append(field); rows.append(row) }
        return rows
    }

    package static func previewHistoryCSV(_ data: Data, into log: TrainingLog,
                                          calendar: Calendar = .current) -> CSVImportPreview {
        var result = CSVImportPreview(entries: [], duplicates: 0, warnings: [], errors: [])
        guard data.count <= maximumImportBytes, let text = String(data: data, encoding: .utf8) else {
            result.errors = ["Choose a UTF-8 CSV file smaller than 50 MB."]; return result
        }
        let rows: [[String]]
        do { rows = try parseCSV(text) }
        catch { result.errors = [error.localizedDescription]; return result }
        guard let header = rows.first, Set(header).count == header.count, Array(header.prefix(columns.count)) == columns else {
            result.errors = ["The CSV header must match the exported history header."]; return result
        }
        let extras = Array(header.dropFirst(columns.count)).filter { $0 != "isExtra" }
        if !extras.isEmpty { result.warnings.append("Ignored extra columns: " + extras.joined(separator: ", ")) }
        let extraIndex = header.firstIndex(of: "isExtra")
        struct Row {
            let date: Date
            let day: String
            let title: String
            let name: String
            let index: Int
            let set: WorkingSet
            let prescription: Exercise
            let deload: Bool
        }
        var parsed: [Row] = []
        for (offset, row) in rows.dropFirst().enumerated() {
            guard !row.allSatisfy(\.isEmpty) else { continue }
            let line = offset + 2
            func fail(_ message: String) {
                if result.errors.count < 20 { result.errors.append("Row \(line): \(message)") }
            }
            guard row.count == header.count else { fail("The number of fields does not match the header."); continue }
            let date = DayKey.date(from: row[0], calendar: calendar) ?? ISO8601DateFormatter().date(from: row[0])
            guard let date else { fail("Invalid date."); continue }
            guard !row[1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !Exercise.slug(row[2]).isEmpty,
                  let setIndex = Int(row[3]), setIndex > 0,
                  let reps = Int(row[4]), (0...999).contains(reps),
                  let prescribed = Int(row[10]), (1...30).contains(prescribed),
                  let low = Int(row[11]), let high = Int(row[12]), (1...999).contains(low), (low...999).contains(high)
            else { fail("Invalid session, exercise, set number, reps, or prescription."); continue }
            let weight = Double(row[5])
            guard row[5].isEmpty || weight.map({ $0.isFinite && (0...10_000).contains($0) }) == true else {
                fail("Weight must be empty or between 0 and 10000 kg."); continue
            }
            let rir = row[6] == "3+" ? 3 : Int(row[6])
            guard row[6].isEmpty || rir.map({ (0...3).contains($0) }) == true else { fail("RIR must be empty or 0–3."); continue }
            guard let warmup = Bool(row[7]), let form = Bool(row[8]), let deload = Bool(row[9]),
                  extraIndex.map({ Bool(row[$0]) != nil }) ?? true else { fail("Flags must be true or false."); continue }
            let definition = log.definition(matching: row[2])
            let source = log.availableExercises.first { candidate in
                definition.map { $0.id == candidate.exerciseID } ?? (candidate.slug == Exercise.slug(row[2]))
            }
            var lift = Exercise(row[2], prescribed, low, high,
                                compound: (definition?.category ?? source?.category) == .compound,
                                perLeg: source?.perLeg ?? false, muscles: definition?.muscles ?? source?.muscles ?? [])
            lift.definitionID = definition?.id ?? source?.exerciseID
            lift.isExtra = extraIndex.flatMap { Bool(row[$0]) }
            lift.isOptional = lift.isExtra == true ? true : nil
            parsed.append(Row(date: date, day: DayKey.string(from: date, calendar: calendar), title: row[1], name: row[2],
                              index: setIndex, set: .init(reps: reps, weight: weight, rir: rir, isWarmup: warmup, goodForm: form),
                              prescription: lift, deload: deload))
        }
        guard result.errors.isEmpty else { return result }
        let grouped = Dictionary(grouping: parsed) { $0.day }
        for day in grouped.keys.sorted() {
            guard let daily = grouped[day], let first = daily.first else { continue }
            if let active = log.active, calendar.isDate(active.started, inSameDayAs: first.date) {
                result.errors.append("\(day): Finish or discard the unfinished workout before importing this day.")
                continue
            }
            let titles = Set(daily.map(\.title))
            guard titles.count == 1, Set(daily.map(\.deload)).count == 1 else {
                result.errors.append("\(day): Day already has a workout or conflicting rows."); continue
            }
            let existing = log.visibleHistory.filter { !$0.session.isRest && DayKey.string(from: $0.started, calendar: calendar) == day }
            func fingerprint(_ lift: Exercise, _ index: Int, _ set: WorkingSet) -> String {
                "\(lift.exerciseID)|\(index)|\(set.reps)|\(set.weight.map { String($0) } ?? "")|\(set.reportedRIR.map(String.init) ?? "")|\(set.isWarmup)|\(set.goodForm)"
            }
            var seen = Set(existing.flatMap { entry in entry.session.exercises.flatMap { lift in
                entry.visibleSets(for: lift).enumerated().map { fingerprint(lift, $0.offset + 1, $0.element) }
            } })
            var additions: [Row] = []
            var indexed: [String: String] = [:]
            for item in daily {
                let indexKey = item.prescription.exerciseID.uuidString + "|" + String(item.index)
                let contents = fingerprint(item.prescription, item.index, item.set)
                if let prior = indexed[indexKey], prior != contents {
                    result.errors.append("\(day): An exercise has conflicting data for set \(item.index).")
                    continue
                }
                indexed[indexKey] = contents
                if seen.insert(contents).inserted { additions.append(item) }
                else { result.duplicates += 1 }
            }
            if !existing.isEmpty && !additions.isEmpty {
                result.errors.append("\(day): Day already has a workout."); continue
            }
            guard !additions.isEmpty else { continue }
            let step = log.program.steps.firstIndex { $0.name.caseInsensitiveCompare(first.title) == .orderedSame } ?? 0
            var session = TrainingSession(id: 3, name: first.title, focus: "Imported workout", exercises: [], isRest: false)
            var sets: [String: [WorkingSet]] = [:]
            for id in additions.map({ $0.prescription.exerciseID }).filterUnique() {
                let group = additions.filter { $0.prescription.exerciseID == id }.sorted { $0.index < $1.index }
                guard let exercise = group.first?.prescription else { continue }
                guard group.allSatisfy({ $0.prescription.sets == exercise.sets && $0.prescription.low == exercise.low
                    && $0.prescription.high == exercise.high && $0.prescription.isExtra == exercise.isExtra }) else {
                    result.errors.append("\(day): Conflicting prescriptions for \(exercise.name).")
                    continue
                }
                session.exercises.append(exercise)
                sets[exercise.id] = group.map(\.set)
            }
            var entry = WorkoutEntry(programID: log.program.id, step: step, cycle: log.state.cycleIndex,
                                     started: first.date, session: session, isDeload: first.deload)
            entry.completed = first.date
            entry.sets = sets
            result.entries.append(entry)
        }
        if !result.errors.isEmpty { result.entries = []; result.errors = Array(result.errors.prefix(20)) }
        return result
    }
}

package enum FileFormatError: LocalizedError {
    case message(String)
    package var errorDescription: String? { if case let .message(message) = self { return message }; return nil }
}

extension Array where Element: Hashable {
    fileprivate func filterUnique() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}

extension TrainingLog {
    /// Import as a new program without modifying the existing catalog or history on failure.
    @discardableResult
    package mutating func importProgram(_ source: Program, activate: Bool = false) throws -> UUID {
        guard source.isValid, !source.record.isDeleted else {
            throw FileFormatError.message("This program is invalid.")
        }
        var draft = self
        try draft.reconcileExerciseCatalog()
        var namesByID: [UUID: String] = [:]
        for lift in source.steps.flatMap(\.exercises) {
            if let id = lift.definitionID {
                if let definition = draft.definition(id: id) {
                    guard definition.slug == lift.slug || definition.previousSlugs.contains(lift.slug) else {
                        throw FileFormatError.message("The exercise ID for \(lift.name) belongs to \(definition.name). Correct the program before importing.")
                    }
                } else {
                    guard namesByID[id] == nil || namesByID[id] == lift.slug else {
                        throw FileFormatError.message("Different exercises share the same ID in this program.")
                    }
                    namesByID[id] = lift.slug
                }
            }
        }
        let program = source.copy(named: source.name)
        draft.saveProgram(program)
        if activate { draft.switchProgram(to: program.id) }
        try draft.reconcileExerciseCatalog()
        guard draft.isValid, draft.programs.contains(where: { $0.id == program.id }) else {
            throw FileFormatError.message("The program could not be added without conflicting with existing workout data.")
        }
        self = draft
        return program.id
    }

    @discardableResult
    package mutating func importHistoryCSV(_ data: Data) -> CSVImportPreview {
        var preview = WorkoutFiles.previewHistoryCSV(data, into: self)
        guard preview.errors.isEmpty else { return preview }
        var draft = self
        draft.history.append(contentsOf: preview.entries)
        draft.history.sort { $0.started < $1.started }
        do {
            try draft.reconcileExerciseCatalog()
            guard draft.isValid else { throw FileFormatError.message("The imported history conflicts with existing workout data.") }
            self = draft
        } catch {
            preview.entries = []
            preview.errors = [error.localizedDescription]
        }
        return preview
    }
}
