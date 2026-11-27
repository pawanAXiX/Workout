import Foundation

package struct CoachProgramStepDraft: Codable, Sendable {
    package let name: String
    package let focus: String?
    package let note: String?
    package let restStep: Bool?
    package let variant: Variant?
    package let exercises: [Lift]?

    package struct Lift: Codable, Sendable {
        package let name: String
        package let sets: Int
        package let low: Int
        package let high: Int
        package let category: ExerciseCategory
        package let recommendedReps: Int?
        package let restSeconds: Int?
        package let perLeg: Bool?
        package let muscles: [Muscle]
    }

    func session() throws -> TrainingSession {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let isRest = restStep == true
        let lifts = exercises ?? []
        guard !name.isEmpty, isRest ? lifts.isEmpty : (1...40).contains(lifts.count) else {
            throw FileFormatError.message("Give each cycle step a name and include exercises only on workout steps.")
        }
        var keys = Set<String>()
        let lineup = try lifts.map { lift -> Exercise in
            let title = lift.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = Exercise.key(title)
            var exercise = Exercise(title, lift.sets, lift.low, lift.high, compound: lift.category == .compound,
                                    perLeg: lift.perLeg ?? false, muscles: lift.muscles)
            exercise.recommendedReps = lift.recommendedReps
            if let rest = lift.restSeconds { exercise.restSeconds = rest }
            guard !key.isEmpty, key != "newexercise", keys.insert(key).inserted,
                  exercise.hasValidPrescription, !lift.muscles.isEmpty else {
                throw FileFormatError.message("Check the name, muscle groups, sets, reps, and rest for \(title) in \(name). Each lift must be unique within its workout.")
            }
            return exercise
        }
        var session = TrainingSession(id: 3, name: name, focus: focus ?? (isRest ? "Recovery" : ""),
                                      symbol: isRest ? "moon.zzz" : "dumbbell", exercises: lineup,
                                      note: note, isRest: isRest)
        if let variant, !isRest { session.variant = variant }
        return session
    }
}

extension CoachAction {
    static let newProgramDraftInstructions = """
    The latest user message explicitly asks for a new training program. Return one complete program
    as JSON using the supplied schema. Include every workout, ordered rest steps where appropriate,
    and each exercise's sets, rep range, category, rest, and muscle groups. Match stated frequency,
    goals, and equipment. If the user left details open, use reasonable defaults for a draft they can
    review. Do not emit advice, a text summary, a code fence, an app call, or an activation request.
    """

    package static func requestsStandaloneProgram(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = #"(?i)^(?:(?:please|can you|could you)\s+)*(?:build|create|design|draft|make|write)\s+(?:me\s+)?(?:a|an)\s+(?:[\w-]+\s+){0,9}(?:program|routine|plan)\b"#
        let combined = #"(?i)[.!?]\s+\S|\b(?:and then|then|and log|and add|and edit|and change|and save|and activate|and find|and search|and open|and show|and switch|and track|and set|and import|and export|and remove|and delete|and swap|and sync)\b"#
        guard let prefix = text.range(of: request, options: .regularExpression),
              text.range(of: combined, options: .regularExpression) == nil else { return false }
        let subject = String(text[prefix])
        let unrelated = #"(?i)\b(?:meal|diet|nutrition|food|software|computer|script|business|travel)\b"#
        guard subject.range(of: unrelated, options: .regularExpression) == nil else { return false }
        let workout = #"(?i)\b(?:workout|training|gym|fitness|strength|hypertrophy|powerlifting|lifting|full.body|upper.lower|push.pull|ppl|program|routine)\b"#
        return subject.range(of: workout, options: .regularExpression) != nil
    }

    static func programDraftReply(_ output: String) throws -> CoachMessage {
        let data = Data(output.utf8)
        guard data.count <= 131_072,
              var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              object["activateProgram"] == nil else {
            throw FileFormatError.message("Gemini didn’t return a complete program draft. Try again.")
        }
        object["kind"] = CoachActionKind.createProgram.rawValue
        guard let action = LocalCoachTools.decode(object) else {
            throw FileFormatError.message("Gemini’s draft is missing a required program or exercise field. Try again.")
        }
        let draft = try action.makeProgramDraft()
        let workouts = draft.steps.filter { !$0.isRest }.count
        let rest = draft.steps.count - workouts
        var message = CoachMessage(role: .assistant, text: "I drafted \(draft.name). Review all \(workouts + rest) cycle steps before saving.")
        message.carriedActions = [action]
        message.generatedFollowUps = ["Adjust the exercise selection", "Change the workout frequency"]
        return message
    }

    package func makeProgramDraft() throws -> Program {
        guard let programSteps, (1...60).contains(programSteps.count), let name,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw FileFormatError.message("Give the program a name and include its complete training cycle.")
        }
        let sessions = try programSteps.map { try $0.session() }
        let names = sessions.filter { !$0.isRest }.map { Exercise.key($0.name) }
        guard names.allSatisfy({ !$0.isEmpty }), Set(names).count == names.count else {
            throw FileFormatError.message("Use a distinct name for each workout in the cycle.")
        }
        var draft = Program(name: name.trimmingCharacters(in: .whitespacesAndNewlines), steps: sessions)
        if let closedDays { draft.closedDays = Set(closedDays) }
        if let skipRestAfterClosedDay { draft.skipRestAfterClosedDay = skipRestAfterClosedDay }
        if let deloadEveryWeeks { draft.deloadEveryWeeks = deloadEveryWeeks }
        guard draft.isValid else {
            throw FileFormatError.message("Include a workout, leave at least one gym day open, and use a deload interval of 6–8 weeks.")
        }
        return draft
    }
}
