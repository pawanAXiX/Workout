#if os(iOS)
import SwiftUI
import WorkoutCore

struct EquipmentProfileChip: View {
    let store: WorkoutStore
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Image(systemName: "dumbbell")
                Text(store.log.selectedEquipmentProfile?.name ?? "All equipment")
                Spacer()
                Text("Change").font(.caption.weight(.semibold))
                Image(systemName: "chevron.down").font(.caption.weight(.bold))
            }.font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 44)
                .background(Palette.surface, in: .capsule)
        }.buttonStyle(.plain)
            .accessibilityLabel("Equipment: \(store.log.selectedEquipmentProfile?.name ?? "All equipment"). Change location")
    }
}

struct EquipmentProfilesView: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    @State private var editing: EquipmentProfile?
    @State private var deleting: EquipmentProfile?
    var body: some View {
        List {
            Section {
                Button {
                    save { try $0.selectEquipmentProfile(nil) }
                } label: { selectionLabel("All equipment", selected: store.log.selectedEquipmentProfile == nil) }
                ForEach(store.log.equipmentProfiles) { profile in
                    HStack {
                        Button {
                            save { try $0.selectEquipmentProfile(profile.id) }
                        } label: {
                            selectionLabel(profile.name, selected: store.log.selectedEquipmentProfile?.id == profile.id,
                                           detail: profile.equipment.map(\.rawValue).joined(separator: ", "))
                        }
                        Menu {
                            Button("Edit Profile", systemImage: "pencil") { editing = profile }
                            Button("Delete Profile", systemImage: "trash", role: .destructive) { deleting = profile }
                        } label: { Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44) }
                            .accessibilityLabel("Options for \(profile.name)")
                    }
                }
            } header: { Text("Where are you training?") } footer: {
                Text("Choose a location to filter exercise swaps. Your saved programs and logged sets stay as recorded. Equipment categories don't guarantee a particular machine or attachment.")
            }
            if let profile = store.log.selectedEquipmentProfile {
                Section("Available at \(profile.name)") {
                    Text(profile.equipment.map(\.rawValue).joined(separator: ", "))
                        .font(.subheadline).foregroundStyle(Palette.muted)
                    if store.log.active != nil {
                        NavigationLink("Review session substitutions") { EquipmentSessionReview(store: store) }
                    } else {
                        Text("Start a workout, then open Workout options → Equipment to review substitutions before logging your sets.")
                            .font(.footnote).foregroundStyle(Palette.muted)
                    }
                }
            }
            Section("Add a location") {
                ForEach(EquipmentProfile.templates) { template in
                    Button("Add \(template.name)", systemImage: "plus") { editing = template }
                }
                Button("Custom location", systemImage: "plus.circle") {
                    editing = EquipmentProfile(name: "", equipment: [.bodyweight])
                }
            }
        }
        .workoutFormSurface()
        .navigationTitle("Equipment")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .navigationDestination(item: $editing) { profile in EquipmentProfileEditor(store: store, profile: profile) }
        .confirmationDialog("Delete equipment profile?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            if let profile = deleting {
                Button("Delete \(profile.name)", role: .destructive) { save { $0.removeEquipmentProfile(profile.id) }; deleting = nil }
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: { Text("Workouts and programs are kept. You can recreate this profile later.") }
    }
    private func selectionLabel(_ name: String, selected: Bool, detail: String? = nil) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).foregroundStyle(Palette.ink)
                if let detail, !detail.isEmpty {
                    Text(detail).font(.footnote).foregroundStyle(Palette.muted)
                }
            }
            Spacer()
            Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundStyle(selected ? Palette.accent : Palette.muted)
        }.frame(minHeight: 44).contentShape(.rect)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([name, detail].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func save(_ change: (inout TrainingLog) throws -> Void) {
        do { var log = store.log; try change(&log); _ = store.commit(log) }
        catch { store.error = error.localizedDescription }
    }
}

