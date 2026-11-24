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
                                 set.rir.map { $0 == 3 ? "3+" : String($0) } ?? "",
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
                else if char == "\r" || char == "\n" {
                    row.append(field); rows.append(row); row = []; field = ""; mode = .field
                    previousCR = char == "\r"
                } else { throw FileFormatError.message("Unexpected text after a quoted field.") }
            case .field:
                if char == "\"" {
                    guard field.isEmpty else { throw FileFormatError.message("Quote inside an unquoted field.") }
                    mode = .quoted
                } else if char == "," { row.append(field); field = "" }
                else if char == "\r" || char == "\n" {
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
        guard data.count <= 50_000_000, let text = String(data: data, encoding: .utf8) else {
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
            guard !row[1].isEmpty, !row[2].isEmpty,
                  let setIndex = Int(row[3]), setIndex > 0,
                  let reps = Int(row[4]), (0...200).contains(reps),
                  let prescribed = Int(row[10]), (1...30).contains(prescribed),
                  let low = Int(row[11]), let high = Int(row[12]), (1...999).contains(low), (low...999).contains(high)
            else { fail("Invalid session, exercise, set number, reps, or prescription."); continue }
            let weight = Double(row[5])
            guard row[5].isEmpty || weight.map({ $0.isFinite && (0...1000).contains($0) }) == true else {
                fail("Weight must be empty or between 0 and 1000 kg."); continue
            }
            let rir = row[6] == "3+" ? 3 : Int(row[6])
            guard row[6].isEmpty || rir.map({ (0...3).contains($0) }) == true else { fail("RIR must be empty or 0–3."); continue }
            guard let warmup = Bool(row[7]), let form = Bool(row[8]), let deload = Bool(row[9]),
                  extraIndex.map({ Bool(row[$0]) != nil }) ?? true else { fail("Flags must be true or false."); continue }
            var lift = log.availableExercises.first { Exercise.key($0.name) == Exercise.key(row[2]) }
                ?? Exercise(row[2], prescribed, low, high)
            lift.record = Record()
            lift.name = row[2]
            lift.sets = prescribed
            lift.low = low
            lift.high = high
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
            func fingerprint(_ name: String, _ index: Int, _ set: WorkingSet) -> String {
                "\(Exercise.key(name))|\(index)|\(set.reps)|\(set.weight.map { String($0) } ?? "")"
            }
            var seen = Set(existing.flatMap { entry in entry.session.exercises.flatMap { lift in
                entry.visibleSets(for: lift).enumerated().map { fingerprint(lift.name, $0.offset + 1, $0.element) }
            } })
            var additions: [Row] = []
            var indexed: [String: String] = [:]
            for item in daily {
                let indexKey = Exercise.key(item.name) + "|" + String(item.index)
                let contents = fingerprint(item.name, item.index, item.set)
                if let prior = indexed[indexKey], prior != contents {
                    result.errors.append("\(day): An exercise has conflicting data for set \(item.index).")
                    continue
                }
                indexed[indexKey] = contents
                if seen.insert(fingerprint(item.name, item.index, item.set)).inserted { additions.append(item) }
                else { result.duplicates += 1 }
            }
            if !existing.isEmpty && !additions.isEmpty {
                result.errors.append("\(day): Day already has a workout."); continue
            }
            guard !additions.isEmpty else { continue }
            let step = log.program.steps.firstIndex { $0.name.caseInsensitiveCompare(first.title) == .orderedSame } ?? 0
            var session = TrainingSession(id: 3, name: first.title, focus: "Imported workout", exercises: [], isRest: false)
            var sets: [String: [WorkingSet]] = [:]
            for name in additions.map(\.name).filterUnique() {
                let group = additions.filter { $0.name == name }.sorted { $0.index < $1.index }
                guard let exercise = group.first?.prescription else { continue }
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
    @discardableResult
    package mutating func importHistoryCSV(_ data: Data) -> CSVImportPreview {
        let preview = WorkoutFiles.previewHistoryCSV(data, into: self)
        guard preview.errors.isEmpty else { return preview }
        history.append(contentsOf: preview.entries)
        history.sort { $0.started < $1.started }
        return preview
    }
}
