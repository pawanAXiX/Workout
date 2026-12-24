#if os(iOS)
import SwiftUI
import WorkoutCore

struct CoachFileRequest {
    let format: CoachFileFormat
    let importing: Bool
    var messageID: UUID? = nil
    var index: Int? = nil
    var program: String? = nil

    var title: String { importing ? "Import \(format.label)" : "Export \(format.label)" }
}

extension CoachAction {
    var opensScreen: Bool { [.shareWorkoutSummary, .openScreen, .importFile, .exportFile, .shareFile, .shareFileExample, .syncWorkoutVideo].contains(kind) }

    var title: String {
        switch kind {
        case .saveEquipmentProfile: "Save equipment profile"
        case .selectEquipmentProfile: enabled == false ? "Use all equipment" : "Switch equipment location"
        case .deleteEquipmentProfile: "Delete equipment profile"
        case .getSessionEquipment: "Read session equipment"
        case .getExerciseAlternatives: "Find equipment-compatible replacements"
        case .setSuperset: enabled == false ? "Unpair superset" : "Pair superset"
        case .shareWorkoutSummary: "Share workout summary"
        case .prepareCoachProposal: "Prepare program changes from advice"
        case .getAppState: "Read app settings and IDs"
        case .retryVideoSearch: "Retry remaining video guides"
        case .removeSessionExercise: "Remove exercise from this session"
        case .deleteProgram: "Delete program"
        case .setProgramLock: enabled == true ? "Lock program deletion" : "Unlock program deletion"
        case .setNutritionDefaults: "Save daily nutrition defaults"
        case .getProgramWorkspaces: "Read program workspaces"
        case .setExerciseNote: "Save exercise notes"
        case .setWorkoutNote: "Save workout notes"
        case .setAutomaticRest: enabled == false ? "Disable automatic rest" : "Enable automatic rest"
        case .getPlatePlan: "Calculate barbell plates"
        case .setPlatePreferences: "Save bar and plate preferences"
        case .setTrainingPreferences: "Save training preferences"
        case .getWorkoutRecap: "Read workout summary"
        case .startWorkout: "Start today’s workout"
        case .logSet: "Log a set"
        case .undoSet: "Undo the last set"
        case .finishWorkout: "Finish workout"
        case .discardWorkout: "Discard workout"
        case .addExercise: "Add exercise"
        case .addCustomExercise: "Add custom exercise"
        case .setExerciseMuscles: "Set exercise muscles"
        case .setSetSuggestion: "Update set suggestion"
        case .setRecommendedReps: "Set recommended reps"
        case .setWorkoutDefaults: "Save logging defaults"
        case .swapExercise: "Swap exercise"
        case .addCore: "Add optional core work"
        case .adjustRest: "Adjust rest timer"
        case .stopRest: "Stop rest timer"
        case .extraRest: "Take an extra rest day"
        case .undoExtraRest: "Remove extra rest"
        case .startDeload: "Start deload"
        case .postponeDeload: "Postpone deload reminder"
        case .resolveGap: "Resolve training gap"
        case .changeWorkout: step == nil && position == nil ? "Clear workout override" : "Change scheduled workout"
        case .setProjection: "Set projection preferences"
        case .resetProjection: "Reset projection to today"
        case .switchProgram: "Switch program"
        case .duplicateProgram: "Duplicate program"
        case .createProgram: "Create program"
        case .editProgram: "Edit program settings"
        case .addProgramStep: "Add cycle step"
        case .editProgramStep: "Edit cycle step"
        case .moveProgramStep: "Move cycle step"
        case .removeProgramStep: "Remove cycle step"
        case .addProgramExercise: "Add planned exercise"
        case .editProgramExercise: "Edit planned exercise"
        case .moveProgramExercise: "Move planned exercise"
        case .removeProgramExercise: "Remove planned exercise"
        case .saveMeasurements: "Save body measurements"
        case .deleteMeasurement: "Delete body measurement"
        case .createLibraryExercise: "Add library exercise"
        case .editLibraryExercise: "Edit library exercise"
        case .deleteLibraryExercise: "Delete from exercise library"
        case .renameCoachChat: "Rename saved chat"
        case .editNutrient: "Edit tracked nutrient"
        case .deleteNutrient: "Delete tracked nutrient and its amounts"
        case .editMeasurement: "Edit saved measurement"
        case .editWorkoutLog: "Edit completed workout log"
        case .deleteWorkoutLog: "Delete completed workout log"
        case .saveWorkoutLogSet: setID == nil ? "Add a historical set" : "Edit a historical set"
        case .deleteWorkoutLogSet: "Delete a historical set"
        case .addWorkoutLogExercise: "Add a historical exercise"
        case .editWorkoutLogExercise: "Edit a historical exercise"
        case .deleteWorkoutLogExercise: "Delete a historical exercise and its sets"
        case .addNutrient: "Add tracked nutrient"
        case .logNutrition: "Log nutrition"
        case .editNutrition: "Edit nutrition entry"
        case .deleteNutrition: "Delete nutrition entry"
        case .setCalorieTarget: kcal == 0 ? "Clear calorie target" : "Set calorie target"
        case .shareFile: format.map { "Share \($0.label)" } ?? "Share file"
        case .shareFileExample: "Share file example"
        case .exportFile: format.map { "Export \($0.label)" } ?? "Export file"
        case .importFile: format.map { "Import \($0.label)" } ?? "Import file"
        case .syncWorkoutVideo:
            if let exercise { "Find guide for \(exercise)" }
            else if workouts?.isEmpty == false || exercises?.isEmpty == false { "Find guides for selected workouts" }
            else { videoScope == .missing ? "Find missing workout guides" : "Find guides for all exercises" }
        case .backUpToGoogle: "Back up to Google"
        case .setGoogleAutoBackup: "Change automatic Google backups"
        case .setICloudSync: "Change iCloud sync"
        case .syncICloud: "Sync with iCloud"
        case .deleteICloudBackup: clearDevice == true ? "Delete iCloud backup and clear this device" : "Delete iCloud backup"
        case .setRestNotifications: "Change rest timer notifications"
        case .setAppleHealth: "Change Apple Health workout sharing"
        case .setCoachSharing: "Change Coach sharing"
        case .applyCoachProposal: "Apply program suggestion"
        case .dismissCoachProposal: "Dismiss program suggestion"
        case .undoCoachProposal: "Undo program suggestion"
        case .copyCoachReply: "Copy Coach reply"
        case .saveCoachReference: "Save Coach reference note"
        case .deleteCoachReference: "Delete Coach reference note"
        case .refreshCoachModels: "Refresh models"
        case .testCoachConnection: "Test connection"
        case .getCoachModels: "Read saved model list"
        case .configureCoachModel: "Update AI model settings"
        case .copyFileExample: "Copy file example"
        case .newCoachChat: "Start new chat"
        case .switchCoachChat: "Switch chat"
        case .deleteCoachChat: "Delete chat"
        case .applyCoachGuides: "Update all matched guides"
        case .useCoachGuide: "Use a found guide"
        case .stopVideoSearch: "Stop video search"
        case .setVideoPreferences: "Change video search defaults"
        case .getWorkoutData: "Read workout data"
        case .getNutritionData: "Read nutrition log"
        case .getInsights: "Read Insights chart"
        case .getSchedule: "Read four-week schedule"
        case .getWorkoutSetPlan: "Read logger values and targets"
        case .getMeasurementData: "Read body measurements"
        case .setWorkoutGuide: "Save exercise guide"
        case .removeWorkoutGuide: "Remove exercise guide"
        case .openScreen: screen.map { "Open \($0.title)" } ?? "Open screen"
        }
    }

