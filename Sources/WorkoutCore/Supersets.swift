import Foundation

extension WorkoutEntry {
    /// Shared by the phone, Coach, Watch and widgets, including after resume.
    package var recommendedNextExercise: Exercise? {
        guard let first = session.exercises.first(where: { workingSets(for: $0).count < $0.sets }) else { return nil }
        if let partner = supersetPartner(for: first), workingSets(for: partner).count < partner.sets,
           workingSets(for: partner).count < workingSets(for: first).count { return partner }
        return first
    }

    package func supersetPartner(for exercise: Exercise) -> Exercise? {
        guard let group = exercise.supersetID else { return nil }
        return session.exercises.first { $0.id != exercise.id && $0.supersetID == group }
    }
    /// Switch after each working set; a warm-up stays on its current movement.
    package func nextSupersetExercise(after exercise: Exercise) -> Exercise? {
        guard let partner = supersetPartner(for: exercise),
              workingSets(for: partner).count < partner.sets else { return nil }
        return partner
    }
    package func isSupersetRoundIncomplete(after exercise: Exercise) -> Bool {
        guard let partner = supersetPartner(for: exercise) else { return false }
        return workingSets(for: partner).count < min(workingSets(for: exercise).count, partner.sets)
    }
}

extension TrainingLog {
    /// Pair two untouched placements. Logged sets and completed snapshots cannot be regrouped.
    package mutating func setSuperset(exerciseID: String, partnerID: String?, permanently: Bool) throws {
        guard var entry = active, entry.session.exercises.contains(where: { $0.id == exerciseID }),
              partnerID != exerciseID,
              partnerID == nil || entry.session.exercises.contains(where: { $0.id == partnerID }) else {
            throw FileFormatError.message("Choose two different exercises in the active session.")
        }
        let selected = entry.session.exercises.filter { $0.id == exerciseID || $0.id == partnerID }
        let oldGroups = Set(selected.compactMap(\.supersetID))
        let affected = entry.session.exercises.filter { $0.id == exerciseID || $0.id == partnerID || $0.supersetID.map(oldGroups.contains) == true }
        guard affected.allSatisfy({ entry.visibleSets(for: $0).isEmpty }) else {
            throw FileFormatError.message("Choose exercises without logged sets to change a superset.")
        }
        let group = partnerID == nil ? nil : UUID()
        let affectedIDs = Set(affected.map(\.id))
        func update(_ session: inout TrainingSession) {
            for index in session.exercises.indices where affectedIDs.contains(session.exercises[index].id) {
                let id = session.exercises[index].id
                session.exercises[index].supersetID = (id == exerciseID || id == partnerID) ? group : nil
                session.exercises[index].record.touch()
            }
        }
        if permanently {
            var plan = program
            guard let step = plan.steps.firstIndex(where: { $0.id == entry.session.id }),
                  selected.allSatisfy({ lift in plan.steps[step].exercises.contains { $0.id == lift.id } }) else {
                throw FileFormatError.message("Session-only exercises can only be paired for this workout.")
            }
            update(&plan.steps[step])
            saveProgram(plan)
        }
        update(&entry.session)
        entry.record.touch()
        active = entry
    }
}
