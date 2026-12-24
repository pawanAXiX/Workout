import Foundation

package struct WorkoutSnapshot: Codable, Sendable {
    package let headline: String
    package let step: Int
    package let totalSteps: Int
    package let lastSession: Date?
    package let streak: Int
    package let canStart: Bool
    package let sessionID: UUID?
    package let liftID: String?
    package let exercise: String?
    package let setNumber: Int?
    package let sets: Int?
    package let reps: Int?
    package let weight: Double?
    package let restFrom: Date?
    package let restUntil: Date?
    package let targetRevision: Date?

    package init(headline: String, step: Int, totalSteps: Int, lastSession: Date?, streak: Int, canStart: Bool,
                 sessionID: UUID?, liftID: String?, exercise: String?, setNumber: Int?, sets: Int?,
                 reps: Int?, weight: Double?, restFrom: Date?, restUntil: Date?, targetRevision: Date? = nil) {
        self.headline = headline
        self.step = step
        self.totalSteps = totalSteps
        self.lastSession = lastSession
        self.streak = streak
        self.canStart = canStart
        self.sessionID = sessionID
        self.liftID = liftID
        self.exercise = exercise
        self.setNumber = setNumber
        self.sets = sets
        self.reps = reps
        self.weight = weight
        self.restFrom = restFrom
        self.restUntil = restUntil
        self.targetRevision = targetRevision
    }

    package static let empty = WorkoutSnapshot(headline: "Open My Workout", step: 1, totalSteps: 8, lastSession: nil,
                                               streak: 0, canStart: false, sessionID: nil, liftID: nil, exercise: nil,
                                               setNumber: nil, sets: nil, reps: nil, weight: nil, restFrom: nil, restUntil: nil)
}

package struct WorkoutDaySnapshot: Codable, Sendable {
    package let date: Date
    package let snapshot: WorkoutSnapshot

    package init(date: Date, snapshot: WorkoutSnapshot) {
        self.date = date
        self.snapshot = snapshot
    }
}

package struct WorkoutCommand: Codable, Sendable {
    package enum Action: String, Codable, Sendable { case start, quickSet }
    package let id: UUID
    package let action: Action
    package let created: Date
    package let sessionID: UUID?
    package let liftID: String?
    package let expectedSet: Int?
    package let reps: Int?
    package let weight: Double?
    package let rir: Int?
    package let targetRevision: Date?

    package init(action: Action, snapshot: WorkoutSnapshot, reps: Int? = nil, weight: Double? = nil) {
        self.init(action: action, sessionID: snapshot.sessionID, liftID: snapshot.liftID,
                  expectedSet: snapshot.setNumber, reps: reps ?? snapshot.reps, weight: weight,
                  targetRevision: snapshot.targetRevision)
    }

    package init(action: Action, sessionID: UUID?, liftID: String?, expectedSet: Int?,
                 reps: Int?, weight: Double?, rir: Int? = nil, targetRevision: Date? = nil) {
        id = UUID()
        self.action = action
        created = .now
        self.sessionID = sessionID
        self.liftID = liftID
        self.expectedSet = expectedSet
        self.reps = reps
        self.weight = weight
        self.rir = rir
        self.targetRevision = targetRevision
    }
}

package struct WorkoutCommandResult: Codable, Sendable {
    package enum Outcome: String, Codable, Sendable {
        case started, saved, alreadyLogged, refreshNeeded, unavailable

        package var message: String {
            switch self {
            case .started: "Workout started"
            case .saved: "Set saved"
            case .alreadyLogged: "Set already logged"
            case .refreshNeeded: "Workout changed. Check the current set and try again."
            case .unavailable: "Couldn’t save. Check My Workout on your iPhone."
            }
        }

        package var symbol: String {
            switch self {
            case .started, .saved, .alreadyLogged: "checkmark.circle.fill"
            case .refreshNeeded: "arrow.clockwise"
            case .unavailable: "exclamationmark.circle"
            }
        }
    }

    package let commandID: UUID
    package let outcome: Outcome
    package let snapshot: WorkoutSnapshot?
    package let snapshotDate: Date

    package init(commandID: UUID, outcome: Outcome, snapshot: WorkoutSnapshot?, snapshotDate: Date = .now) {
        self.commandID = commandID
        self.outcome = outcome
        self.snapshot = snapshot
        self.snapshotDate = snapshotDate
    }
}