    var inlineTitle: String {
        switch kind {
        case .logNutrition: "Save entry"
        case .editNutrition: "Save changes"
        case .saveMeasurements: "Save measurements"
        case .logSet: warmup == true ? "Log warm-up" : "Log set"
        case .setWorkoutDefaults: "Save defaults"
        case .setCalorieTarget: kcal == 0 ? "Clear target" : "Save target"
        default: title
        }
    }

    var symbol: String {
        switch kind {
        case .addNutrient, .logNutrition, .editNutrition, .deleteNutrition, .setCalorieTarget: "fork.knife"
        case .saveMeasurements, .deleteMeasurement: "ruler"
        case .exportFile, .shareFile, .shareFileExample: "square.and.arrow.up"
        case .importFile: "square.and.arrow.down"
        case .retryVideoSearch, .syncWorkoutVideo, .setVideoPreferences, .setWorkoutGuide, .removeWorkoutGuide, .applyCoachGuides, .useCoachGuide, .stopVideoSearch: "play.circle.fill"
        case .backUpToGoogle, .setGoogleAutoBackup, .setICloudSync, .syncICloud, .deleteICloudBackup: "externaldrive"
        case .setRestNotifications: "bell"
        case .setAppleHealth: "heart"
        case .setCoachSharing: "lock.shield"
        case .newCoachChat, .switchCoachChat, .deleteCoachChat: "bubble.left.and.bubble.right"
        case .saveCoachReference, .deleteCoachReference: "text.document"
        case .openScreen: "arrow.up.forward.app"
        case .adjustRest, .stopRest: "timer"
        default: "dumbbell"
        }
    }

