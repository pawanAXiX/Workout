import Foundation

package struct WorkingSet: Codable, Identifiable, Sendable {
    package var record: Record
    package let reps: Int
    package let weight: Double?
    package let rir: Int?
    package var recommendedReps: Int?
    package let isWarmup: Bool
    package let goodForm: Bool
    package var id: UUID { record.id }

    package init(reps: Int, weight: Double?, rir: Int? = nil, isWarmup: Bool = false,
                 goodForm: Bool = true, id: UUID = UUID()) {
        record = Record(id: id)
        self.reps = reps
        self.weight = weight
        self.rir = rir
        self.isWarmup = isWarmup
        self.goodForm = goodForm
    }

    package var isValid: Bool {
        (0...999).contains(reps) && (weight.map { $0.isFinite && (0...10_000).contains($0) } ?? true)
            && (rir.map { (0...3).contains($0) } ?? true)
            && (recommendedReps.map { (1...999).contains($0) } ?? true)
    }

    // A target snapshot marks an automatic rep gap. Only user ratings qualify.
    package var reportedRIR: Int? { isWarmup || recommendedReps != nil ? nil : rir }

    package var estimatedMax: Double? {
        guard !isWarmup, goodForm, let weight, weight > 0 else { return nil }
        return reps == 1 ? weight : weight * (1 + Double(reps) / 30)
    }
}

package struct WorkoutEntry: Identifiable, Codable, Sendable {
    package var record = Record()
    package let programID: UUID
    package let step: Int
    package let cycle: Int
    package var started: Date
    package var completed: Date?
    package var session: TrainingSession
    package var isDeload: Bool
    package var sets: [String: [WorkingSet]] = [:]
    package var energy: Int?
    package var soreness: Int?
    package var note: String?

    package var id: UUID { record.id }
    package var setCount: Int { sets.values.reduce(0) { $0 + $1.filter { !$0.isWarmup && !$0.record.isDeleted }.count } }
    package var requiredSetsLogged: Int {
        session.exercises.filter { $0.isOptional != true }.reduce(0) { $0 + workingSets(for: $1).count }
    }

    package var volume: Double {
        session.exercises.reduce(0) { total, exercise in
            total + workingSets(for: exercise).reduce(0) { $0 + ($1.weight ?? 0) * Double($1.reps) * (exercise.perLeg ? 2 : 1) }
        }
    }

    package init(programID: UUID, step: Int, cycle: Int, started: Date, session: TrainingSession, isDeload: Bool = false) {
        self.programID = programID
        self.step = step
        self.cycle = cycle
        self.started = started
        self.session = session
        self.isDeload = isDeload
    }

    package func visibleSets(for exercise: Exercise) -> [WorkingSet] {
        sets[exercise.id, default: []].filter { !$0.record.isDeleted }
    }

    package func workingSets(for exercise: Exercise) -> [WorkingSet] {
        visibleSets(for: exercise).filter { !$0.isWarmup }
    }
}

package struct ProgramState: Codable, Sendable {
    package var record = Record()
    package var savedDayOverrides: [DayPlanOverride]?
    package var suspendedRestDeadline: Date?
    package var pointer = 0
    package var cycleCount = 0
    package var restartedCycles = 0
    package var cycleIndex: Int { cycleCount + restartedCycles }
    package var lastCompletedDate: Date?
    package var lastDeloadDate: Date?
    package var firstTrainingDate: Date?
    package var deloadUntil: Date?
    package var remindDeloadAfter: Date?
    package var pausedDays = 0
    package var extraRestDays: [Date] = []
    package var restReadyOn: Date?
    package var gapAcknowledgedFor: Date?

    package init() { record.updatedAt = .distantPast }
}

