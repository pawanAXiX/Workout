import Foundation

package struct ExerciseDefinition: Codable, Identifiable, Sendable {
    package var record: Record
    package var name: String
    package var slug: String
    package var previousSlugs: Set<String> = []
    package var category: ExerciseCategory
    package var muscles: [Muscle]
    package var id: UUID { record.id }

    init(_ exercise: Exercise) {
        name = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines)
        slug = Exercise.slug(name)
        record = Record(id: exercise.definitionID ?? Exercise.catalogID(for: slug))
        category = exercise.category
        muscles = ExerciseCatalog.muscles(for: exercise)
    }
}

extension Exercise {
    package var exerciseID: UUID { definitionID ?? Self.catalogID(for: Self.slug(name)) }
    package var slug: String { Self.slug(name) }

    package func matchesIdentity(_ selector: String) -> Bool {
        id.caseInsensitiveCompare(selector) == .orderedSame
            || exerciseID.uuidString.caseInsensitiveCompare(selector) == .orderedSame
            || slug == Self.slug(selector)
    }

    package static func slug(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            .lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: "-")
    }

    // Version 8 UUID with a deterministic, non-security hash. Database uniqueness
    // and catalog validation reject any identity collision rather than merging it.
    static func catalogID(for slug: String) -> UUID {
        func hash(_ seed: UInt64) -> UInt64 {
            slug.utf8.reduce(seed) { ($0 ^ UInt64($1)) &* 1099511628211 }
        }
        let hex = Array(String(format: "%016llx%016llx", hash(14695981039346656037), hash(7809847782465536322)))
        var chars = hex
        chars[12] = "8"
        chars[16] = "a"
        let text = [String(chars[0..<8]), String(chars[8..<12]), String(chars[12..<16]),
                    String(chars[16..<20]), String(chars[20..<32])].joined(separator: "-")
        return UUID(uuidString: text)!
    }
}

extension TrainingLog {
    package func definition(id: UUID) -> ExerciseDefinition? {
        exerciseDefinitions?.first { $0.id == id }
    }

    package func definition(matching selector: String) -> ExerciseDefinition? {
        if let id = UUID(uuidString: selector) { return definition(id: id) }
        let slug = Exercise.slug(selector)
        let matches = (exerciseDefinitions ?? []).filter {
            $0.slug == slug || $0.previousSlugs.contains(slug)
        }
        return matches.count == 1 ? matches.first : nil
    }

