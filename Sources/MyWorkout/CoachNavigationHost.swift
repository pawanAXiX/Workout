#if os(iOS)
import Foundation
import WorkoutCore

struct CoachNavigationRequest: Identifiable {
    let id = UUID()
    let action: CoachAction
    let screen: CoachScreen
    let messageID: UUID
    let index: Int?
}

extension WorkoutStore {
    // nil hands the input to the provider. false keeps a recognized command in the composer after a save failure.
    func runLocalCoachCommand(_ text: String) -> Bool? {
        if let action = CoachAction.guideCommand(text, in: log) {
            let reply = CoachMessage.guideSearch(action)
            guard saveCoach({ workspace in
                if workspace.current == nil { workspace.newConversation() }
                if let id = workspace.selectedID {
                    workspace.add(CoachMessage(role: .user, text: text), to: id)
                    workspace.add(reply, to: id)
                }
            }) else { return false }
            videoSync.start(store: self, action: action, messageID: reply.id)
            return true
        }
        let now = Date.now
        guard let workflow = CoachDirectCommand.workflow(text, today: now) else { return nil }
        var changes: TrainingLog?
        var route = workflow.navigation
        let summary: String
        if let gap = workflow.returnToTrainingPrompt(in: log, now: now) {
            route = gap
            summary = "Opening \(CoachScreen.returnToTraining.title)…"
        } else {
            do {
                let (draft, results) = try workflow.applying(to: log, now: now)
                if !workflow.writes.isEmpty { changes = draft }
                if let screen = route?.screen {
                    summary = (results + ["Opening \(screen.title)…"]).joined(separator: "\n")
                } else {
                    summary = results.joined(separator: "\n")
                }
            } catch {
                summary = error.localizedDescription
                route = nil
            }
        }
        let reply = CoachMessage(role: .assistant, text: summary)
        var workspace = coachWorkspace
        if workspace.current == nil { workspace.newConversation() }
        if let id = workspace.selectedID {
            workspace.add(CoachMessage(role: .user, text: text), to: id)
            workspace.add(reply, to: id)
        }
        let saved = if let changes { commit(changes, coach: workspace) } else { saveCoach { $0 = workspace } }
        guard saved else { return false }
        if let route, let screen = route.screen {
            coachNavigationQueue.append(.init(action: route, screen: screen, messageID: reply.id, index: nil))
        }
        return true
    }

    func queueCoachNavigation(_ action: CoachAction, messageID: UUID, index: Int) {
        guard let screen = action.screen else { error = "Choose an app screen."; return }
        guard !coachNavigationQueue.contains(where: { $0.messageID == messageID && $0.index == index }) else { return }
        coachNavigationQueue.append(.init(action: action, screen: screen, messageID: messageID, index: index))
    }

    func reportCoachNavigation(_ request: CoachNavigationRequest, failure: String? = nil) {
        let summary = failure ?? "Opened \(request.screen.title)."
        if let index = request.index {
            _ = recordCoachOutcome(messageID: request.messageID, index: index, summary: summary, failed: failure != nil)
        } else {
            _ = saveCoach { workspace in
                guard var message = workspace.conversations.lazy.flatMap(\.messages).first(where: { $0.id == request.messageID }) else { return }
                let opening = "Opening \(request.screen.title)…"
                if message.text.hasSuffix(opening) {
                    message.text = String(message.text.dropLast(opening.count)) + summary
                    workspace.updateMessage(message)
                }
            }
        }
        if let failure { error = failure }
    }

    @discardableResult
    func recordCoachOutcome(messageID: UUID, index: Int, summary: String, failed: Bool = false,
                            updatedLog: TrainingLog? = nil) -> Bool {
        var workspace = coachWorkspace
        guard var message = workspace.conversations.lazy.flatMap(\.messages).first(where: { $0.id == messageID }) else {
            if let updatedLog { return commit(updatedLog) }
            return true
        }
        if updatedLog == nil, (failed ? message.failedActions?[index] : message.actionResults?[index]) == summary { return true }
        if failed {
            message.failedActions = (message.failedActions ?? [:]).merging([index: summary]) { _, fresh in fresh }
        } else {
            message.failedActions?[index] = nil
            message.actionResults = (message.actionResults ?? [:]).merging([index: summary]) { _, fresh in fresh }
        }
        workspace.updateMessage(message)
        if let updatedLog { return commit(updatedLog, coach: workspace) }
        return saveCoach { $0 = workspace }
    }