    var destructive: Bool { [.deleteLibraryExercise, .deleteNutrient, .deleteWorkoutLog, .deleteWorkoutLogSet, .deleteWorkoutLogExercise, .deleteEquipmentProfile, .deleteProgram, .removeSessionExercise, .discardWorkout, .undoSet, .deleteMeasurement, .deleteNutrition, .removeWorkoutGuide, .removeProgramStep, .removeProgramExercise, .deleteICloudBackup, .deleteCoachReference, .deleteCoachChat, .undoCoachProposal].contains(kind) }

    var details: String {
        if kind == .saveEquipmentProfile { return [label.map { "Edit: " + $0 }, name.map { "Name: " + $0 }, entryID.map { "Location ID: " + $0.uuidString }, equipment.map { "Equipment: " + $0.map(\.rawValue).joined(separator: ", ") }].compactMap { $0 }.joined(separator: "\n") }
        if [.selectEquipmentProfile, .deleteEquipmentProfile].contains(kind) { return enabled == false ? "Use all equipment without changing the saved program." : (name ?? entryID?.uuidString ?? "Choose a location") + (kind == .deleteEquipmentProfile ? "\nWorkouts and programs are retained." : "\nYour saved program is unchanged.") }
        if kind == .setSuperset { return (exercise ?? "Exercise") + (enabled == false ? "\nRemove pairing" : "\nPair with: " + (partner ?? "Choose partner")) + (permanent == true ? "\nAlso change future workouts" : "\nOnly this session") }
        if kind == .removeSessionExercise { return (exercise ?? "Exercise") + "\nRemoves this exercise and its logged sets from this session. The plan is unchanged." }
        if kind == .deleteProgram { return (name ?? program ?? "Program") + "\nDiscards any unfinished session. Completed workout history is kept. Active and locked programs are protected." }
        if [.setExerciseNote,.setWorkoutNote].contains(kind) { return [exercise,note?.isEmpty == true ? "Clear notes" : note].compactMap { $0 }.joined(separator:"\n") }
        if kind == .setPlatePreferences { return [barKg.map { "Bar: \($0.formatted()) kg" },platesKg.map { "Plates: " + $0.map { $0.formatted() }.joined(separator:", ") + " kg" }].compactMap { $0 }.joined(separator:"\n") }
        if kind == .setTrainingPreferences { return [trainingGoal?.rawValue,experience?.rawValue,equipment?.map(\.rawValue).joined(separator:", "),durationMinutes.map { "\($0) minutes" }].compactMap { $0 }.joined(separator:"\n") }
        if kind == .setSetSuggestion {
            let selected = exercises ?? exercise.map { [$0] } ?? []
            let exerciseScope = selected.contains("*") ? "All exercises" : (selected.isEmpty ? "Choose exercises" : selected.joined(separator: ", "))
            let workoutScope: String
            if let workouts, !workouts.contains("*") { workoutScope = "Workouts: " + workouts.joined(separator: ", ") }
            else if let step { workoutScope = "Workout: " + step }
            else { workoutScope = "All workouts in the selected program" }
            return [exerciseScope, workoutScope, "Program: " + (program ?? "Current program"),
                    enabled == false ? "Restore automatic suggestions" : nil,
                    weightKg.map { "Weight: \($0.formatted()) kg" }, reps.map { "Reps: \($0)" },
                    enabled == false ? nil : "Saved values apply to all sets until changed or cleared, including deloads."]
                .compactMap { $0 }.joined(separator: "\n")
        }
        if kind == .setRecommendedReps { return [exercise, reps.map { "\($0) recommended reps" }].compactMap { $0 }.joined(separator: "\n") }
        if kind == .syncWorkoutVideo {
            let selection = (workouts ?? []) + (exercises ?? [])
            let scope = videoScope == .missing
                ? "Search only exercises without a saved guide."
                : "Search for available guides."
            return ([scope] + (selection.isEmpty ? [] : ["Selection: " + selection.joined(separator: ", ")])).joined(separator: "\n")
        }
        if kind == .shareFile || kind == .shareFileExample { return "Choose where to share the file in the iOS share sheet." }
        if opensScreen {
            return kind == .importFile ? "Choose a file on your device." : (kind == .exportFile ? "Choose where to save the export." : "Continue in the app.")
        }
        if kind == .applyCoachGuides {
            return "Save the matched results from this chat as exercise guides. This can replace existing guides."
        }
        var rows: [String] = []
        func add(_ label: String, _ value: String?) {
            if let value { rows.append("\(label): \(value)") }
        }
        add("Exercise", exercise)
        add("Recommended reps", recommendedReps.map(String.init))
        add("Guide URL", guideURL)
        add("Match confidence", videoMatch?.title)
        add("Video source", videoSource?.title)
        add("Replacement", replacement)
        add("Workout step", step)
        add("Program", program)
        add("Name", name)
        add("Model", model)
        if showAllModels == true { rows.append("Include all model types") }
        add("Format", format?.label)
        add("Status", enabled.map { $0 ? "On" : "Off" })
        add("Workout sharing", workoutSharing.map { $0 ? "On" : "Off" })
        add("Program sharing", programSharing.map { $0 ? "On" : "Off" })
        add("Nutrition sharing", nutritionSharing.map { $0 ? "On" : "Off" })
        add("Measurement sharing", measurementSharing.map { $0 ? "On" : "Off" })
        if kind == .deleteICloudBackup {
            rows.append(clearDevice == true
                        ? "Permanently delete the cloud backup and clear your local workout data."
                        : "Permanently delete the cloud backup. Your local workout data stays on this device.")
        }
        add("Focus", focus)
        add("Notes", note)
        add("Variant", variant?.rawValue)
        add("Position", position.map(String.init))
        add("Deload interval", deloadEveryWeeks.map { "\($0) weeks" })
        add("Gym closed on", closedDays.map { days in
            days.compactMap { (1...7).contains($0) ? Calendar.current.weekdaySymbols[$0 - 1] : nil }.joined(separator: ", ")
        })
        add("Skip rest after a closed day", skipRestAfterClosedDay.map { $0 ? "Yes" : "No" })
        add("Step type", restStep.map { $0 ? "Rest" : "Workout" })
        add("Working sets", sets.map(String.init))
        add("Minimum reps", low.map(String.init))
        add("Maximum reps", high.map(String.init))
        add("Exercise rest", restSeconds.map { "\($0) seconds" })
        add("Category", category?.rawValue)
        add("Reps per leg", perLeg.map { $0 ? "Yes" : "No" })
        add("Muscles", muscles.map { $0.map(\.rawValue).joined(separator: ", ") })
        add("Date", day)
        add("Label", label)
        add("Measurement", metric)
        add("Entry ID", entryID?.uuidString)
        add("Clear defaults", clearDefaultFields?.map(\.rawValue).joined(separator: ", "))
        add("Reps", reps.map { String($0) })
        add("Weight", weightKg.map { "\($0.formatted()) kg" } ?? (kind == .logSet && useSetDefaults != true ? "Bodyweight" : nil))
        add("Height", heightCm.map { "\($0.formatted()) cm" })
        add("Waist", waistCm.map { "\($0.formatted()) cm" })
        add("Body fat", bodyFatPercent.map { "\($0.formatted())%" })
        add("Nutrition mode", nutritionMode == .macros ? "Macro breakdown" : nutritionMode == .calories ? "Calories only" : nil)
        if deriveCalories == true { rows.append("Calculate calories from macros") }
        add("Set ID", setID?.uuidString)
        add("Measurement value", measurementValue.map { $0.formatted() })
        add("Deload", deload.map { $0 ? "Yes" : "No" })
        add("Nutrient key", nutrientID)
        add("Nutrient unit", nutrientUnit)
        add("Calories", kcal.map { "\($0.formatted()) kcal" })
        add("Protein", proteinG.map { "\($0.formatted()) g" })
        add("Carbohydrates", carbsG.map { "\($0.formatted()) g" })
        add("Fat", fatG.map { "\($0.formatted()) g" })
        for (id, amount) in (nutrientAmounts ?? [:]).sorted(by: { $0.key < $1.key }) {
            add(id, amount.formatted())
        }
        add("Photo estimate assumptions", photoAssumptions)
        add("Energy", energy.map { "\($0)/5" })
        add("Soreness", soreness.map { "\($0)/5" })
        add("Rest adjustment", seconds.map { "\($0.formatted(.number.sign(strategy: .always()))) seconds" })
        if kind == .logSet && useSetDefaults == true { rows.append("Use the logger values for omitted fields") }
        if kind == .logSet && useSetDefaults != true {
            rows.append(warmup == true ? "Warm-up set" : "Working set")
            rows.append(goodForm == false ? "Form flagged" : "Good form")
        } else if kind == .setWorkoutDefaults {
            add("Set type", warmup.map { $0 ? "Warm-up" : "Working set" })
            add("Form", goodForm.map { $0 ? "Good form" : "Flagged form" })
        }
        if permanent == true { rows.append("Also change future workouts") }
        if let restart { rows.append(restart ? "Restart at the first step" : "Resume at the current step") }
        if let fromFirst { rows.append(fromFirst ? "Project from step 1" : "Project from the current position") }
        if rows.isEmpty {
            return kind == .discardWorkout ? "The logged sets in the current draft will be removed." : ""
        }
        return rows.joined(separator: "\n")
    }
}

