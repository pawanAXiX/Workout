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

    package init(headline: String, step: Int, totalSteps: Int, lastSession: Date?, streak: Int, canStart: Bool,
                 sessionID: UUID?, liftID: String?, exercise: String?, setNumber: Int?, sets: Int?,
                 reps: Int?, weight: Double?, restFrom: Date?, restUntil: Date?) {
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

    package init(action: Action, snapshot: WorkoutSnapshot, reps: Int? = nil, weight: Double? = nil,
                 rir: Int? = nil, requireExpectedSet: Bool = true) {
        id = UUID()
        self.action = action
        created = .now
        sessionID = snapshot.sessionID
        liftID = snapshot.liftID
        expectedSet = requireExpectedSet ? snapshot.setNumber : nil
        self.reps = reps ?? snapshot.reps
        self.weight = weight
        self.rir = rir
    }
}