private struct EquipmentProfileEditor: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    @State var profile: EquipmentProfile
    @State private var failure: String?
    @State private var inventory = EquipmentLoadInventory()
    @State private var bar = ""
    @State private var plates = ""
    @State private var dumbbells = ""
    @State private var machines = ""
    @State private var cables = ""
    @State private var kettlebells = ""
    @State private var initialized = false
    var body: some View {
        Form {
            Section("Location") { WorkoutTextField(title: "Profile Name", text: $profile.name) }
            Section("Equipment") {
                ForEach(TrainingEquipment.allCases, id: \.self) { item in
                    Toggle(item.rawValue, isOn: Binding(get: { profile.equipment.contains(item) }, set: { enabled in
                        profile.equipment.removeAll { $0 == item }
                        if enabled { profile.equipment.append(item) }
                    }))
                }
            }
            Section("Available loads (kg)") {
                WorkoutTextField(title: "Bar weight", text: $bar, prompt: "20", keyboard: .decimalPad)
                WorkoutTextField(title: "Plate sizes per side", text: $plates, prompt: "e.g. 5, 7.5, 10")
                WorkoutTextField(title: "Dumbbell weights", text: $dumbbells, prompt: "e.g. 5, 7.5, 10")
                WorkoutTextField(title: "Machine stack weights", text: $machines, prompt: "e.g. 5, 7.5, 10")
                WorkoutTextField(title: "Cable stack weights", text: $cables, prompt: "e.g. 5, 7.5, 10")
                WorkoutTextField(title: "Kettlebell weights", text: $kettlebells, prompt: "e.g. 5, 7.5, 10")
                Text("Separate sizes with commas and use decimal points. Leave unknown loads blank. Plates assume matching pairs; actual stacks may differ by exercise.")
                    .font(.footnote).foregroundStyle(Palette.muted)
            }
            if let failure { WorkoutIssue(message: failure) }
        }
        .workoutFormSurface()
        .onAppear {
            guard !initialized else { return }
            initialized = true
            inventory = profile.loadInventory ?? EquipmentLoadInventory()
            bar = String(inventory.barKg)
            plates = inventory.platesKg.map { String($0) }.joined(separator: ", ")
            dumbbells = inventory.dumbbellsKg.map { String($0) }.joined(separator: ", ")
            machines = inventory.machinesKg.map { String($0) }.joined(separator: ", ")
            cables = inventory.cablesKg.map { String($0) }.joined(separator: ", ")
            kettlebells = inventory.kettlebellsKg.map { String($0) }.joined(separator: ", ")
        }
        .navigationTitle("Edit equipment")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    do {
                        profile.name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        func loads(_ text: String) throws -> [Double] {
                            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [] }
                            return try text.components(separatedBy: ",").map {
                                guard let value = Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                                    throw FileFormatError.message("Enter valid comma-separated kilogram values.")
                                }
                                return value
                            }
                        }
                        guard let barWeight = Double(bar) else { throw FileFormatError.message("Enter a valid bar weight.") }
                        inventory.barKg = barWeight
                        inventory.platesKg = try loads(plates)
                        inventory.dumbbellsKg = try loads(dumbbells)
                        inventory.machinesKg = try loads(machines)
                        inventory.cablesKg = try loads(cables)
                        inventory.kettlebellsKg = try loads(kettlebells)
                        guard inventory.isValid else { throw FileFormatError.message("Check load ranges and remove duplicate values.") }
                        profile.loadInventory = inventory
                        var log = store.log
                        try log.saveEquipmentProfile(profile)
                        if store.commit(log) { dismiss() }
                        else { failure = store.error }
                    } catch { failure = error.localizedDescription }
                }.disabled(!profile.isValid)
            }
        }
    }
}

/// Each substitution is explicit and session-only; exercises with logged sets are protected.
struct EquipmentSessionReview: View {
    let store: WorkoutStore
    @State private var swapping: Exercise?
    var body: some View {
        List {
            if let entry = store.log.active, let profile = store.log.selectedEquipmentProfile {
                Section {
                    Text("Review \(entry.session.name) for \(profile.name). Choose each replacement before you train. Swaps affect this session only.")
                }
                ForEach(entry.session.exercises) { exercise in
                    let status = ExerciseEquipment.compatibility(exercise, profile: profile)
                    VStack(alignment: .leading, spacing: 8) {
                        Label(exercise.name, systemImage: status == .available ? "checkmark.circle" : "questionmark.circle")
                            .font(.headline)
                        Text(status == .available ? "Equipment available" : (status == .unknown ? "Check the equipment needed for this movement" : "Equipment unavailable here"))
                            .font(.subheadline).foregroundStyle(Palette.muted)
                        if status != .available {
                            if entry.visibleSets(for: exercise).isEmpty {
                                Button("Choose replacement", systemImage: "arrow.left.arrow.right") { swapping = exercise }
                                    .frame(minHeight: 44)
                            } else {
                                Text("Already logged. Keep this exercise to preserve your sets.").font(.caption).foregroundStyle(Palette.muted)
                            }
                        }
                    }.padding(.vertical, 4)
                }
            } else {
                Text("Select an equipment profile and start a workout to review substitutions.")
            }
        }
        .workoutFormSurface().navigationTitle("Session equipment").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: Binding(get: { swapping != nil }, set: { if !$0 { swapping = nil } })) {
            if let exercise = swapping {
                SwapExerciseView(exercise: exercise, store: store, embedded: true) {}
            }
        }
    }
}
#endif
