import Foundation

package struct WorkoutRow: Equatable, Sendable {
    package let updatedAt: Date
    package let softDeleted: Bool
    package let payload: Data

    package init(updatedAt: Date, softDeleted: Bool, payload: Data) {
        self.updatedAt = updatedAt
        self.softDeleted = softDeleted
        self.payload = payload
    }
}

@MainActor
package protocol WorkoutDatabase {
    func read() throws -> [String: WorkoutRow]
    func write(_ changes: [String: WorkoutRow], removing: Set<String>) throws
}
