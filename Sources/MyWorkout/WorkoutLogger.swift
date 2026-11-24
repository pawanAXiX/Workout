#if os(iOS)
import WorkoutCore
import SwiftUI

struct WorkoutLogger: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Field?
    @State private var selected: String?
    @State private var weight = ""
    @State private var reps = ""
    @State private var rir = 2
    @State private var goodForm = true
    @State private var warmup = false
    @State private var warmupBase: Double?
    @State private var swapExercise: Exercise?
    @State private var showError = false
    @State private var showFinish = false
    @State private var addExercise = false
    @State private var optionsExpanded = false
    @State private var confirmDiscard = false

    private enum Field { case weight, reps }
    let store: WorkoutStore

    var body: some View {
        Group {
            if let entry = store.log.active {
                logger(entry)
            } else {
                Palette.paper.ignoresSafeArea()
            }
        }
        .onAppear {
            if let entry = store.log.active, let exercise = nextExercise(in: entry) {
                select(exercise, entry: entry)
            }
        }
        .sheet(item: $swapExercise) { exercise in
            SwapExerciseView(exercise: exercise, store: store) {
                if let entry = store.log.active, let updated = entry.session.exercises.first(where: { $0.id == exercise.id }) {
                    select(updated, entry: entry)
                }
            }
        }
        .sheet(isPresented: $addExercise) {
            AddExerciseView(store: store) { id in
                if let entry = store.log.active, let exercise = entry.session.exercises.first(where: { $0.id == id }) {
                    select(exercise, entry: entry)
                }
            }
        }
        .sheet(isPresented: $showFinish) {
            if let entry = store.log.active {
                FinishWorkoutSheet(store: store, entry: entry) { dismiss() }
            }
        }
        .sensoryFeedback(.success, trigger: store.log.active?.setCount) { old, new in
            (new ?? 0) > (old ?? 0)
        }
        .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard workout", role: .destructive) {
                store.update { $0.discard() }
                if store.log.active == nil { dismiss() }
            }
        } message: {
            Text("Your logged sets for this session will be deleted and this step will stay next in the cycle.")
        }
    }

    private func logger(_ entry: WorkoutEntry) -> some View {
        ScrollViewReader { proxy in
            Page {
                VStack(alignment: .leading, spacing: 8) {
                    Text(entry.session.focus).font(.subheadline.weight(.semibold))
                    ProgressView(value: Double(entry.requiredSetsLogged), total: Double(entry.session.setCount))
                        .tint(Palette.accent)
                        .accessibilityLabel("Workout progress")
                    HStack {
                        Text("\(entry.requiredSetsLogged) of \(entry.session.setCount) planned sets")
                            .font(.caption.monospacedDigit()).foregroundStyle(Palette.muted)
                        GlossaryInfo(id: "workingset")
                    }
                }
                .padding(14)
                .background(Palette.lilac, in: .rect(cornerRadius: 16))

                if entry.isDeload {
                    HStack {
                        Label("Deload session", systemImage: "leaf").font(.subheadline.bold())
                        GlossaryInfo(id: "deload")
                    }
                }
                if let note = entry.session.note {
                    Text(note).font(.subheadline).foregroundStyle(Palette.muted)
                }

                VStack(spacing: 9) {
                    ForEach(entry.session.exercises) { exercise in
                        exerciseCard(exercise, entry: entry)
                            .id(exercise.id)
                    }
                }

                Button("Add exercise", systemImage: "plus") { addExercise = true }
                    .buttonStyle(.bordered)
                if entry.requiredSetsLogged > 0 && !entry.isDeload {
                    optionalCore(entry)
                }

                Button("Discard workout", role: .destructive) {
                    focused = nil
                    confirmDiscard = true
                }
                .font(.subheadline.weight(.semibold))
                .padding(.vertical, 7)
            }
            .onChange(of: selected) { _, next in
                guard let next else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                    proxy.scrollTo(next, anchor: .top)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                GlassDock {
                    HStack(spacing: 12) {
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.down").frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Close and keep workout")
                        Text(entry.session.name).font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 5)
                        Button("Finish") {
                            focused = nil
                            showFinish = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.accent)
                        .disabled(entry.requiredSetsLogged == 0)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                }
                .padding(.horizontal, 16).padding(.vertical, 5)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if focused == nil, let deadline = store.log.restDeadline {
                    RestTimer(deadline: deadline, store: store)
                }
            }
        }
    }

    @ViewBuilder
    private func optionalCore(_ entry: WorkoutEntry) -> some View {
        let available = TrainingPlan.optionalCore.filter { option in
            !entry.session.exercises.contains { !option.keys.isDisjoint(with: $0.keys) }
        }
        let count = store.log.coreSessionsInCycle
        if !available.isEmpty && count < 2 {
            Menu {
                ForEach(available) { exercise in
                    Button("\(exercise.name) · \(exercise.target)") {
                        if store.update({ $0.addCore(exercise) }), let active = store.log.active,
                           active.session.exercises.contains(where: { $0.id == exercise.id }) {
                            select(exercise, entry: active)
                        }
                    }
                }
            } label: {
                Label("Add optional core · \(count)/2 sessions", systemImage: "plus.circle")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
        }
    }

    private func exerciseCard(_ exercise: Exercise, entry: WorkoutEntry) -> some View {
        let saved = entry.visibleSets(for: exercise)
        let working = entry.workingSets(for: exercise)
        let complete = working.count == exercise.sets
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                focused = nil
                if selected == exercise.id {
                    selected = nil
                } else {
                    select(exercise, entry: entry)
                }
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: complete ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(complete ? Palette.ink : Palette.muted)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(exercise.name).font(.headline)
                        ExerciseMuscles(exercise: exercise)
                        if exercise.isExtra == true { Text("Extra").font(.caption.weight(.bold)).foregroundStyle(Palette.accent) }
                        Text(exercise.target).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 4)
                    Text("\(working.count)/\(exercise.sets)")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .accessibilityLabel("\(working.count) of \(exercise.sets) sets")
                    Image(systemName: selected == exercise.id ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 13)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            if ExerciseCatalog.muscleCaption(for: exercise) == nil {
                ExerciseMuscles(exercise: exercise, store: store, sessionID: entry.session.id)
                    .padding(.leading, 35).padding(.bottom, 8)
            }

            if selected == exercise.id {
                Divider().overlay(Palette.rule)
                VStack(alignment: .leading, spacing: 10) {
                    let progression = store.log.progression(for: exercise, deload: entry.isDeload)
                    if !progression.previous.isEmpty {
                        Text("Last logged: \(progression.previousExercise ?? exercise.name)")
                            .font(.caption.weight(.bold))
                        if !complete && progression.previous.indices.contains(working.count) {
                            Text("Set \(working.count + 1) last time: \(setSummary(progression.previous[working.count], perLeg: exercise.perLeg))")
                                .font(.caption).foregroundStyle(Palette.muted)
                        } else {
                            Text(progression.previous.map { setSummary($0, perLeg: exercise.perLeg) }.joined(separator: " / "))
                                .font(.caption).foregroundStyle(Palette.muted)
                        }
                    }
                    if let message = progression.message {
                        Text(message).font(.caption.weight(.medium)).foregroundStyle(Palette.muted)
                    }
                    if working.count >= 2 && working.allSatisfy({ $0.rir == 0 }) {
                        Label("You’ve hit failure on every set. Leave 1–3 reps in reserve on the next set.", systemImage: "gauge.with.dots.needle.33percent")
                            .font(.caption).foregroundStyle(Palette.muted)
                    }
                    if saved.isEmpty {
                        Button("Swap exercise", systemImage: "arrow.left.arrow.right") {
                            focused = nil
                            swapExercise = exercise
                        }
                        .font(.subheadline.weight(.semibold))
                    }

                    ForEach(saved.indices, id: \.self) { index in
                        HStack {
                            Text(saved[index].isWarmup ? "Warm-up" : "Set \(saved[0...index].filter { !$0.isWarmup }.count)").fontWeight(.semibold)
                            Spacer(minLength: 5)
                            Text(setSummary(saved[index], perLeg: exercise.perLeg)).monospacedDigit()
                        }
                        .font(.subheadline)
                    }

                    if !complete {
                        let lastTarget = progression.targets.indices.contains(working.count)
                            ? progression.targets[working.count].weight : nil
                        let warmups = store.log.warmupTargets(for: exercise, load: warmupBase ?? lastTarget ?? parseWeight())
                        let warmupIndex = saved.filter(\.isWarmup).count
                        if working.isEmpty && warmups.indices.contains(warmupIndex) {
                            let target = warmups[warmupIndex]
                            Button("Use warm-up \(warmupIndex + 1): \(target.reps) reps at \(target.weight?.formatted() ?? "0") kg",
                                   systemImage: "flame") {
                                warmupBase = warmupBase ?? lastTarget ?? parseWeight()
                                warmup = true
                                weight = target.weight?.formatted(.number.grouping(.never)) ?? ""
                                reps = String(target.reps)
                            }
                            .font(.subheadline.weight(.semibold))
                        } else if working.isEmpty && exercise.category == .compound && warmups.isEmpty {
                            Text("Enter your intended working weight to see lighter warm-up sets.")
                                .font(.caption).foregroundStyle(Palette.muted)
                        }
                        setEntry(exercise, number: working.count + 1)
                        DisclosureGroup("Set options", isExpanded: $optionsExpanded) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Set types and effort").font(.caption)
                                    GlossaryInfo(id: "warmup")
                                    GlossaryInfo(id: "goodform")
                                    GlossaryInfo(id: "perleg")
                                }
                                Toggle("Warm-up set", isOn: $warmup)
                                if !warmup {
                                    HStack {
                                        Text("Reps in reserve").font(.caption).foregroundStyle(Palette.muted)
                                        GlossaryInfo(id: "rir")
                                    }
                                    Picker("Reps in reserve", selection: $rir) {
                                        Text("0").tag(0)
                                        Text("1").tag(1)
                                        Text("2").tag(2)
                                        Text("3+").tag(3)
                                    }.pickerStyle(.segmented)
                                    Toggle("Good form", isOn: $goodForm)
                                }
                            }.padding(.top, 6)
                        }
                        .font(.subheadline)
                    }

                    if !saved.isEmpty {
                        Button("Undo last set") {
                            focused = nil
                            store.update { $0.undoSet(for: exercise.id) }
                            if let updated = store.log.active { select(exercise, entry: updated) }
                        }
                        .font(.caption.weight(.bold))
                        .padding(.vertical, 7)
                    }
                }
                .padding(.vertical, 12)
            }
        }
        .padding(.horizontal, 13)
        .background(Palette.surface, in: .rect(cornerRadius: 15))
        .overlay {
            if selected == exercise.id {
                RoundedRectangle(cornerRadius: 15).strokeBorder(Palette.lilac, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func setEntry(_ exercise: Exercise, number: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(warmup ? "Warm-up" : "Set \(number)").font(.subheadline.weight(.bold))
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 8) {
                    weightAndReps(exercise)
                    Button { logSet(for: exercise) } label: {
                        Image(systemName: "checkmark").font(.headline).frame(width: 48, height: 46)
                    }
                    .buttonStyle(SetCheckButton())
                    .accessibilityLabel(warmup ? "Log warm-up" : "Log set \(number)")
                }
                VStack(alignment: .leading, spacing: 8) {
                    weightAndReps(exercise)
                    Button(warmup ? "Log warm-up" : "Log set \(number)", systemImage: "checkmark") {
                        logSet(for: exercise)
                    }
                    .buttonStyle(PrimaryButton(color: Palette.accent, foreground: Palette.paper))
                }
            }
            if showError {
                Text("Enter whole reps and a valid weight, or leave weight blank.")
                    .font(.caption).foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder
    private func weightAndReps(_ exercise: Exercise) -> some View {
        input("Weight (kg)", prompt: "Optional", value: $weight, field: .weight)
        input(exercise.perLeg ? "Reps per leg" : "Reps", prompt: "\(exercise.low)", value: $reps, field: .reps)
    }

    private func input(_ label: String, prompt: String, value: Binding<String>, field: Field) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
            TextField(label, text: value, prompt: Text(prompt))
                .accessibilityLabel(label)
                .keyboardType(field == .weight ? .decimalPad : .numberPad)
                .focused($focused, equals: field)
                .font(.body.monospacedDigit())
                .padding(10)
                .frame(minHeight: 44)
                .background(Palette.paper, in: .rect(cornerRadius: 9))
        }
    }

    private func select(_ exercise: Exercise, entry: WorkoutEntry) {
        if selected != exercise.id {
            warmupBase = nil
            optionsExpanded = false
        }
        selected = exercise.id
        showError = false
        warmup = false
        rir = 2
        goodForm = true
        let progression = store.log.progression(for: exercise, deload: entry.isDeload)
        let current = entry.workingSets(for: exercise)
        let target = progression.targets.indices.contains(current.count) ? progression.targets[current.count] : nil
        let load = current.last?.weight ?? warmupBase ?? target?.weight
        weight = load?.formatted(.number.grouping(.never).precision(.fractionLength(0...2))) ?? ""
        reps = String(target?.reps ?? exercise.low)
    }

    private func nextExercise(in entry: WorkoutEntry) -> Exercise? {
        entry.session.exercises.first { entry.workingSets(for: $0).count < $0.sets }
    }

    private func parseWeight() -> Double? {
        Double(weight.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    private func logSet(for exercise: Exercise) {
        let weightText = weight.trimmingCharacters(in: .whitespaces)
        let amount = parseWeight()
        guard let count = Int(reps.trimmingCharacters(in: .whitespaces)), (1...999).contains(count),
              weightText.isEmpty || (amount.map { $0.isFinite && (0...10_000).contains($0) } ?? false) else {
            showError = true
            return
        }
        focused = nil
        let set = WorkingSet(reps: count, weight: amount, rir: warmup ? nil : rir, isWarmup: warmup, goodForm: goodForm)
        guard store.update({ $0.record(set, for: exercise.id, at: .now) }) else { return }
        if !warmup { warmupBase = nil }
        guard let updated = store.log.active else { return }
        if updated.workingSets(for: exercise).count < exercise.sets {
            select(exercise, entry: updated)
        } else if let next = nextExercise(in: updated) {
            select(next, entry: updated)
        } else {
            selected = nil
        }
    }

}

private struct SetCheckButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Palette.paper)
            .background(Palette.accent.opacity(configuration.isPressed ? 0.74 : 1), in: .rect(cornerRadius: 11))
    }
}

