import Foundation

struct WorkoutGuideRelevance {
    private let requested: Set<String>
    private let equipment: Set<String>
    private let modifiers: Set<String>
    private let movement: Set<String>

    private static let equipmentWords: Set<String> = [
        "barbell", "dumbbell", "cable", "kettlebell", "landmine", "machine", "smith", "band", "bodyweight", "rope"
    ]
    private static let variantWords: Set<String> = [
        "half", "kneeling", "standing", "seated", "lying", "prone", "supine", "single", "unilateral", "bilateral",
        "wide", "close", "neutral", "reverse", "underhand", "overhand", "incline", "decline", "flat",
        "straight", "front", "back", "supported"
    ]
    private static let genericMovementWords: Set<String> = [
        "arm", "leg", "press", "pull", "raise", "curl", "extension", "row", "fly", "hold", "stretch", "grip"
    ]

    init(_ exercise: String) {
        let terms = Self.words(exercise)
        requested = terms
        equipment = terms.intersection(Self.equipmentWords)
        modifiers = terms.intersection(Self.variantWords)
        movement = terms.subtracting(Self.variantWords).subtracting(Self.equipmentWords).subtracting(["grip", "arm"])
            .union(terms.intersection(["landmine"]))
    }

    func rank(_ title: String, maximum match: WorkoutVideoMatch) -> Int? {
        let terms = Self.words(title)
        guard !requested.isEmpty, !terms.isEmpty else { return nil }
        let foundEquipment = terms.intersection(Self.equipmentWords)
        let containsMovement = !movement.isEmpty && movement.isSubset(of: terms)
        let equipmentMatches = equipment.isSubset(of: foundEquipment)
        let conflicts = Self.hasPositionalConflict(requested: modifiers, title: terms)
        if requested.isSubset(of: terms), !conflicts { return 0 }
        guard match != .exact, containsMovement,
              !movement.subtracting(Self.genericMovementWords).isEmpty || movement.count > 1 else { return nil }
        if !conflicts, equipmentMatches,
           modifiers.isSubset(of: terms) || (match != .balanced && !modifiers.isEmpty) { return 1 }
        return match == .veryLow ? 2 : nil
    }

    private static func words(_ text: String) -> Set<String> {
        let synonyms: [String: String] = [
            "one": "single", "pulldowns": "pulldown", "pushdowns": "pushdown", "pulls": "pull",
            "curls": "curl", "raises": "raise", "squats": "squat", "rows": "row",
            "flyes": "fly", "flies": "fly", "dumbbells": "dumbbell", "kettlebells": "kettlebell"
        ]
        let value = text.lowercased().replacingOccurrences(of: #"\bpull[ -]+down\b"#, with: "pulldown", options: .regularExpression)
        return Set(value.split { !$0.isLetter && !$0.isNumber }.map {
            let word = String($0)
            return synonyms[word] ?? word
        })
    }

    private static func hasPositionalConflict(requested: Set<String>, title: Set<String>) -> Bool {
        let groups: [Set<String>] = [
            ["kneeling", "standing", "seated", "lying", "prone", "supine"],
            ["wide", "close", "neutral", "underhand", "overhand"],
            ["incline", "decline", "flat"],
            ["single", "unilateral", "bilateral"]
        ]
        return groups.contains { group in
            let required = requested.intersection(group)
            let present = title.intersection(group)
            return !required.isEmpty && !present.isEmpty && required.isDisjoint(with: present)
        }
    }
}