    /// Intern all names into one catalog. Plan occurrences reference live catalog
    /// metadata. Completed sessions retain the metadata recorded at that time.
    package mutating func reconcileExerciseCatalog(previous: TrainingLog? = nil) throws {
        var catalog = exerciseDefinitions ?? []
        guard Set(catalog.map(\.id)).count == catalog.count,
              Set(catalog.map(\.slug)).count == catalog.count,
              catalog.allSatisfy({ !$0.slug.isEmpty && $0.slug == Exercise.slug($0.name) }) else {
            throw FileFormatError.message("The exercise catalog contains conflicting IDs or slugs.")
        }
        let initialCatalog = catalog
        // A copied program can retain placement strings. Resolve edits within
        // the parent program and step, or within the same live workout.
        var edits: [(Exercise, Exercise?)] = []
        for plan in programs {
            let oldPlan = previous?.programs.first { $0.id == plan.id }
            for step in plan.steps {
                let oldStep = oldPlan?.steps.first { $0.id == step.id }
                for lift in step.exercises {
                    edits.append((lift, oldStep?.exercises.first { $0.id == lift.id }))
                }
            }
        }
        if let active, let old = previous?.active, active.id == old.id {
            for lift in active.session.exercises {
                edits.append((lift, old.session.exercises.first { $0.id == lift.id }))
            }
        }
        for (lift, old) in edits {
            guard let old, let id = old.definitionID,
                  let index = catalog.firstIndex(where: { $0.id == id }),
                  let initial = initialCatalog.first(where: { $0.id == id }),
                  lift.definitionID == old.definitionID,
                  let previousDefinition = previous?.exerciseDefinitions?.first(where: { $0.id == id }),
                  initial.name == previousDefinition.name,
                  initial.category == previousDefinition.category,
                  initial.muscles == previousDefinition.muscles else { continue }
            if lift.name != old.name {
                let name = lift.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard catalog[index].name == initial.name || catalog[index].name == name else {
                    throw FileFormatError.message("This shared exercise has conflicting name edits. Use one name across its workout entries.")
                }
                let slug = Exercise.slug(name)
                guard !slug.isEmpty, !catalog.contains(where: { $0.id != id && ($0.slug == slug || $0.previousSlugs.contains(slug)) }) else {
                    throw FileFormatError.message("An exercise with that name already exists. Choose it from the exercise picker.")
                }
                catalog[index].previousSlugs.insert(catalog[index].slug)
                catalog[index].name = lift.name.trimmingCharacters(in: .whitespacesAndNewlines)
                catalog[index].slug = slug
                catalog[index].previousSlugs.remove(slug)
                catalog[index].record.touch()
            }
            if lift.category != old.category {
                guard catalog[index].category == initial.category || catalog[index].category == lift.category else {
                    throw FileFormatError.message("This shared exercise has conflicting category edits.")
                }
                catalog[index].category = lift.category
                catalog[index].record.touch()
            }
            if lift.muscles != old.muscles {
                guard catalog[index].muscles == initial.muscles || catalog[index].muscles == lift.muscles else {
                    throw FileFormatError.message("This shared exercise has conflicting muscle edits.")
                }
                catalog[index].muscles = lift.muscles
                catalog[index].record.touch()
            }
        }

        func intern(_ lift: inout Exercise, snapshot: Bool) throws {
            let slug = Exercise.slug(lift.name)
            guard !slug.isEmpty else { throw FileFormatError.message("Enter an exercise name containing letters or numbers.") }
            let byID = lift.definitionID.flatMap { id in
                catalog.firstIndex { $0.id == id }
            }
            let bySlug = catalog.firstIndex { $0.slug == slug || $0.previousSlugs.contains(slug) }
            let index: Int
            if let byID { index = byID }
            else if let bySlug { index = bySlug }
            else {
                let value = ExerciseDefinition(lift)
                guard !catalog.contains(where: { $0.id == value.id }) else {
                    throw FileFormatError.message("The exercise ID conflicts with an existing exercise.")
                }
                catalog.append(value)
                index = catalog.count - 1
            }
            lift.definitionID = catalog[index].id
            if !snapshot {
                lift.name = catalog[index].name
                lift.category = catalog[index].category
                lift.muscles = catalog[index].muscles
            }
        }

        for program in programs.indices {
            for step in programs[program].steps.indices {
                for lift in programs[program].steps[step].exercises.indices {
                    try intern(&programs[program].steps[step].exercises[lift], snapshot: false)
                }
            }
        }
        if var running = active {
            for lift in running.session.exercises.indices { try intern(&running.session.exercises[lift], snapshot: true) }
            active = running
        }
        if var parked = suspendedWorkouts {
            for entry in parked.indices {
                for lift in parked[entry].session.exercises.indices { try intern(&parked[entry].session.exercises[lift],snapshot:true) }
            }
            suspendedWorkouts = parked
        }
        for entry in history.indices {
            for lift in history[entry].session.exercises.indices { try intern(&history[entry].session.exercises[lift], snapshot: true) }
        }
        for source in ExerciseCatalog.exercises + TrainingPlan.alternatives + TrainingPlan.optionalCore {
            var lift = source
            try intern(&lift, snapshot: true)
        }
        var owners: [String: UUID] = [:]
        for definition in catalog {
            for slug in definition.previousSlugs.union([definition.slug]) {
                guard owners[slug] == nil || owners[slug] == definition.id else {
                    throw FileFormatError.message("An exercise name or previous name belongs to another exercise.")
                }
                owners[slug] = definition.id
            }
        }
        exerciseDefinitions = catalog.sorted { $0.slug < $1.slug }

        if let guides = workoutVideos {
            var updated: [String: WorkoutVideo] = [:]
            // Canonical entries take priority over old name keys.
            for (key, value) in guides where UUID(uuidString: key) != nil { updated[key] = value }
            for definition in catalog {
                if updated[definition.id.uuidString] == nil,
                   let guide = guides[Exercise.key(definition.name)]
                    ?? definition.previousSlugs.compactMap({ guides[Exercise.key($0)] }).first {
                    updated[definition.id.uuidString] = guide
                }
            }
            workoutVideos = updated.isEmpty ? nil : updated
        }
    }

    package var hasValidExerciseRelationships: Bool {
        guard let catalog = exerciseDefinitions else { return true }
        let ids = Set(catalog.map(\.id))
        let lifts = programs.flatMap(\.steps).flatMap(\.exercises) + history.flatMap { $0.session.exercises } + unfinishedWorkouts.flatMap { $0.session.exercises }
        var slugs: [String: UUID] = [:]
        for definition in catalog {
            for slug in definition.previousSlugs.union([definition.slug]) {
                guard slugs[slug] == nil || slugs[slug] == definition.id else { return false }
                slugs[slug] = definition.id
            }
        }
        return ids.count == catalog.count && Set(catalog.map(\.slug)).count == catalog.count
            && catalog.allSatisfy { !$0.slug.isEmpty && $0.slug == Exercise.slug($0.name) }
            && lifts.allSatisfy { $0.definitionID.map(ids.contains) == true }
            && (workoutVideos ?? [:]).keys.allSatisfy { UUID(uuidString: $0).map(ids.contains) == true }
    }
}
