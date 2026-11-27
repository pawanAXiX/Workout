import Foundation

extension TrainingLog {
    package func coachReference(id: UUID? = nil, title: String? = nil) throws -> CoachReference {
        let matches = (coachReferences ?? []).filter { item in
            if let id { return item.id == id }
            return title.map { item.title.caseInsensitiveCompare($0) == .orderedSame } ?? false
        }
        guard matches.count == 1, let reference = matches.first else {
            throw FileFormatError.message("Choose one reference note by title or ID.")
        }
        return reference
    }

    package mutating func saveCoachReference(_ note: CoachReference) throws {
        guard !note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, note.text.count <= 8000 else {
            throw FileFormatError.message("Enter a title and up to 8,000 characters of text.")
        }
        var notes = coachReferences ?? []
        if let index = notes.firstIndex(where: { $0.id == note.id }) { notes[index] = note }
        else { notes.append(note) }
        guard notes.filter(\.enabled).count <= 3 else { throw FileFormatError.message("Enable up to three notes.") }
        coachReferences = notes
    }
}

extension CoachAction {
    package func existingCoachProvider(in log: TrainingLog) throws -> AIProvider {
        if name == nil, entryID == nil, let active = log.activeProvider { return active }
        let matches = (log.aiProviders ?? []).filter { provider in
            if let entryID { return provider.id == entryID }
            return name.map { provider.name.caseInsensitiveCompare($0) == .orderedSame } ?? false
        }
        guard matches.count == 1, let provider = matches.first else {
            throw FileFormatError.message("Choose one configured AI provider by exact name or ID.")
        }
        return provider
    }

    func cachedCoachModels(in log: TrainingLog) throws -> String {
        let provider = try existingCoachProvider(in: log)
        let filter = label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let matching = (provider.cachedModels ?? []).filter { model in
            filter.isEmpty || model.id.localizedCaseInsensitiveContains(filter)
                || (model.displayName?.localizedCaseInsensitiveContains(filter) ?? false)
        }
        let result: [String: ContextValue] = [
            "provider": .string(provider.name),
            "providerID": .string(provider.id.uuidString),
            "currentModel": .string(provider.model),
            "hasCachedModels": .bool(provider.cachedModels != nil),
            "showAllModels": .bool(provider.modelsFetchedAll ?? false),
            "matchingCount": .number(Double(matching.count)),
            "models": .array(matching.prefix(60).map { model in
                .object(["id": .string(model.id), "displayName": .string(model.displayName ?? model.id)])
            })
        ]
        return String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
    }

    func applyCoachSettings(to log: inout TrainingLog) throws -> String {
        switch kind {
        case .configureCoachModel:
            guard model != nil || enabled != nil || label != nil else { throw FileFormatError.message("Choose a model or an activation setting.") }
            var provider = try existingCoachProvider(in: log)
            if let label {
                let title = label.trimmingCharacters(in:.whitespacesAndNewlines)
                guard !title.isEmpty, title.count <= 120 else { throw FileFormatError.message("Use a provider display name from 1 to 120 characters.") }
                provider.name = title
            }
            if let model {
                let value = model.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty, value.count <= 256, !value.contains(where: \.isWhitespace) else {
                    throw FileFormatError.message("Enter a valid model ID.")
                }
                provider.model = value
            }
            if let enabled { provider.isActive = enabled }
            guard log.saveProvider(provider) else { throw FileFormatError.message("Choose a model before activating this provider.") }
            return "Updated the model settings for \(provider.name)."
        case .setCoachSharing:
            guard [workoutSharing, programSharing, nutritionSharing, measurementSharing].contains(where: { $0 != nil }) else {
                throw FileFormatError.message("Choose at least one Coach sharing category.")
            }
            var privacy = log.coachPrivacy ?? CoachPrivacy()
            if let workoutSharing { privacy.workouts = workoutSharing }
            if let programSharing { privacy.program = programSharing }
            if let nutritionSharing { privacy.nutrition = nutritionSharing }
            if let measurementSharing { privacy.body = measurementSharing }
            log.coachPrivacy = privacy
            return "Updated Coach sharing preferences."
        case .saveCoachReference:
            var reference = if entryID != nil || label != nil {
                try log.coachReference(id: entryID, title: label)
            } else {
                CoachReference(title: "", text: "")
            }
            if let name { reference.title = name }
            if let note { reference.text = note }
            if let enabled { reference.enabled = enabled }
            try log.saveCoachReference(reference)
            return "Saved reference note “\(reference.title)”."
        case .deleteCoachReference:
            let reference = try log.coachReference(id: entryID, title: name)
            log.coachReferences?.removeAll { $0.id == reference.id }
            return "Deleted reference note “\(reference.title)”."
        default:
            throw FileFormatError.message("Choose a Coach settings action.")
        }
    }
}
