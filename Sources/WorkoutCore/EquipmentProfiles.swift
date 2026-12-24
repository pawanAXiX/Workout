import Foundation

/// Equipment locations are preferences; selecting one never rewrites a program or history.
package struct EquipmentProfile: Codable, Identifiable, Hashable, Sendable {
    package var id: UUID = UUID()
    package var name: String
    package var equipment: [TrainingEquipment]
    package var loadInventory: EquipmentLoadInventory?

    package init(name: String, equipment: [TrainingEquipment]) {
        self.name = name
        self.equipment = equipment
    }

    package var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 60
            && loadInventory?.isValid != false
            && !equipment.isEmpty && Set(equipment).count == equipment.count
    }
    package static var templates: [EquipmentProfile] {
        [EquipmentProfile(name: "My gym", equipment: TrainingEquipment.allCases),
         EquipmentProfile(name: "Home", equipment: [.dumbbells, .bands, .bodyweight]),
         EquipmentProfile(name: "Hotel", equipment: [.dumbbells, .machines, .bodyweight])]
    }
}

package enum EquipmentCompatibility: String, Sendable {
    case available, unavailable, unknown
}

package enum ExerciseEquipment {
    /// Known catalog conventions only. Unknown custom movements need the lifter's review.
    package static func required(for exercise: Exercise) -> TrainingEquipment? {
        required(forName: exercise.name)
    }

    package static func required(forName exerciseName: String) -> TrainingEquipment? {
        let name = Exercise.slug(exerciseName)
        if name.contains("cable") || name.contains("pulldown") || name.contains("pushdown") || name.contains("face-pull") { return .cables }
        if name.contains("dumbbell") || name.contains("arnold") { return .dumbbells }
        if name.contains("kettlebell") { return .kettlebells }
        if name.contains("band") { return .bands }
        if name.contains("machine") || name.contains("pec-deck") || name.contains("leg-press") || name.contains("hack-squat") || name.contains("leg-curl") || name.contains("leg-extension") { return .machines }
        if name.contains("barbell") || ["deadlift", "romanian-deadlift", "back-squat", "front-squat", "overhead-press", "close-grip-bench-press", "good-morning"].contains(name) { return .barbell }
        if ["push-up", "push-ups", "plank", "glute-bridge"].contains(name) { return .bodyweight }
        // Pull-ups, dips, hanging work and ab wheels require kit beyond just bodyweight.
        return nil
    }

    package static func libraryMetadata(name: String, muscles: [Muscle]) -> [String] {
        muscles.map(\.rawValue) + [required(forName: name)?.rawValue].compactMap { $0 }
    }

    package static func compatibility(_ exercise: Exercise, profile: EquipmentProfile?) -> EquipmentCompatibility {
        guard let profile else { return .available }
        guard let required = required(for: exercise) else { return .unknown }
        return profile.equipment.contains(required) ? .available : .unavailable
    }

    package static func alternatives(for exercise: Exercise, in library: [Exercise], profile: EquipmentProfile?, search: String = "") -> [Exercise] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let muscles = Set(ExerciseCatalog.muscles(for: exercise))
        var seen = Set<UUID>([exercise.exerciseID])
        return library.filter { candidate in
            guard seen.insert(candidate.exerciseID).inserted else { return false }
            if !query.isEmpty {
                guard candidate.name.localizedCaseInsensitiveContains(query)
                    || candidate.aliases.contains(where: { $0.localizedCaseInsensitiveContains(query) }) else { return false }
            } else if muscles.isDisjoint(with: ExerciseCatalog.muscles(for: candidate)) { return false }
            return profile == nil || compatibility(candidate, profile: profile) == .available
        }.sorted { left, right in
            func score(_ candidate: Exercise) -> Int {
                let overlap = muscles.intersection(ExerciseCatalog.muscles(for: candidate)).count
                let primary = ExerciseCatalog.muscles(for: candidate).first == ExerciseCatalog.muscles(for: exercise).first
                return overlap * 10 + (primary ? 8 : 0) + (candidate.category == exercise.category ? 4 : 0)
            }
            let lhs = score(left), rhs = score(right)
            return lhs == rhs ? left.name.localizedStandardCompare(right.name) == .orderedAscending : lhs > rhs
        }
    }
}

extension TrainingLog {
    var equipmentActionState: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(equipmentProfiles)) ?? Data()
        return data.base64EncodedString() + ":" + (settings?.selectedEquipmentProfileID?.uuidString ?? "all")
    }
    package var equipmentProfiles: [EquipmentProfile] { settings?.equipmentProfiles ?? [] }
    package var selectedEquipmentProfile: EquipmentProfile? {
        equipmentProfiles.first { $0.id == settings?.selectedEquipmentProfileID }
    }
    package mutating func saveEquipmentProfile(_ profile: EquipmentProfile) throws {
        guard profile.isValid,
              !equipmentProfiles.contains(where: { $0.id != profile.id && Exercise.key($0.name) == Exercise.key(profile.name) }),
              equipmentProfiles.contains(where: { $0.id == profile.id }) || equipmentProfiles.count < 12 else {
            throw FileFormatError.message("Use a unique name, choose equipment, and keep at most 12 locations.")
        }
        var preferences = settings ?? ProjectionSettings()
        var profiles = equipmentProfiles
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) { profiles[index] = profile }
        else { profiles.append(profile) }
        preferences.equipmentProfiles = profiles
        if equipmentProfiles.isEmpty { preferences.selectedEquipmentProfileID = profile.id }
        settings = preferences
    }
    package mutating func selectEquipmentProfile(_ id: UUID?) throws {
        guard id == nil || equipmentProfiles.contains(where: { $0.id == id }) else {
            throw FileFormatError.message("That equipment profile is no longer available.")
        }
        var preferences = settings ?? ProjectionSettings()
        preferences.selectedEquipmentProfileID = id
        settings = preferences
    }
    package mutating func removeEquipmentProfile(_ id: UUID) {
        var preferences = settings ?? ProjectionSettings()
        preferences.equipmentProfiles = equipmentProfiles.filter { $0.id != id }
        if preferences.selectedEquipmentProfileID == id { preferences.selectedEquipmentProfileID = nil }
        settings = preferences
    }
}