    func screenDate(_ action: CoachAction, futureAllowed: Bool = false) throws -> Date {
        guard let day = action.day else { return .now }
        guard let date = DayKey.date(from: day), DayKey.string(from: date) == day,
              futureAllowed || date <= .now else { throw FileFormatError.message("Choose a valid date for this screen.") }
        return date
    }

    func screenProgram(_ action: CoachAction) throws -> Program {
        try action.selectedProgram(in: log)
    }

    func programEditorTarget(_ action: CoachAction) throws -> (program: Program, path: [ProgramEditor.Destination]) {
        let program = try screenProgram(action)
        guard action.step != nil || action.exercise != nil else { return (program, []) }
        var selection = action
        if selection.step == nil, let selector = selection.exercise {
            let candidates = program.steps.filter { $0.exercises.contains { $0.matchesIdentity(selector) } }
            guard candidates.count == 1, let match = candidates.first else {
                throw FileFormatError.message("Choose the workout containing this exercise in \(program.name).")
            }
            selection.step = match.id.uuidString
        }
        let step = program.steps[try selection.selectedStep(in: program)]
        var path: [ProgramEditor.Destination] = [.step(step.id)]
        if action.exercise != nil {
            let exercise = step.exercises[try selection.selectedLift(in: step)]
            path.append(.exercise(step.id, exercise.id))
        }
        return (program, path)
    }

    func screenExercise(_ action: CoachAction) throws -> Exercise? {
        guard let name = action.exercise else { return nil }
        guard let workout = log.active else { throw FileFormatError.message("Start a workout first.") }
        let identity = log.definition(matching:name)?.id
        let exact = workout.session.exercises.filter { $0.matchesIdentity(name) || (identity != nil && $0.exerciseID == identity) }
        if exact.count == 1 { return exact.first }
        guard let match = CoachVideoResults.match(name,to:workout.session.exercises.map(\.name)),
              let lift = workout.session.exercises.first(where:{$0.name == match}) else {
            throw FileFormatError.message("The active workout doesn’t contain \(name).")
        }
        return lift
    }

    func referenceNoteDraft(_ action: CoachAction) throws -> CoachReference {
        var draft = if action.entryID != nil || action.label != nil {
            try log.coachReference(id: action.entryID, title: action.label)
        } else {
            CoachReference(title: "", text: "")
        }
        if let name = action.name { draft.title = name }
        if let note = action.note { draft.text = note }
        if let enabled = action.enabled { draft.enabled = enabled }
        return draft
    }

    func glossaryDetail(_ action: CoachAction) throws -> GlossaryEntry {
        let term = action.name ?? ""
        guard let entry = Glossary.entries.first(where: {
            $0.id.caseInsensitiveCompare(term) == .orderedSame || $0.term.caseInsensitiveCompare(term) == .orderedSame
        }) else { throw FileFormatError.message("Choose a glossary term or its short ID, such as RIR.") }
        return entry
    }