extension CoachScreen {
    var title: String {
        switch self {
        case .equipmentProfiles: "Equipment profiles"
        case .sessionEquipment: "Session equipment"
        case .superset: "Configure superset"
        case .providerManagement: "AI provider settings"
        case .profile: "Profile"
        case .connections: "Accounts & sync"
        case .dataFiles: "Data & files"
        case .programManager: "Manage programs"
        case .savedData: "Manage Saved Data"
        case .exerciseLibrary: "Exercise Library"
        case .editWorkoutLog: "Edit Workout Log"
        case .editMeasurement: "Edit Measurement"
        case .foodPhoto: "Food Photo"
        case .nutrients: "Tracked Nutrients"
        case .nutritionDefaults: "Daily nutrition defaults"
        case .plateCalculator: "Plate calculator"
        case .trainingPreferences: "Training preferences"
        case .today: "Today"
        case .cycle: "Program"
        case .history: "History"
        case .insights: "Progress"
        case .insight: "Insights chart"
        case .workout: "Active workout"
        case .projection: "Next four weeks"
        case .guide: "Training guide"
        case .measurements: "Body measurements"
        case .workoutDefaults: "Logging defaults"
        case .nutrition: "Nutrition log"
        case .programEditor: "Program editor"
        case .newProgram: "New program"
        case .addExercise: "Add exercise"
        case .swapExercise: "Swap exercise"
        case .fileFormats: "File formats"
        case .settings: "Settings"
        case .googleBackup: "Google backup"
        case .googleRestore: "Restore from Google"
        case .iCloudBackup: "iCloud backup"
        case .iCloudRestore: "Restore from iCloud"
        case .coachSettings: "Coach sharing and references"
        case .referenceNote: "Reference note"
        case .coachProvider: "AI provider"
        case .coachModelPicker: "Model picker"
        case .glossaryDetail: "Glossary term"
        case .recommendedReps: "Exercise reps"
        case .workoutVideos: "Video guides"
        case .calorieTarget: "Nutrition preferences"
        case .changeWorkout: "Change workout"
        case .returnToTraining: "Return to training"
        case .coach: "Coach"
        case .coachHistory: "Chat history"
        case .coachProposal: "Program suggestion"
        case .coachVideos: "Coach videos"
        case .addNutrition: "Add calories"
        case .editNutrition: "Edit calories"
        case .bodyTrends: "Measurement trends"
        case .workoutDetail: "Workout plan"
        case .historyDetail: "Logged workout"
        case .finishWorkout: "Finish workout"
        case .glossary: "Training glossary"
        case .exerciseVideo: "Exercise guide"
        case .exerciseDetails: "Exercise details"
        case .exerciseMuscles: "Muscles trained"
        }
    }
}