package enum BodyMetricKind: String, Codable, CaseIterable, Sendable {
    case weight = "Weight", height = "Height", waist = "Waist", bodyFat = "Body fat"

    package var unit: String {
        switch self {
        case .weight: "kg"
        case .height, .waist: "cm"
        case .bodyFat: "%"
        }
    }

    package func parse(_ input: String, locale: Locale = .current, permitted: ClosedRange<Double>? = nil) -> Double? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let separator = locale.decimalSeparator
        var normalized = ""
        var didUseDecimal = false
        for character in text {
            let symbol = String(character)
            if symbol == "." || symbol == "," || symbol == "٫" || symbol == separator {
                guard !didUseDecimal else { return nil }
                didUseDecimal = true
                normalized.append(".")
            } else {
                guard let digit = character.wholeNumberValue, (0...9).contains(digit) else { return nil }
                normalized.append(String(digit))
            }
        }
        guard let amount = Double(normalized), (permitted ?? range).contains(amount) else { return nil }
        return amount
    }

    package var range: ClosedRange<Double> {
        switch self {
        case .weight: 1...1000
        case .height: 30...300
        case .waist: 1...600
        case .bodyFat: 0.1...100
        }
    }
}

package struct BodyMetric: Identifiable, Codable, Sendable {
    package var record = Record()
    package let date: Date
    package let kind: BodyMetricKind
    package let value: Double
    package var id: UUID { record.id }

    package init(date: Date, kind: BodyMetricKind, value: Double) {
        self.date = date
        self.kind = kind
        self.value = value
    }
}

package enum ProjectedDay: Equatable, Sendable {
    case closed, extraRest, step(Int)
}

package struct DayProjection: Identifiable, Sendable {
    package let date: Date
    package let kind: ProjectedDay
    package var isOverridden = false
    package var id: Date { date }
}