private struct FinishWorkoutSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    let entry: WorkoutEntry
    let onFinish: () -> Void
    @State private var energy = 0
    @State private var soreness = 0
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Planned sets logged", value: "\(entry.requiredSetsLogged)/\(entry.session.setCount)")
                    if entry.requiredSetsLogged < entry.session.setCount {
                        Text("Finishing early saves your logged sets and moves the cycle forward.")
                            .font(.footnote).foregroundStyle(Palette.muted)
                    }
                }
                Section("Recovery check-in") {
                    rating("Energy", detail: "1 = very low · 5 = very high", value: $energy)
                    rating("Soreness", detail: "1 = none · 5 = very sore", value: $soreness)
                }
                if let saveError { Text(saveError).foregroundStyle(.red) }
                Button("Save workout", systemImage: "checkmark") {
                    let saved = store.update { log in
                        log.noteRecovery(energy: energy == 0 ? nil : energy, soreness: soreness == 0 ? nil : soreness)
                        log.finish()
                    }
                    if saved && store.log.active == nil {
                        onFinish()
                    } else {
                        saveError = store.error ?? "The workout could not be saved."
                        store.error = nil
                    }
                }
                .fontWeight(.bold)
            }
            .navigationTitle("Finish workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Back") { dismiss() } }
            }
        }
    }

    private func rating(_ title: String, detail: String, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold))
            Picker(title, selection: value) {
                Text("Skip").tag(0)
                ForEach(1...5, id: \.self) { Text(String($0)).tag($0) }
            }.pickerStyle(.segmented)
            Text(detail).font(.caption).foregroundStyle(Palette.muted)
        }
    }
}

