#if DEBUG
import Foundation

/// Synthetic QA data only. The compiler excludes this entire file from Release.
package enum QualityFixture: String, CaseIterable, Sendable {
    case fresh, typical, activeWorkout = "active-workout", threeYears = "three-years"
    case longNames = "long-names", failingNetwork = "failing-network"

    private static let freshProgram = Program.builtIn

    package struct Snapshot: Sendable {
        package var log: TrainingLog
        package var coach: CoachWorkspace
    }

    package func make(now: Date, calendar: Calendar) throws -> Snapshot {
        func id(_ name: String) -> UUID { Exercise.catalogID(for: "quality-fixture-" + name) }
        func record(_ name: String, at date: Date = now) -> Record {
            var record = Record(id: id(name)); record.touch(date); return record
        }
        let names = ["Barbell Bench Press", "Seated Cable Row", "Dumbbell Shoulder Press", "Back Squat", "Romanian Deadlift", "Plank"]
        let targets: [[Muscle]] = [[.chest, .triceps], [.back, .biceps], [.shoulders], [.quads, .glutes], [.hamstrings, .glutes], [.core]]
        let lifts = names.indices.map { index -> Exercise in
            let name = self == .longNames ? names[index] + " with a deliberately long descriptive movement name for layout testing \(index)" : names[index]
            var lift = Exercise(name, 3, 8, 12, compound: index < 5, muscles: targets[index])
            lift.record = record("placement-\(index)")
            lift.definitionID = id("exercise-\(index)")
            lift.recommendedReps = 12
            return lift
        }
        var session = TrainingSession(name: self == .longNames ? "A deliberately long full body workout title for testing navigation and accessible text sizes" : "Full Body", focus: "Strength", exercises: lifts)
        session.record = record("session")
        session.templateRecord = record("step")
        var program = Program(name: self == .longNames ? "A deliberately long training program name for testing narrow layouts" : "Fixture Strength", steps: [session])
        program.record = record("program")
        program.closedDays = []
        var log = TrainingLog(program: program)
        log.record = record("log")
        var state = ProgramState(); state.record = record("state")
        log.states = [program.id: state]
        if self == .fresh {
            var fresh = TrainingLog(program: Self.freshProgram)
            fresh.record = record("log")
            fresh.states = [fresh.program.id: state]
            try fresh.reconcileExerciseCatalog()
            normalizeCatalog(&fresh, date: now)
            return Snapshot(log: fresh, coach: CoachWorkspace())
        }
        let days = self == .threeYears ? 1095 : 28
        for offset in stride(from: days, through: 1, by: -2) {
            guard let start = calendar.date(byAdding: .day, value: -offset, to: now) else { throw FileFormatError.message("Could not create the synthetic QA calendar.") }
            var workout = WorkoutEntry(programID: program.id, step: 0, cycle: (days - offset) / 2, started: start, session: session)
            workout.record = record("workout-\(offset)", at: start)
            workout.completed = start.addingTimeInterval(3600)
            workout.energy = 4; workout.soreness = 2
            for (index, lift) in lifts.enumerated() {
                workout.sets[lift.id] = (0..<3).map { number in
                    var set = WorkingSet(reps: 10 + number, weight: index == 5 ? nil : 20 + Double(index * 5 + (offset % 4)), id: id("set-\(offset)-\(index)-\(number)"))
                    set.record.touch(start)
                    return set
                }
            }
            log.history.append(workout)
        }
        state.cycleCount = log.history.count
        state.lastCompletedDate = log.history.last?.completed
        state.firstTrainingDate = log.history.first?.completed
        state.gapAcknowledgedFor = state.lastCompletedDate
        log.states[program.id] = state
        try log.addNutrient(.init(id: "calcium", name: "Calcium", unit: "mg"))
        let foodDays = self == .threeYears ? 1095 : 7
        for offset in 0..<foodDays {
            guard let date = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
            var entry = NutritionEntry(id: id("meal-\(offset)"), date: date, label: self == .longNames ? "A long meal label that fits forty chars" : "Lunch", mode: .macros, directKcal: 620, protein: 40, carbs: 70, fat: 20, calendar: calendar)
            entry.createdAt = date; entry.nutrientAmounts = ["calcium": 120]
            log.saveNutrition(entry)
        }
        for offset in stride(from: days, through: 0, by: -7) {
            guard let date = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
            var metric = BodyMetric(date: date, kind: .weight, value: 75 + Double(offset % 5) / 10)
            metric.record = record("metric-\(offset)", at: date); log.metrics.append(metric)
        }
        log.dailyCalorieTarget = 2400
        var equipment = EquipmentProfile(name: "Home", equipment: [.dumbbells, .bands, .bodyweight])
        equipment.id = id("equipment")
        var settings = ProjectionSettings(); settings.equipmentProfiles = [equipment]
        log.settings = settings
        var provider = AIProvider(name: "Offline QA provider", kind: .openai)
        provider.id = id("provider"); provider.model = "qa-offline"; provider.isActive = true
        provider.cachedModels = [.init(id: "qa-offline", displayName: "Offline QA model", created: nil)]
        provider.modelsFetchedAt = now; provider.modelsFetchedAll = true
        log.aiProviders = [provider]
        var reference = CoachReference(title: "Synthetic training preference", text: "Use concise instructions for this local fixture.")
        reference.id = id("reference"); log.coachReferences = [reference]
        if self == .activeWorkout {
            var active = WorkoutEntry(programID: program.id, step: 0, cycle: log.history.count, started: now.addingTimeInterval(-300), session: session)
            active.record = record("active")
            var set = WorkingSet(reps: 10, weight: 40, id: id("active-set")); set.record.touch(now)
            active.sets[lifts[0].id] = [set]
            log.active = active
        }
        var coach = CoachWorkspace()
        var conversation = CoachConversation()
        conversation.id = id("conversation"); conversation.createdAt = now; conversation.updatedAt = now
        conversation.title = self == .longNames ? "A long saved conversation title for testing compact layouts" : "Training check-in"
        var user = CoachMessage(role: .user, text: "Review my last workout.")
        user.id = id("user-message"); user.createdAt = now
        var reply = CoachMessage(role: .assistant, text: self == .failingNetwork ? "You're offline. Your saved training data is available." : "Your synthetic workout is saved. You can review its sets or open nutrition.")
        reply.id = id("assistant-message"); reply.createdAt = now
        if self != .failingNetwork {
            reply.text += "\n\n```myworkout-tools\n{\"actions\":[{\"kind\":\"logNutrition\",\"label\":\"QA Lunch\",\"kcal\":620}]}\n```"
        }
        reply.isError = self == .failingNetwork
        if self != .failingNetwork {
            let proposal = ChangeProposal(version: 1, title: "Review a synthetic rep change", reason: "QA fixture only.", changes: [ProgramChange(op: "update_exercise", step: session.name, exercise: lifts[0].name, fields: ExerciseFields(repsMax: 15))])
            reply.proposalJSON = String(decoding: try WorkoutFiles.json(proposal), as: UTF8.self)
            reply.bindProposal(to: program); reply.proposalStatus = "pending"
        }
        conversation.messages = [user, reply]
        coach.conversations = [conversation]; coach.selectedID = conversation.id
        if self == .failingNetwork { coach.consentedProviders = [provider.id] }
        try log.reconcileExerciseCatalog()
        normalizeCatalog(&log, date: now)
        guard log.isValid else { throw FileFormatError.message("The synthetic QA fixture is invalid.") }
        return Snapshot(log: log, coach: coach)
    }

    private func normalizeCatalog(_ log: inout TrainingLog, date: Date) {
        for index in (log.exerciseDefinitions ?? []).indices { log.exerciseDefinitions?[index].record.touch(date) }
    }
}
#endif