struct CoachActionConfirmation: View {
    let actions: [CoachAction]
    let perform: () async throws -> String
    private var destructive: Bool { actions.contains(where: \.destructive) }
    private var confirmTitle: String {
        if actions.count > 1 { return "Confirm \(actions.count) actions" }
        return destructive ? "Confirm removal" : "Confirm action"
    }
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                    Section {
                        Label(action.title, systemImage: action.symbol).font(.headline)
                        if !action.details.isEmpty { Text(action.details) }
                    }
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.circle").foregroundStyle(Palette.danger)
                }
                Section {
                    Button(confirmTitle, systemImage: destructive ? "trash" : "checkmark", role: destructive ? .destructive : nil) {
                        busy = true
                        error = nil
                        Task {
                            defer { busy = false }
                            do { _ = try await perform(); dismiss() }
                            catch { self.error = error.localizedDescription }
                        }
                    }
                    .buttonStyle(OutlineAction(color: destructive ? Palette.danger : Palette.accent))
                    .disabled(busy)
                    .listRowBackground(Color.clear)
                    if busy { ProgressView("Working…") }
                }
            }
            .workoutFormSurface()
            .navigationTitle(actions.count > 1 ? "Review actions" : "Review action")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) } }
        }
        .interactiveDismissDisabled(busy)
    }
}