private struct RestTimer: View {
    let deadline: Date
    let store: WorkoutStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = max(0, Int(ceil(deadline.timeIntervalSince(context.date))))
            ViewThatFits(in: .horizontal) {
                HStack {
                    timerLabel(seconds)
                    Spacer(minLength: 9)
                    controls(seconds)
                }
                VStack(alignment: .leading, spacing: 5) {
                    timerLabel(seconds)
                    HStack {
                        Spacer()
                        controls(seconds)
                    }
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 17)
            .padding(.vertical, 7)
            .background {
                GlassDock { Color.clear }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 5)
            .sensoryFeedback(.success, trigger: seconds == 0) { _, finished in finished }
        }
    }

    private func timerLabel(_ seconds: Int) -> some View {
        let time = "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
        return Label(seconds == 0 ? "Rest complete" : "Rest \(time)", systemImage: "timer")
            .monospacedDigit()
            .fixedSize()
    }

    private func controls(_ seconds: Int) -> some View {
        HStack(spacing: 3) {
            if seconds > 0 {
                Button("−15s") { store.update { $0.adjustRest(by: -15, at: .now) } }
                    .accessibilityLabel("Subtract 15 seconds")
                Button("+15s") { store.update { $0.adjustRest(by: 15, at: .now) } }
                    .accessibilityLabel("Add 15 seconds")
            }
            Button(seconds == 0 ? "Done" : "Skip") { store.update { $0.stopRest() } }
        }
        .buttonStyle(TimerButton())
        .fixedSize()
    }
}

private struct TimerButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minWidth: 44, minHeight: 44)
            .padding(.horizontal, 3)
            .background(Palette.surface.opacity(configuration.isPressed ? 0.55 : 0.92), in: .rect(cornerRadius: 9))
    }
}
#endif