package struct TrainingLog: Codable, Sendable {
    package var exerciseDefinitions: [ExerciseDefinition]?
    package var workoutVideos: [String: WorkoutVideo]?
    package var dayPlanOverrides: [DayPlanOverride]?
    package var nutrientDefinitions: [NutrientDefinition]?
    package var nutritionEntries: [NutritionEntry]?
    package var dailyCalorieTarget: Int?
    package var aiProviders: [AIProvider]?
    package var coachPrivacy: CoachPrivacy?
    package var coachReferences: [CoachReference]?
    package var settings: ProjectionSettings?
    package var formatVersion = 2
    package var record = Record()
    package var programs: [Program]
    package var states: [UUID: ProgramState]
    package var selectedProgramID: UUID
    package var history: [WorkoutEntry] = []
    package var active: WorkoutEntry?
    package var suspendedWorkouts: [WorkoutEntry]?
    package var restDeadline: Date?
    package var metrics: [BodyMetric] = []
    package var notificationEnabled = false
    package var healthEnabled = false
    package var healthSynced: Set<UUID> = []

    package init(program: Program = .builtIn) {
        programs = [program]
        states = [program.id: ProgramState()]
        selectedProgramID = program.id
    }

    package var program: Program { programs.first { $0.id == selectedProgramID && !$0.record.isDeleted } ?? programs[0] }
    package var state: ProgramState { states[program.id] ?? ProgramState() }
    package var nextStep: Int { state.pointer }
    package var visibleHistory: [WorkoutEntry] { history.filter { !$0.record.isDeleted } }

    package func isClosed(on date: Date, calendar: Calendar = .current) -> Bool {
        program.closedDays.contains(calendar.component(.weekday, from: date))
    }

    package func isPaused(on date: Date, calendar: Calendar = .current) -> Bool {
        state.extraRestDays.contains { calendar.isDate($0, inSameDayAs: date) }
    }

    package func entry(on date: Date, calendar: Calendar = .current) -> WorkoutEntry? {
        visibleHistory.last { $0.programID == program.id && calendar.isDate($0.started, inSameDayAs: date) }
    }

    package mutating func reconcile(on date: Date, calendar: Calendar = .current) {
        applyNutritionDefaults(on:date,calendar:calendar)
        reconcileCycle(on:date,calendar:calendar)
    }

    private mutating func reconcileCycle(on date:Date,calendar:Calendar) {
        guard active == nil else { return }
        reconcileRestOverrides(on: date, calendar: calendar)
        reconcileNaturalRest(on: date, calendar: calendar)
    }

    package mutating func reconcileNaturalRest(on date: Date, calendar: Calendar) {
        guard active == nil else { return }
        let current = program
        let today = calendar.startOfDay(for: date)
        var progress = state
        let original = progress.record
        while current.steps[progress.pointer].isRest {
            var day = calendar.startOfDay(for: progress.restReadyOn ?? date)
            while isClosed(on: day, calendar: calendar)
                    || progress.extraRestDays.contains(where: { calendar.isDate($0, inSameDayAs: day) }) {
                day = calendar.nextDay(after: day)
            }
            if progress.restReadyOn != day {
                progress.restReadyOn = day
                progress.record.touch(date)
            }
            guard day <= today else { break }
            let yesterday = calendar.date(byAdding: .day, value: -1, to: day)!
            let skip = current.skipRestAfterClosedDay && isClosed(on: yesterday, calendar: calendar)
            guard skip || day < today else { break }
            if !skip {
                var rest = WorkoutEntry(programID: current.id, step: progress.pointer, cycle: progress.cycleIndex,
                                        started: day, session: current.steps[progress.pointer])
                rest.completed = calendar.nextDay(after: day)
                history.append(rest)
            }
            let nextDay = skip ? day : calendar.nextDay(after: day)
            movePointer(&progress, in: current, after: progress.pointer, readyOn: nextDay, changed: date)
        }
        if progress.record != original { states[current.id] = progress }
    }

    package func scheduledStep(on date: Date, calendar: Calendar = .current) -> Int {
        var future = self
        future.reconcile(on: date, calendar: calendar)
        return future.nextStep
    }

    package func canAdvance(on date: Date, calendar: Calendar = .current) -> Bool {
        active == nil && !isClosed(on: date, calendar: calendar) && !isPaused(on: date, calendar: calendar)
            && !visibleHistory.contains { calendar.isDate($0.started, inSameDayAs: date) && !$0.session.isRest }
            && !program.steps[resolvedStep(on: date, calendar: calendar)].isRest
    }

    package mutating func advance(on date: Date, calendar: Calendar = .current) {
        reconcile(on: date, calendar: calendar)
        guard canAdvance(on: date, calendar: calendar) else { return }
        let step = resolvedStep(on: date, calendar: calendar)
        let deload = isDeloading(on: date)
        var session = program.steps[step]
        if deload {
            for index in session.exercises.indices {
                let sets = session.exercises[index].sets
                session.exercises[index].sets = (sets + 1) / 2
            }
        }
        active = WorkoutEntry(programID: program.id, step: step, cycle: state.cycleIndex,
                              started: date, session: session, isDeload: deload)
    }

    package mutating func extraRest(on date: Date, calendar: Calendar = .current) {
        reconcile(on: date, calendar: calendar)
        guard active == nil, !isClosed(on: date, calendar: calendar), !isPaused(on: date, calendar: calendar),
              !visibleHistory.contains(where: { calendar.isDate($0.started, inSameDayAs: date) && !$0.session.isRest }) else { return }
        var updated = state
        updated.pausedDays += 1
        updated.extraRestDays.append(calendar.startOfDay(for: date))
        if program.steps[updated.pointer].isRest { updated.restReadyOn = calendar.nextDay(after: date) }
        updated.record.touch(date)
        states[program.id] = updated
    }

    package mutating func undoExtraRest(on date: Date, calendar: Calendar = .current) {
        guard isPaused(on: date, calendar: calendar) else { return }
        var updated = state
        updated.pausedDays -= 1
        updated.extraRestDays.removeAll { calendar.isDate($0, inSameDayAs: date) }
        if program.steps[updated.pointer].isRest { updated.restReadyOn = calendar.startOfDay(for: date) }
        updated.record.touch(date)
        states[program.id] = updated
        reconcile(on: date, calendar: calendar)
    }

    package mutating func record(_ set: WorkingSet, for exerciseID: String, at date: Date, reportedRIR: Int? = nil) {
        guard var entry = active, !entry.sets.values.joined().contains(where: { $0.id == set.id }),
              let exercise = entry.session.exercises.first(where: { $0.id == exerciseID }), set.isValid, set.reps > 0,
              set.isWarmup || entry.workingSets(for: exercise).count < exercise.sets else { return }
        let logged: WorkingSet
        if !set.isWarmup, let reportedRIR {
            guard (0...3).contains(reportedRIR) else { return }
            logged = WorkingSet(reps: set.reps, weight: set.weight, rir: reportedRIR, goodForm: set.goodForm, id: set.id)
        } else {
            logged = set.estimatingRIR(for: exercise)
        }
        entry.sets[exerciseID, default: []].append(logged)
        entry.record.touch(date)
        active = entry
        let canLogMore = entry.session.exercises.contains { entry.workingSets(for: $0).count < $0.sets }
        restDeadline = canLogMore && exercise.automaticRest != false && (set.isWarmup || !entry.isSupersetRoundIncomplete(after: exercise)) ? date.addingTimeInterval(Double(set.isWarmup ? 60 : exercise.restSeconds)) : nil
    }

    package mutating func undoSet(for exerciseID: String) {
        guard var entry = active,
              let index = entry.sets[exerciseID]?.lastIndex(where: { !$0.record.isDeleted }) else { return }
        entry.sets[exerciseID]?[index].record.isDeleted = true
        entry.sets[exerciseID]?[index].record.touch()
        entry.record.touch()
        active = entry
        restDeadline = nil
    }

    package mutating func adjustRest(by seconds: Int, at date: Date) {
        guard let deadline = restDeadline, deadline > date else { return }
        let adjusted = deadline.addingTimeInterval(Double(seconds))
        restDeadline = adjusted > date ? adjusted : nil
    }

    package mutating func stopRest() { restDeadline = nil }

    package mutating func finish(on date: Date = .now, calendar: Calendar = .current) {
        guard var entry = active, entry.requiredSetsLogged > 0 else { return }
        entry.completed = max(entry.started, date)
        entry.record.touch(date)
        history.append(entry)
        var updated = state
        let step = program.steps.firstIndex { $0.id == entry.session.id }
        let next = calendar.nextDay(after: max(entry.started, date))
        if let step {
            movePointer(&updated, in: program, after: step, readyOn: next, changed: date)
        } else {
            updated.restReadyOn = program.steps[updated.pointer].isRest ? next : nil
            updated.record.touch(date)
        }
        updated.lastCompletedDate = date
        if updated.firstTrainingDate == nil { updated.firstTrainingDate = date }
        states[program.id] = updated
        discard()
    }

    @discardableResult
    package mutating func updateBuiltInPlan(on date: Date = .now) -> Bool {
        guard var builtIn = programs.first(where: { $0.isBuiltIn && ($0.planRevision ?? 2) < TrainingPlan.revision })
        else { return false }
        builtIn.steps = builtIn.steps.map(TrainingPlan.upgrade)
        builtIn.planRevision = TrainingPlan.revision
        saveProgram(builtIn, on: date)
        return true
    }

    package var coreSessionsInCycle: Int {
        visibleHistory.filter { entry in
            entry.programID == program.id && entry.cycle == state.cycleIndex &&
                entry.session.exercises.contains { $0.isOptional == true && $0.isExtra != true && !entry.workingSets(for: $0).isEmpty }
        }.count
    }

    package mutating func addCore(_ exercise: Exercise) {
        guard var entry = active, !entry.isDeload, coreSessionsInCycle < 2, exercise.isOptional == true,
              !entry.session.exercises.contains(where: { !exercise.keys.isDisjoint(with: $0.keys) }) else { return }
        entry.session.exercises.append(exercise)
        entry.record.touch()
        active = entry
    }

    package mutating func noteRecovery(energy: Int?, soreness: Int?) {
        guard var entry = active,
              energy.map({ (1...5).contains($0) }) ?? true,
              soreness.map({ (1...5).contains($0) }) ?? true else { return }
        entry.energy = energy
        entry.soreness = soreness
        entry.record.touch()
        active = entry
    }

    package mutating func discard() {
        active = nil
        restDeadline = nil
    }

    package mutating func switchProgram(to id: UUID, now: Date = .now) {
        guard id != selectedProgramID, programs.contains(where: { $0.id == id && !$0.record.isDeleted }) else { return }
        var oldState = state
        oldState.savedDayOverrides = dayPlanOverrides
        oldState.suspendedRestDeadline = restDeadline
        oldState.record.touch(now)
        states[selectedProgramID] = oldState
        var parked = suspendedWorkouts ?? []
        if let active {
            parked.removeAll { $0.programID == active.programID }
            parked.append(active)
        }
        let resumed = parked.first { $0.programID == id }
        parked.removeAll { $0.programID == id }
        suspendedWorkouts = parked.isEmpty ? nil : parked
        selectedProgramID = id
        active = resumed
        var progress = states[id] ?? ProgramState()
        dayPlanOverrides = progress.savedDayOverrides
        restDeadline = resumed == nil ? nil : progress.suspendedRestDeadline.flatMap { $0 > now ? $0 : nil }
        progress.savedDayOverrides = nil
        progress.suspendedRestDeadline = nil
        progress.record.touch(now)
        states[id] = progress
    }

    package mutating func saveProgram(_ edited: Program, on date: Date = .now) {
        guard edited.isValid else { return }
        var edited = edited
        edited.record.touch(date)
        if let index = programs.firstIndex(where: { $0.id == edited.id }) {
            edited.isLocked = programs[index].isLocked
            let old = programs[index]
            var progress = states[edited.id] ?? ProgramState()
            let pendingID = old.steps[progress.pointer].id
            let newPointer = edited.steps.firstIndex { $0.id == pendingID } ?? min(progress.pointer, edited.steps.count - 1)
            if edited.steps[newPointer].id != pendingID || !edited.steps[newPointer].isRest { progress.restReadyOn = nil }
            progress.pointer = newPointer
            progress.savedDayOverrides = progress.savedDayOverrides?.compactMap { entry in
                guard let id = entry.stepID, let index = edited.steps.firstIndex(where:{$0.id == id}) else { return nil }
                var updated = entry
                updated.stepIndex = index
                return updated
            }
            progress.record.touch(date)
            states[edited.id] = progress
            programs[index] = edited
            if edited.id == selectedProgramID {
                dayPlanOverrides = dayPlanOverrides?.compactMap { entry in
                    guard let stepID = entry.stepID,
                          let index = edited.steps.firstIndex(where: { $0.id == stepID }) else { return nil }
                    var updated = entry
                    updated.stepIndex = index
                    return updated
                }
            }
        } else {
            programs.append(edited)
            states[edited.id] = ProgramState()
        }
    }

    package func canSwap(_ exerciseID: String, with option: Exercise) -> Bool {
        guard let entry = active, let exercise = entry.session.exercises.first(where: { $0.id == exerciseID }) else { return false }
        let key = Exercise.key(option.name)
        return !key.isEmpty && entry.visibleSets(for: exercise).isEmpty
            && !entry.session.exercises.contains(where: { $0.exerciseID == option.exerciseID })
    }

    @discardableResult
    package mutating func swap(_ exerciseID: String, with option: Exercise, permanently: Bool) -> Bool {
        guard canSwap(exerciseID, with: option), var entry = active,
              let index = entry.session.exercises.firstIndex(where: { $0.id == exerciseID }) else { return false }
        entry.session.exercises[index] = entry.session.exercises[index].replacingLift(with: option)
        entry.record.touch()
        active = entry
        if permanently, let step = program.steps.firstIndex(where: { $0.id == entry.session.id }),
           let lift = program.steps[step].exercises.firstIndex(where: { $0.id == exerciseID }) {
            var updated = program
            updated.steps[step].exercises[lift] = updated.steps[step].exercises[lift].replacingLift(with: option)
            updated.steps[step].templateRecord.touch()
            saveProgram(updated)
        }
        return true
    }

    package func isDeloading(on date: Date) -> Bool {
        state.deloadUntil.map { date < $0 } ?? false
    }

    package func isDeloadDue(on date: Date, calendar: Calendar = .current) -> Bool {
        guard let baseline = state.lastDeloadDate ?? state.firstTrainingDate, !isDeloading(on: date),
              state.remindDeloadAfter.map({ date >= $0 }) ?? true,
              let due = calendar.date(byAdding: .day, value: program.deloadEveryWeeks * 7, to: calendar.startOfDay(for: baseline))
        else { return false }
        return date >= due
    }

    package mutating func startDeload(on date: Date, calendar: Calendar = .current) {
        var updated = state
        updated.lastDeloadDate = date
        updated.deloadUntil = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: date))
        updated.remindDeloadAfter = nil
        updated.record.touch(date)
        states[program.id] = updated
    }

    package mutating func postponeDeload(on date: Date, calendar: Calendar = .current) {
        var updated = state
        updated.remindDeloadAfter = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: date))
        updated.record.touch(date)
        states[program.id] = updated
    }

    package func hasLongGap(on date: Date, calendar: Calendar = .current) -> Bool {
        guard active == nil, let last = state.lastCompletedDate, state.gapAcknowledgedFor != last else { return false }
        return (calendar.dateComponents([.day], from: calendar.startOfDay(for: last),
                                        to: calendar.startOfDay(for: date)).day ?? 0) >= 14
    }

    package mutating func returnToTraining(restart: Bool, start: Bool, on date: Date = .now,
                                           calendar: Calendar = .current) throws {
        guard hasLongGap(on: date, calendar: calendar) else {
            throw FileFormatError.message("There is no unresolved training gap.")
        }
        resolveGap(restart: restart, on: date)
        if start { advance(on: date, calendar: calendar) }
    }

    package mutating func resolveGap(restart: Bool, on date: Date = .now) {
        var updated = state
        updated.gapAcknowledgedFor = updated.lastCompletedDate
        if restart {
            updated.pointer = 0
            updated.restartedCycles += 1
            updated.restReadyOn = nil
        }
        updated.record.touch(date)
        states[program.id] = updated
    }

    package func project(from date: Date, days: Int = 28, calendar: Calendar = .current) -> [DayProjection] {
        var planned = self
        let originalDraft = planned.active
        planned.discard()
        var day = calendar.startOfDay(for: date)
        return (0..<max(0, days)).map { offset in
            defer { day = calendar.nextDay(after: day) }
            planned.reconcileCycle(on:day,calendar:calendar)
            if planned.isClosed(on: day, calendar: calendar) { return DayProjection(date: day, kind: .closed) }
            if planned.isPaused(on: day, calendar: calendar) { return DayProjection(date: day, kind: .extraRest) }
            if let done = planned.entry(on: day, calendar: calendar),
               let index = planned.program.steps.firstIndex(where: { $0.id == done.session.id }) {
                return DayProjection(date: day, kind: .step(index))
            }
            let override = planned.override(on: day, calendar: calendar)
            let draftStep = offset == 0 ? originalDraft.flatMap { draft in
                planned.program.steps.firstIndex { $0.id == draft.session.id }
            } : nil
            let index = draftStep ?? override?.stepIndex ?? planned.nextStep
            var progress = planned.state
            let current = planned.program
            if current.steps[index].isRest {
                // A natural rest is advanced on the next day by reconcile.
                if override != nil {
                    progress.pointer = index
                    progress.restReadyOn = day
                    progress.record.touch(day)
                    planned.states[current.id] = progress
                }
            } else {
                movePointer(&progress, in: current, after: index, readyOn: calendar.nextDay(after: day), changed: day)
                planned.states[current.id] = progress
            }
            return DayProjection(date: day, kind: .step(index), isOverridden: override != nil)
        }
    }

    package var isValid: Bool {
        guard hasValidExerciseRelationships, (workoutVideos ?? [:]).allSatisfy({ !$0.key.isEmpty && $0.value.url != nil }), formatVersion == 2, !programs.isEmpty, programs.allSatisfy(\.isValid),
              Set(programs.map(\.id)).count == programs.count,
              let selected = programs.first(where: { $0.id == selectedProgramID && !$0.record.isDeleted }),
              Set(history.map(\.id)).count == history.count else { return false }
        let validStates = programs.allSatisfy { program in
            let progress = states[program.id] ?? ProgramState()
            return program.steps.indices.contains(progress.pointer)
                && (0...1_000_000).contains(progress.cycleCount)
                && (0...1_000_000).contains(progress.restartedCycles)
                && (0...1_000_000).contains(progress.pausedDays)
                && (progress.savedDayOverrides ?? []).allSatisfy { item in
                    DayKey.date(from:item.dayKey) != nil && program.steps.indices.contains(item.stepIndex)
                        && (item.stepID == nil || program.steps[item.stepIndex].id == item.stepID)
                }
        }
        let entries = history + unfinishedWorkouts
        let setIDs = entries.flatMap { $0.sets.values.flatMap { $0.map(\.id) } }
        guard Set(entries.map(\.id)).count == entries.count,
              Set(metrics.map(\.id)).count == metrics.count,
              Set(setIDs).count == setIDs.count,
              Set(unfinishedWorkouts.map(\.programID)).count == unfinishedWorkouts.count,
              (suspendedWorkouts ?? []).allSatisfy({ entry in entry.programID != selectedProgramID && !entry.session.isRest && entry.completed == nil && programs.contains(where:{ $0.id == entry.programID && !$0.record.isDeleted }) }) else { return false }
        let validOverrides = overrides().allSatisfy {
            DayKey.date(from: $0.dayKey) != nil && program.steps.indices.contains($0.stepIndex)
                && ($0.stepID == nil || program.steps[$0.stepIndex].id == $0.stepID)
        }
        let profiles = equipmentProfiles
        let validEquipment = profiles.count <= 12 && profiles.allSatisfy(\.isValid)
            && Set(profiles.map(\.id)).count == profiles.count
            && Set(profiles.map { Exercise.key($0.name) }).count == profiles.count
            && (settings?.selectedEquipmentProfileID.map { id in profiles.contains { $0.id == id } } ?? true)
        return validEquipment && validStates && validOverrides
            && settings?.nutritionDefaults?.isValid != false && settings?.platePreferences?.isValid != false && settings?.trainingPreferences?.isValid != false
            && (aiProviders ?? []).allSatisfy(\.isValid)
            && (aiProviders ?? []).filter(\.isActive).count <= 1
            && Set((aiProviders ?? []).map(\.id)).count == (aiProviders ?? []).count
            && (coachReferences ?? []).allSatisfy { !$0.title.isEmpty && $0.text.count <= 8000 }
            && (coachReferences ?? []).filter(\.enabled).count <= 3
            && validNutrientCatalog && (nutritionEntries ?? []).allSatisfy(\.isValid)
            && (dailyCalorieTarget.map { (1...10000).contains($0) } ?? true)
            && entries.allSatisfy { entry in
            programs.contains { $0.id == entry.programID } && entry.cycle >= 0 && (entry.note?.count ?? 0) <= 4000
                && entry.session.exercises.allSatisfy(\.hasValidPrescription)
                && Set(entry.session.exercises.map(\.id)).count == entry.session.exercises.count
                && Set(entry.sets.keys).isSubset(of:Set(entry.session.exercises.map(\.id)))
                && entry.sets.values.joined().allSatisfy(\.isValid)
        } && (active.map { $0.programID == selected.id && !$0.session.isRest } ?? true)
            && metrics.allSatisfy { $0.value.isFinite && $0.kind.range.contains($0.value) }
    }
}

private func movePointer(_ state: inout ProgramState, in program: Program, after index: Int, readyOn: Date, changed: Date) {
    state.pointer = (index + 1) % program.steps.count
    if state.pointer == 0 { state.cycleCount += 1 }
    state.restReadyOn = program.steps[state.pointer].isRest ? readyOn : nil
    state.record.touch(changed)
}

extension Calendar {
    fileprivate func nextDay(after date: Date) -> Date {
        self.date(byAdding: .day, value: 1, to: startOfDay(for: date))!
    }
}