    func bodyTrendMetric(_ action: CoachAction) throws -> BodyMetricKind {
        guard let metric = action.metric else { return .weight }
        guard let chosen = BodyMetricKind.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(metric) == .orderedSame }) else {
            throw FileFormatError.message("Choose Weight, Height, Waist, or Body fat.")
        }
        return chosen
    }

    func validateCoachNavigation(_ request: CoachNavigationRequest) throws {
        let action = request.action
        if request.index != nil,
           let message = coachWorkspace.conversations.lazy.flatMap(\.messages).first(where: { $0.id == request.messageID }),
           message.actionDay != nil {
            let workoutScreens: [CoachScreen] = [.sessionEquipment, .superset, .workout, .finishWorkout, .addExercise, .swapExercise, .exerciseDetails]
            if workoutScreens.contains(request.screen), message.actionWorkoutID != log.active?.id {
                throw FileFormatError.message("The active workout changed before the screen could open. Ask Coach to prepare it again.")
            }
            let programScreens: [CoachScreen] = [.programEditor, .recommendedReps, .workoutDetail, .changeWorkout, .returnToTraining]
            if programScreens.contains(request.screen), action.program == nil,
               !([.programEditor,.recommendedReps].contains(request.screen) && action.name != nil),
               message.actionProgramID != log.program.id {
                throw FileFormatError.message("The active program changed before the screen could open. Ask Coach to prepare it again.")
            }
        }
        _ = try screenDate(action, futureAllowed: [.changeWorkout, .projection, .workoutDetail].contains(request.screen))
        switch request.screen {
        case .workout, .finishWorkout, .addExercise, .swapExercise:
            guard let active = log.active else { throw FileFormatError.message("Start a workout before opening this screen.") }
            if request.screen == .finishWorkout && active.requiredSetsLogged == 0 {
                throw FileFormatError.message("Log a working set before finishing.")
            }
            if request.screen == .workout, action.warmupNumber != nil || action.useSetDefaults == true {
                let lift = try action.activeSetExercise(in: log)
                _ = try action.suggestedSetInput(for: lift, in: log)
            }
            if let lift = try screenExercise(action), request.screen == .swapExercise {
                guard active.visibleSets(for: lift).isEmpty else {
                    throw FileFormatError.message("That exercise already has logged sets.")
                }
                if action.replacement != nil {
                    let option = try action.swapReplacement(for: lift, in: log)
                    guard log.canSwap(lift.id, with: option) else {
                        throw FileFormatError.message("Choose a replacement that isn’t in the active workout.")
                    }
                }
            }
        case .sessionEquipment:
            guard log.active != nil else { throw FileFormatError.message("Start a workout to review session equipment.") }
        case .superset:
            guard log.active != nil else { throw FileFormatError.message("Start a workout to configure supersets.") }
            if action.exercise != nil {
                let selected = try action.supersetExercise(in: log)
                guard log.active?.visibleSets(for: selected).isEmpty == true else { throw FileFormatError.message("Choose an exercise without logged sets.") }
                if action.partner != nil || action.enabled == false {
                    try action.validateSupersetDraft(in: log)
                }
            }
        case .workoutDefaults:
            let target = try action.workoutDefaultsTarget(in: log)
            _ = try action.defaultsDraft(for: target)
        case .exerciseDetails:
            guard log.active != nil else { throw FileFormatError.message("Start a workout before adding an exercise.") }
            _ = try action.exerciseDraft(in: log)
        case .exerciseMuscles:
            _ = try action.muscleEditorTarget(in: log)
        case .editWorkoutLog:
            guard log.visibleHistory.contains(where: { $0.id == action.entryID }) else { throw FileFormatError.message("Choose a saved workout log.") }
        case .editMeasurement:
            guard log.metrics.contains(where: { $0.id == action.entryID && !$0.record.isDeleted }) else { throw FileFormatError.message("Choose a saved measurement.") }
        case .addNutrition:
            _ = try action.nutritionDraft(existing: nil, initialDate: screenDate(action))
        case .editNutrition:
            guard let id = action.entryID, let entry = log.nutritionEntries?.first(where: { $0.id == id }) else {
                throw FileFormatError.message("Choose an existing nutrition entry.")
            }
            _ = try action.nutritionDraft(existing: entry, initialDate: screenDate(action))
        case .exerciseVideo:
            guard let name = action.exercise, CoachVideoResults.match(name, to: log.videoExerciseNames) != nil else {
                throw FileFormatError.message("Choose a saved exercise for the video guide.")
            }
        case .returnToTraining:
            guard log.hasLongGap(on: .now) else { throw FileFormatError.message("There is no unresolved training gap.") }
        case .googleRestore:
            guard google.signedIn, !google.busy else {
                throw FileFormatError.message("Connect Google in Profile → Accounts & sync and wait for any current backup operation to finish.")
            }
        case .iCloudBackup, .iCloudRestore:
            guard CloudBackup.containerID != nil else {
                throw FileFormatError.message("iCloud backup requires the natively signed build.")
            }
        case .coachProposal:
            _ = try coachWorkspace.proposalMessage(originID: request.messageID, selector: action.entryID)
        case .coachProvider, .coachModelPicker:
            _ = try action.existingCoachProvider(in: log)
        case .fileFormats:
            if let format = action.format { _ = try ExportFormat(coachFormat: format) }
        case .insight:
            guard let insight = action.insight else { throw FileFormatError.message("Choose an Insights chart.") }
            if insight == .muscleWorkload { _ = try action.workloadEnd() }
            if insight == .liftProgress { _ = try CoachInsights.selectedLift(action.exercise, log: log) }
        case .projection, .changeWorkout:
            let date = try screenDate(action, futureAllowed: true)
            guard date >= Calendar.current.startOfDay(for: .now) else {
                throw FileFormatError.message("Choose a schedule date from today onward.")
            }
            if request.screen == .changeWorkout { _ = try action.scheduleStep(in: log.program) }
        case .bodyTrends:
            _ = try bodyTrendMetric(action)
        case .glossaryDetail:
            _ = try glossaryDetail(action)
        case .referenceNote:
            _ = try referenceNoteDraft(action)
        case .programEditor, .recommendedReps:
            _ = try programEditorTarget(action)
        case .workoutDetail:
            _ = try screenProgram(action)
        default: break
        }
    }
}
#endif
