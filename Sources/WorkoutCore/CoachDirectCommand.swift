import Foundation

/// Only literal, completely parsed entries are committed without a model or a confirmation card.
package enum CoachDirectCommand {
    package struct Workflow {
        package let writes: [CoachAction]
        package let navigation: CoachAction?

        package func returnToTrainingPrompt(in log: TrainingLog, now: Date = .now, calendar: Calendar = .current) -> CoachAction? {
            guard writes.count == 1, writes.first?.kind == .startWorkout,
                  log.hasLongGap(on: now, calendar: calendar) else { return nil }
            return CoachAction(kind: .openScreen, startAfterGap: true, screen: .returnToTraining)
        }

        package func applying(to log: TrainingLog, now: Date = .now, calendar: Calendar = .current) throws -> (TrainingLog, [String]) {
            var draft = log
            var results: [String] = []
            for action in writes {
                let (updated, result) = try action.applying(to: draft, now: now, calendar: calendar)
                draft = updated
                results.append(result)
            }
            return (draft, results)
        }
    }

    package static func workflow(_ text: String, today: Date = .now, calendar: Calendar = .current) -> Workflow? {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, input.count <= 500, !input.contains("\u{1F}") else { return nil }
        let separator = #"(?i)(?:,?\s+(?:and\s+)?then\s+|,?\s+and\s+(?=(?:open|go to|switch to|take me to)\s))"#
        let parts = input.replacingOccurrences(of: separator, with: "\u{1F}", options: .regularExpression)
            .components(separatedBy: "\u{1F}")
        guard (1...6).contains(parts.count) else { return nil }
        var writes: [CoachAction] = []
        var navigation: CoachAction?
        for (index, part) in parts.enumerated() {
            if index == parts.count - 1, let route = CoachNavigation.command(part, today: today, calendar: calendar) {
                navigation = route
            } else if let actions = workout(part) {
                writes.append(contentsOf: actions)
            } else if let action = entry(part, today: today, calendar: calendar) ?? schedule(part, today: today, calendar: calendar) {
                writes.append(action)
            } else { return nil }
        }
        guard writes.count <= 30 else { return nil }
        if parts.count == 1, writes.first?.kind == .startWorkout {
            navigation = CoachAction(kind: .openScreen, screen: .workout)
        }
        if navigation?.screen == .workout, navigation?.exercise == nil {
            navigation?.exercise = writes.last(where: { $0.kind == .logSet })?.exercise
        }
        if navigation?.screen == .nutrition, navigation?.day == nil {
            let days = Set(writes.filter { $0.kind == .logNutrition }.map { $0.day ?? DayKey.string(from: today, calendar: calendar) })
            if days.count == 1 { navigation?.day = days.first }
        }
        return Workflow(writes: writes, navigation: navigation)
    }

    private static func schedule(_ input: String, today: Date, calendar: Calendar) -> CoachAction? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!")))
        let schedulePattern = #"(?i)^(?:please\s+)?schedule\s+(.+?)\s+for\s+(today|tomorrow|[0-9]{4}-[0-9]{2}-[0-9]{2})$"#
        if let regex = try? NSRegularExpression(pattern: schedulePattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let nameRange = Range(match.range(at: 1), in: text), let dateRange = Range(match.range(at: 2), in: text) {
            let name = String(text[nameRange])
            let token = String(text[dateRange]).lowercased()
            guard let date = CoachNavigation.relativeDay(token, today: today, calendar: calendar) else { return nil }
            return scheduleAction(name: name, day: date)
        }
        let changePattern = #"(?i)^(?:please\s+)?(?:change|set)\s+(?:the\s+)?(today|tomorrow|[0-9]{4}-[0-9]{2}-[0-9]{2})(?:['’]?s)?\s+workout\s+to\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: changePattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let dateRange = Range(match.range(at: 1), in: text), let nameRange = Range(match.range(at: 2), in: text) else { return nil }
        let token = String(text[dateRange]).lowercased()
        guard let date = CoachNavigation.relativeDay(token, today: today, calendar: calendar) else { return nil }
        return scheduleAction(name: String(text[nameRange]), day: date)
    }

    private static func scheduleAction(name input: String, day: String) -> CoachAction {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.lowercased().hasPrefix("step "), let position = Int(name.dropFirst(5)) {
            return CoachAction(kind: .changeWorkout, day: day, position: position)
        }
        return CoachAction(kind: .changeWorkout, step: name, day: day)
    }

    private static func workout(_ input: String) -> [CoachAction]? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!")))
        let start = #"(?i)^(?:please\s+)?start\s+(?:(?:my|the|today['’]s)\s+)?workout$"#
        if text.range(of: start, options: .regularExpression) != nil { return [CoachAction(kind: .startWorkout)] }
        let savedSet = #"(?i)^(?:please\s+)?log\s+(?:the\s+)?next\s+set\s+for\s+(.+?)\s+using\s+(?:logger\s+)?defaults$"#
        if let regex = try? NSRegularExpression(pattern: savedSet),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let exercise = Range(match.range(at: 1), in: text) {
            return [CoachAction(kind: .logSet, exercise: String(text[exercise]), useSetDefaults: true)]
        }
        let pattern = #"(?i)^(?:please\s+)?(?:log|record)\s+(?:(\d+)\s+(?:working\s+)?sets?\s+of\s+)?(\d+)\s+(?:(warm[- ]?up)\s+)?reps?\s+(?:of|for)\s+(.+?)\s+(?:at\s+([0-9]+(?:\.[0-9]+)?)\s*kg|(?:at\s+)?(bodyweight))(?:\s+with\s+([0-3])\s*RIR)?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func capture(_ index: Int) -> String? {
            Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
        let count: Int
        if let countText = capture(1) {
            guard let requested = Int(countText) else { return nil }
            count = requested
        } else { count = 1 }
        guard (1...30).contains(count), let reps = capture(2).flatMap(Int.init), let exercise = capture(4) else { return nil }
        let weight = capture(5).flatMap(Double.init)
        let rir = capture(7).flatMap(Int.init)
        let warmup = capture(3) != nil
        guard (weight?.isFinite == true || capture(6) != nil), !warmup || rir == nil else { return nil }
        let action = CoachAction(kind: .logSet, exercise: exercise, reps: reps, weightKg: weight, warmup: warmup)
        return Array(repeating: action, count: count)
    }

    package static func entry(_ text: String, today: Date = .now, calendar: Calendar = .current) -> CoachAction? {
        var input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let lead = input.range(of: #"(?i)^(?:please\s+)?(?:log|record|save|add)\s+"#, options: .regularExpression),
              input.count <= 220 else { return nil }
        input.removeSubrange(lead)
        var day: String?
        if let suffix = input.range(of: #"(?i)\s+(?:for|on)\s+(today|yesterday|[0-9]{4}-[0-9]{2}-[0-9]{2})[.!]?$"#, options: .regularExpression) {
            let value = (input[suffix].trimmingCharacters(in: CharacterSet(charactersIn: ".! "))
                .split(separator: " ").last ?? "").lowercased()
            if value == "today" { day = DayKey.string(from: today, calendar: calendar) }
            else if value == "yesterday" {
                day = calendar.date(byAdding: .day, value: -1, to: today).map { DayKey.string(from: $0, calendar: calendar) }
            } else {
                guard DayKey.date(from: value, calendar: calendar) != nil else { return nil }
                day = value
            }
            input.removeSubrange(suffix)
        }
        input = input.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!")))
        var label: String?
        if let colon = input.firstIndex(of: ":") {
            let name = input[..<colon].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= 40 else { return nil }
            label = name
            input = String(input[input.index(after: colon)...])
        }
        var action = CoachAction(kind: .logNutrition, day: day, label: label)
        let parts = input.split(separator: ",", omittingEmptySubsequences: false)
        guard (1...4).contains(parts.count) else { return nil }

        // Decimal points are supported here. Other wording and locale formats can use the regular tool flow.
        let scalar = #"^([0-9]+(?:\.[0-9]+)?)\s*(kcal|calories|g\s*protein|g\s*carbs|g\s*fat)$"#
        var seen = Set<String>()
        for part in parts {
            let item = part.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard item.range(of: scalar, options: .regularExpression) != nil else { return label == nil ? bodyEntries(parts, day: day) : nil }
            let digits = item.prefix { $0.isNumber || $0 == "." }
            guard let amount = Double(digits), amount.isFinite else { return nil }
            let type = item.dropFirst(digits.count).filter { !$0.isWhitespace }
            let key = type == "calories" ? "kcal" : type
            guard seen.insert(key).inserted else { return nil }
            switch key {
            case "kcal": action.kcal = amount
            case "gprotein": action.proteinG = amount
            case "gcarbs": action.carbsG = amount
            case "gfat": action.fatG = amount
            default: return nil
            }
        }
        return action
    }

    private static func bodyEntries(_ parts: [Substring], day: String?) -> CoachAction? {
        var action = CoachAction(kind: .saveMeasurements, day: day)
        for part in parts {
            guard let measurement = bodyEntry(part.trimmingCharacters(in: .whitespacesAndNewlines), day: day) else { return nil }
            if let weight = measurement.weightKg {
                guard action.weightKg == nil else { return nil }
                action.weightKg = weight
            }
            if let height = measurement.heightCm {
                guard action.heightCm == nil else { return nil }
                action.heightCm = height
            }
            if let waist = measurement.waistCm {
                guard action.waistCm == nil else { return nil }
                action.waistCm = waist
            }
            if let fat = measurement.bodyFatPercent {
                guard action.bodyFatPercent == nil else { return nil }
                action.bodyFatPercent = fat
            }
        }
        return action
    }

    private static func bodyEntry(_ input: String, day: String?) -> CoachAction? {
        let pattern = #"^(?:my\s+)?(weight|height|waist|body fat)\s+(?:(?:as|at)\s+)?([0-9]+(?:\.[0-9]+)?)\s*(kg|cm|%)$"#
        let text = input.lowercased()
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let kindRange = Range(match.range(at: 1), in: text), let numberRange = Range(match.range(at: 2), in: text),
              let unitRange = Range(match.range(at: 3), in: text), let amount = Double(text[numberRange]) else { return nil }
        var action = CoachAction(kind: .saveMeasurements, day: day)
        switch (text[kindRange], text[unitRange]) {
        case ("weight", "kg"): action.weightKg = amount
        case ("height", "cm"): action.heightCm = amount
        case ("waist", "cm"): action.waistCm = amount
        case ("body fat", "%"): action.bodyFatPercent = amount
        default: return nil
        }
        return action
    }
}
