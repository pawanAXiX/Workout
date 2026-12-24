import Foundation

package struct WorkoutHistoryQuery {
    package enum EntryKind: String, CaseIterable {
        case all = "All entries", workouts = "Workouts", recovery = "Recovery"
    }

    package var search: String = ""
    package var day: Date?
    package var programID: UUID?
    package var entryID: UUID?
    package var exactWorkoutName: String?
    package var kind: EntryKind = .all

    package init(search: String = "", day: Date? = nil, programID: UUID? = nil,
                 entryID: UUID? = nil, exactWorkoutName: String? = nil, kind: EntryKind = .all) {
        self.search = search
        self.day = day
        self.programID = programID
        self.entryID = entryID
        self.exactWorkoutName = exactWorkoutName
        self.kind = kind
    }

    package func matching(_ entries: [WorkoutEntry], calendar: Calendar = .current) -> [WorkoutEntry] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            (entryID.map { entry.id == $0 } ?? true)
                && (programID.map { entry.programID == $0 } ?? true)
                && (day.map { calendar.isDate($0, inSameDayAs: entry.started) } ?? true)
                && (exactWorkoutName.map { entry.session.name.caseInsensitiveCompare($0) == .orderedSame } ?? true)
                && (kind == .all || (kind == .recovery) == entry.session.isRest)
                && (term.isEmpty || entry.session.name.localizedStandardContains(term)
                    || entry.session.exercises.contains { $0.name.localizedStandardContains(term) })
        }.sorted { $0.started > $1.started }
    }
}
