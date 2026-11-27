import Foundation

extension CoachAction {
    package func equipmentProfile(in log: TrainingLog, editing: Bool = false) throws -> EquipmentProfile {
        let selector = editing ? label : name
        let matches = log.equipmentProfiles.filter { profile in
            if let entryID { return profile.id == entryID }
            return selector.map { Exercise.key($0) == Exercise.key(profile.name) || UUID(uuidString: $0) == profile.id } ?? false
        }
        guard matches.count == 1, let result = matches.first else {
            throw FileFormatError.message("Choose an existing equipment profile by its exact name or ID.")
        }
        if entryID != nil, let selector, Exercise.key(selector) != Exercise.key(result.name), UUID(uuidString: selector) != result.id {
            throw FileFormatError.message("The equipment profile name and ID refer to different locations.")
        }
        return result
    }

    package func supersetExercise(in log: TrainingLog) throws -> Exercise {
        guard let entry = log.active, exercise != nil else { throw FileFormatError.message("Start a workout and choose an exercise.") }
        return entry.session.exercises[try selectedLift(in: entry.session)]
    }

    package func validateSupersetDraft(in log: TrainingLog) throws {
        let mutation = CoachAction(kind: .setSuperset, partner: partner, exercise: exercise,
                                   permanent: permanent, enabled: enabled)
        _ = try mutation.applying(to: log)
    }

    func applyingEquipmentTool(to original: TrainingLog, now: Date) throws -> (TrainingLog, String)? {
        var log = original
        switch kind {
        case .saveEquipmentProfile:
            var profile: EquipmentProfile
            if entryID != nil || label != nil {
                profile = try equipmentProfile(in: log, editing: true)
                guard name != nil || equipment != nil else { throw FileFormatError.message("Supply a name or equipment change.") }
                if let name { profile.name = name.trimmingCharacters(in: .whitespacesAndNewlines) }
                if let equipment { profile.equipment = equipment }
            } else {
                guard let name, let equipment else { throw FileFormatError.message("Supply a location name and its equipment.") }
                profile = EquipmentProfile(name: name.trimmingCharacters(in: .whitespacesAndNewlines), equipment: equipment)
            }
            try log.saveEquipmentProfile(profile)
            return (log, "Saved equipment profile \(profile.name).")
        case .selectEquipmentProfile:
            if enabled == false {
                guard entryID == nil && name == nil else { throw FileFormatError.message("Omit the location when selecting All equipment.") }
                try log.selectEquipmentProfile(nil)
                return (log, "Selected All equipment.")
            }
            let profile = try equipmentProfile(in: log)
            try log.selectEquipmentProfile(profile.id)
            return (log, "Selected \(profile.name). Your program is unchanged.")
        case .deleteEquipmentProfile:
            let profile = try equipmentProfile(in: log)
            log.removeEquipmentProfile(profile.id)
            return (log, "Deleted equipment profile \(profile.name). Workouts and programs were retained.")
        case .setSuperset:
            let lift = try supersetExercise(in: log)
            if enabled == false {
                guard partner == nil else { throw FileFormatError.message("Omit the partner when unpairing exercises.") }
                try log.setSuperset(exerciseID: lift.id, partnerID: nil, permanently: permanent == true)
                return (log, "Removed the superset for \(lift.name).")
            }
            guard let partner else { throw FileFormatError.message("Choose a partner, or set enabled false to unpair.") }
            var selection = self
            selection.exercise = partner
            let paired = try selection.supersetExercise(in: log)
            try log.setSuperset(exerciseID: lift.id, partnerID: paired.id, permanently: permanent == true)
            return (log, "Paired \(lift.name) with \(paired.name)\(permanent == true ? " for this and future workouts" : " for this session").")
        default: return nil
        }
    }
}

package enum CoachEquipmentTools {
    package static func read(_ action: CoachAction, log: TrainingLog) throws -> String {
        let privacy = log.coachPrivacy ?? CoachPrivacy()
        guard privacy.program && privacy.workouts else { throw FileFormatError.message("Enable Program and Workout sharing to inspect session equipment.") }
        guard let entry = log.active else { throw FileFormatError.message("Start a workout to inspect its equipment.") }
        let profile = action.enabled == false ? nil : log.selectedEquipmentProfile
        func row(_ lift: Exercise) -> ContextValue {
            .object(["name": .string(lift.name), "exerciseID": .string(lift.exerciseID.uuidString),
                     "placementID": .string(lift.id), "requiredEquipment": ExerciseEquipment.required(for: lift).map { .string($0.rawValue) } ?? .null,
                     "compatibility": .string(ExerciseEquipment.compatibility(lift, profile: profile).rawValue),
                     "hasLoggedSets": .bool(!entry.visibleSets(for: lift).isEmpty),
                     "supersetID": lift.supersetID.map { .string($0.uuidString) } ?? .null,
                     "partnerPlacementID": entry.supersetPartner(for: lift).map { .string($0.id) } ?? .null])
        }
        var response: [String: ContextValue] = ["workoutID": .string(entry.id.uuidString),
            "profile": CoachAppState.value(profile), "note": .string("Unknown equipment needs review. Muscle matching does not guarantee equivalent biomechanics.")]
        if action.kind == .getSessionEquipment {
            response["exercises"] = .array(entry.session.exercises.map(row))
        } else {
            let lift = try action.supersetExercise(in: log)
            let position = action.position ?? 1
            guard position >= 1 && position <= 1_000_000 else { throw FileFormatError.message("Use a page position of 1 or greater.") }
            let alternatives = ExerciseEquipment.alternatives(for: lift, in: log.availableExercises, profile: profile, search: action.label ?? "")
            response["source"] = row(lift)
            response["total"] = .number(Double(alternatives.count))
            response["nextPosition"] = position - 1 + 30 < alternatives.count ? .number(Double(position + 30)) : .null
            response["alternatives"] = .array(alternatives.dropFirst(position - 1).prefix(30).map { candidate in
                .object(["exerciseID": .string(candidate.exerciseID.uuidString), "name": .string(candidate.name),
                         "muscles": CoachAppState.value(ExerciseCatalog.muscles(for: candidate)),
                         "requiredEquipment": ExerciseEquipment.required(for: candidate).map { .string($0.rawValue) } ?? .null,
                         "canSwap": .bool(log.canSwap(lift.id, with: candidate))])
            })
        }
        return String(decoding: try JSONEncoder().encode(response), as: UTF8.self)
    }
}