struct CoachScreenView: View {
    let store: WorkoutStore
    let request: CoachNavigationRequest
    @Environment(\.dismiss) private var dismiss
    @State private var swapping: Exercise?
    private var screen: CoachScreen { request.screen }
    private var action: CoachAction { request.action }

    var body: some View {
        switch screen {
        case .equipmentProfiles: NavigationStack { EquipmentProfilesView(store: store) }
        case .sessionEquipment:
            NavigationStack {
                EquipmentSessionReview(store: store)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
        case .superset:
            if let exercise = try? action.supersetExercise(in: store.log) {
                SupersetEditor(store: store, exerciseID: exercise.id, initialAction: action)
            } else {
                SupersetExercisePicker(store: store)
            }
        case .providerManagement:
            NavigationStack {
                AIProviderSettings(store: store)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
        case .profile: NavigationStack { ProfileView(store:store) }
        case .connections: NavigationStack { SettingsView(store:store,page:.connections) }
        case .dataFiles: NavigationStack { SettingsView(store:store,page:.files) }
        case .programManager: NavigationStack { ProgramManagementView(store:store) }
        case .savedData: NavigationStack { SavedDataView(store: store).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }
        case .exerciseLibrary: NavigationStack { ExerciseLibraryView(store: store).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }
        case .editWorkoutLog:
            if let entry = store.log.visibleHistory.first(where: { $0.id == action.entryID }) {
                NavigationStack { HistoricalWorkoutEditor(store: store, entry: entry) }
            } else { unavailable("Choose a saved workout log.") }
        case .editMeasurement:
            if let metric = store.log.metrics.first(where: { $0.id == action.entryID && !$0.record.isDeleted }) {
                NavigationStack { MeasurementEditor(store: store, measurement: metric) }
            } else { unavailable("Choose a saved measurement.") }
        case .foodPhoto:
            NavigationStack {
                FoodPhotoView(store: store, date: (try? store.screenDate(action)) ?? .now) { entry in store.addCoachFoodPhoto(entry) }
            }
        case .nutrients:
            NavigationStack {
                NutrientCatalogView(store: store)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
        case .nutritionDefaults: NavigationStack { NutritionDefaultsView(store:store) }
        case .plateCalculator: PlateCalculatorView(store:store,targetKg:action.weightKg)
        case .trainingPreferences: NavigationStack { TrainingPreferencesView(store:store) }
        case .projection: ProjectionView(store: store, routeDate: action.day.flatMap { DayKey.date(from: $0) }, fromFirst: action.fromFirst)
        case .measurements: MeasureSheet(store: store, prefill: action)
        case .workoutDefaults:
            if let target = try? action.workoutDefaultsTarget(in: store.log),
               let (values, recovery) = try? action.defaultsDraft(for: target) {
                NavigationStack {
                    WorkoutDefaultsForm(title: target.title, values: values, recovery: recovery,
                                        includesRecovery: target.includesRecovery) { values, recovery in
                        var draft = store.log
                        try draft.saveInputDefaults(target, values: values, recovery: recovery)
                        guard store.commit(draft) else { throw FileFormatError.message("Couldn’t save logging defaults.") }
                    }
                }
            } else { unavailable("Choose an active workout or a workout step.") }
        case .insight:
            if let insight = action.insight {
                let lift = insight == .liftProgress ? (try? CoachInsights.selectedOption(action.exercise, log: store.log))?.id.uuidString : action.exercise
                WorkoutInsightDetail(store: store, insight: insight, lift: lift,
                                     metric: action.strengthMetric ?? .estimatedMax,
                                     day: action.day.flatMap { DayKey.date(from: $0) })
            } else { unavailable("Choose an Insights chart.") }
        case .bodyTrends:
            WorkoutPageSheet(title: screen.title) {
                BodyMetricsView(store: store, metric: (try? store.bodyTrendMetric(action)) ?? .weight)
            }
        case .nutrition: NutritionDayView(store: store, initialDate: (try? store.screenDate(action)) ?? .now)
        case .addNutrition:
            NutritionForm(store: store, initialDate: (try? store.screenDate(action)) ?? .now, prefill: action)
        case .editNutrition:
            if let entry = store.log.nutritionEntries?.first(where: { $0.id == action.entryID }) {
                NutritionForm(store: store, existing: entry, prefill: action)
            } else { unavailable("That entry is no longer available.") }
        case .programEditor:
            if let target = try? store.programEditorTarget(action) {
                ProgramEditor(program: target.program, store: store, path: target.path)
            } else { unavailable("That program, step, or exercise is no longer available.") }
        case .newProgram:
            let program = ProgramEditor.newDraft()
            ProgramEditor(program: renamed(program, to: action.name), store: store, mode: .create)
        case .addExercise:
            AddExerciseView(store: store, initialSearch: action.exercise ?? "") { _ in }
        case .exerciseDetails:
            if let exercise = try? action.exerciseDraft(in: store.log) {
                NavigationStack {
                    AddExerciseForm(exercise: exercise, store: store, permanent: action.permanent ?? false) { _ in dismiss() }
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                }
            } else { unavailable("Choose a valid exercise prescription.") }
        case .exerciseMuscles:
            if let target = try? action.muscleEditorTarget(in: store.log) {
                MusclePicker(exercise: target.exercise, store: store, sessionID: target.historyID, initialMuscles: action.muscles)
            } else { unavailable("That exercise is no longer available.") }
        case .swapExercise:
            if let exercise = try? store.screenExercise(action) {
                SwapExerciseView(exercise: exercise, store: store, prefill: action) {}
            } else if let workout = store.log.active {
                NavigationStack {
                    List(workout.session.exercises) { exercise in
                        Button(exercise.name) { swapping = exercise }
                            .disabled(!workout.visibleSets(for: exercise).isEmpty)
                    }
                    .workoutFormSurface()
                    .navigationTitle(screen.title)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                    .sheet(item: $swapping) { exercise in SwapExerciseView(exercise: exercise, store: store, prefill: action) {} }
                }
            } else { unavailable("Start a workout before swapping an exercise.") }
        case .returnToTraining:
            TrainingGapSheet(store: store, programID: store.log.program.id, suggestedRestart: action.restart,
                             start: action.startAfterGap ?? true)
        case .finishWorkout:
            if let entry = store.log.active {
                FinishWorkoutSheet(store: store, entry: entry, prefill: action) { dismiss() }
            } else { unavailable("There is no active workout.") }
        case .fileFormats:
            NavigationStack {
                FileFormatsView(format: action.format.flatMap { try? ExportFormat(coachFormat: $0) } ?? .program).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
        case .settings: NavigationStack { SettingsView(store:store) }
        case .googleBackup, .googleRestore, .iCloudBackup, .iCloudRestore:
            NavigationStack { SettingsView(store:store,coachBackup:screen,page:.connections) }
        case .coachSettings:
            NavigationStack {
                AIProviderSettings(store: store, showProviders: false)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
        case .coachProvider, .coachModelPicker:
            if let provider = try? action.existingCoachProvider(in: store.log) {
                AIProviderForm(store: store, provider: provider, modelOnly: true, initialModel: action.model,
                               opensModelPicker: screen == .coachModelPicker, initialSearch: action.label ?? "",
                               showAllModels: action.showAllModels ?? false)
            } else { unavailable("That provider is no longer configured.") }
        case .glossaryDetail:
            if let entry = try? store.glossaryDetail(action) { GlossaryDetail(entry: entry) }
            else { unavailable("That term is no longer available.") }
        case .referenceNote:
            if let note = try? store.referenceNoteDraft(action) { ReferenceNoteForm(store: store, note: note) }
            else { unavailable("That reference note is no longer available.") }
        case .recommendedReps:
            if let target = try? store.programEditorTarget(action) {
                ProgramEditor(program:target.program,store:store,path:target.path)
            } else { unavailable("Choose a program and workout to edit exercise reps.") }
        case .workoutVideos: WorkoutVideoGuide(store: store, canEditKey: false)
        case .exerciseVideo:
            if let name = CoachVideoResults.match(action.exercise, to: store.log.videoExerciseNames) {
                if let video = store.log.video(for: name) { WorkoutGuidePlayback(exercise: name, video: video) }
                else { WorkoutVideoGuide(store: store, exercise: name, canEditKey: false) }
            } else { unavailable("Choose a saved exercise for the video guide.") }
        case .calorieTarget:
            NavigationStack {
                NutritionSettings(store: store).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
        case .changeWorkout:
            let step = (try? action.scheduleStep(in: store.log.program)).map { store.log.program.steps[$0].id }
            DayWorkoutPicker(store: store, date: (try? store.screenDate(action, futureAllowed: true)) ?? .now, suggestedStep: step)
        case .coachHistory: CoachHistoryScreen(store: store)
        case .coachProposal:
            if let proposal = try? store.coachWorkspace.proposalMessage(originID: request.messageID, selector: action.entryID) {
                ProposalReview(store: store, message: proposal)
            } else { unavailable("This chat has no pending program suggestion.") }
        case .coachVideos: CoachVideoPanel(store: store)
        case .glossary:
            WorkoutPageSheet(title: screen.title) {
                GlossaryView(initialSearch: action.name ?? "")
            }
        case .today, .cycle, .history, .insights, .coach, .workout, .guide, .workoutDetail, .historyDetail:
            unavailable("Open this screen from the tab bar.")
        }
    }

    private func renamed(_ program: Program, to name: String?) -> Program {
        var copy = program
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { copy.name = name }
        return copy
    }

    private func unavailable(_ message: String) -> some View {
        WorkoutPageSheet(title: screen.title) {
            Text(message)
        }
    }
}
#endif
