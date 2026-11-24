#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import WorkoutCore

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore

    @State private var edit: Program?
    @State private var importMode: ImportMode?
    @State private var showImporter = false
    @State private var showExporter = false
    @State private var export: ExportDocument?
    @State private var exportType = UTType.json
    @State private var exportName = "My Workout"
    @State private var pendingRestore: TrainingLog?
    @State private var showRestore = false
    @State private var deleteCloud = false
    @State private var csvPreview: CSVImportPreview?
    @State private var csvData: Data?
    @State private var showCSV = false

    private enum ImportMode { case program, backup, historyCSV }

    var body: some View {
        NavigationStack {
            Form {
                programSection
                workoutSection
                Section { NavigationLink("AI Coach") { AIProviderSettings(store: store) } }
                Section { NavigationLink("Nutrition") { NutritionSettings(store: store) } }
                exportSection
                GoogleBackupView(store: store)
                cloudSection
                systemSection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .sheet(item: $edit) { ProgramEditor(program: $0, store: store) }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: importMode == .historyCSV ? [.commaSeparatedText, .plainText] : [.json]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let length = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard length <= 50_000_000 else { throw CocoaError(.fileReadTooLarge) }
                try read(Data(contentsOf: url))
            } catch { store.error = "Couldn’t import this file. \(error.localizedDescription)" }
        }
        .fileExporter(isPresented: $showExporter, document: export, contentType: exportType,
                      defaultFilename: exportName) { result in
            if case let .failure(error) = result { store.error = error.localizedDescription }
        }
        .sheet(isPresented: $showCSV) {
            Page {
                SheetHeader(title: "Import history", closeTitle: "Cancel")
                if let csvPreview {
                    Text("\(csvPreview.workouts) workouts, \(csvPreview.sets) sets will be added. \(csvPreview.duplicates) duplicate sets skipped.")
                    ForEach(csvPreview.warnings, id: \.self) { Text($0).font(.caption) }
                    ForEach(csvPreview.errors, id: \.self) { Text($0).foregroundStyle(.red).font(.subheadline) }
                    if csvPreview.errors.isEmpty, let csvData {
                        Button("Import") {
                            var errors: [String] = []
                            let saved = store.update { errors = $0.importHistoryCSV(csvData).errors }
                            if saved && errors.isEmpty { showCSV = false }
                            else if !errors.isEmpty { store.error = errors.joined(separator: "\n") }
                        }.buttonStyle(PrimaryButton())
                    }
                }
            }
        }
        .confirmationDialog("Replace your local workout data?", isPresented: $showRestore, titleVisibility: .visible) {
            Button("Restore backup", role: .destructive) {
                if let data = pendingRestore { store.restore(data) }
                pendingRestore = nil
            }
            Button("Cancel", role: .cancel) { pendingRestore = nil }
        } message: {
            Text("Programs, cycle progress, workouts, and body metrics will be replaced by this backup.")
        }
        .confirmationDialog("Remove My Workout data from iCloud?", isPresented: $deleteCloud, titleVisibility: .visible) {
            Button("Delete iCloud backup", role: .destructive) { Task { await store.deleteCloudBackup(clearDevice: false) } }
            Button("Delete iCloud backup and clear this device", role: .destructive) {
                Task { await store.deleteCloudBackup(clearDevice: true) }
            }
        } message: {
            Text("This can’t be undone. Turn off sync on your other devices first so they don’t upload a new copy.")
        }
    }

    private var programSection: some View {
        Section {
            Picker("Active program", selection: Binding(
                get: { store.log.selectedProgramID },
                set: { id in store.update { $0.switchProgram(to: id) } }
            )) {
                ForEach(store.log.programs.filter { !$0.record.isDeleted }) { program in
                    Text(program.name).tag(program.id)
                }
            }
            .disabled(store.log.active != nil)
            Button("Edit program", systemImage: "slider.horizontal.3") { edit = store.log.program }
            Button("Duplicate program", systemImage: "plus.square.on.square") {
                let copy = store.log.program.copy(named: store.log.program.name + " copy")
                store.update { $0.saveProgram(copy); $0.switchProgram(to: copy.id) }
                edit = copy
            }
            Button("New program", systemImage: "plus") {
                edit = Program(name: "New program", steps: [
                    .init(id: 3, name: "Workout", focus: "", exercises: [.init("New exercise", 3, 8, 12)])
                ])
            }
            Button("Import program JSON", systemImage: "square.and.arrow.down") { pick(.program) }
            if let data = try? WorkoutExport.json(store.log.program) {
                ShareLink(item: SharedJSON(data: data, filename: "My Workout Program.json"), preview: SharePreview(store.log.program.name)) {
                    Label("Share program JSON", systemImage: "square.and.arrow.up")
                }
            }
        } header: {
            Text("Programs")
        } footer: {
            Text("Edits apply to future workouts. Your current workout and history keep their original prescriptions.")
        }
    }

    private var workoutSection: some View {
        Section {
            Toggle("Rest timer notifications", isOn: Binding(
                get: { store.log.notificationEnabled },
                set: { enabled in
                    if enabled { Task { await store.enableRestNotifications() } }
                    else { store.update { $0.notificationEnabled = false } }
                }
            ))
            Button("Start a deload week", systemImage: "leaf") { store.update { $0.startDeload(on: .now) } }
                .disabled(store.log.isDeloading(on: .now))
        } header: { Text("Training") }
    }

    private var exportSection: some View {
        Section {
            Button("Nutrition CSV") {
                output(.commaSeparatedText, name: "My Workout Nutrition") { WorkoutFiles.nutritionCSV(store.log) }
            }
            Button("Export workout history as CSV") {
                output(.commaSeparatedText, name: "My Workout History") { WorkoutExport.csv(store.log) }
            }
            Button("Export workout history as JSON") {
                output(.json, name: "My Workout History") { try WorkoutExport.json(store.log.visibleHistory) }
            }
            Button("Export workout history as PDF") {
                output(.pdf, name: "My Workout History") { WorkoutExport.pdf(store.log) }
            }
            Button("Save full backup") {
                output(.json, name: "My Workout Backup") { try WorkoutExport.json(store.log) }
            }
            Button("Restore full backup") { pick(.backup) }
            Button("Import history CSV") { pick(.historyCSV) }
            NavigationLink("File formats") { FileFormatsView() }
            if let data = try? WorkoutExport.json(store.log) {
                ShareLink(item: SharedJSON(data: data, filename: "My Workout Backup.json"),
                          preview: SharePreview("My Workout Backup")) {
                    Label("Share backup file", systemImage: "square.and.arrow.up")
                }
            }
        } header: { Text("Backups and exports") }
        footer: {
            Text("Full backups include training, measurements, nutrition and provider settings. Keys and chat history stay on this device. Use Google below for account backup, or share a backup file yourself.")
        }
    }

    private var cloudSection: some View {
        Section {
            if CloudBackup.containerID != nil {
                Toggle("Sync with iCloud", isOn: Binding(
                    get: { store.cloudEnabled },
                    set: { enabled in Task { await store.setCloudEnabled(enabled) } }
                ))
                .disabled(store.cloudBusy)
                if store.cloudEnabled {
                    Button("Sync now") { Task { await store.syncNow() } }
                        .disabled(store.cloudBusy)
                }
                Button("Restore from iCloud") {
                    Task {
                        do {
                            guard var backup = try await CloudBackup.fetch() else {
                                store.error = "There’s no My Workout backup in this iCloud account."
                                return
                            }
                            backup.metrics = store.log.metrics
                            backup.notificationEnabled = store.log.notificationEnabled
                            backup.healthEnabled = store.log.healthEnabled
                            backup.healthSynced = store.log.healthSynced
                            pendingRestore = backup
                            showRestore = true
                        } catch { store.error = error.localizedDescription }
                    }
                }.disabled(store.cloudBusy)
                if let status = store.cloudStatus { Text(status).font(.subheadline).foregroundStyle(.secondary) }
                Button("Delete iCloud data", role: .destructive) { deleteCloud = true }
                    .disabled(store.cloudBusy)
            } else {
                Text("Available in the natively signed build. A full local backup is available here.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        } header: { Text("iCloud") }
        footer: { Text("Syncs programs, cycle progress, and the workout log. Body measurements stay on your device and are included in full local backups.") }
    }

    private var systemSection: some View {
        Section("Apple devices") {
            if NativeConfiguration.enabled {
                Toggle("Save completed workouts to Apple Health", isOn: Binding(
                    get: { store.log.healthEnabled },
                    set: { enabled in
                        if enabled { Task { await store.enableHealth() } }
                        else { store.update { $0.healthEnabled = false } }
                    }
                ))
                Text("Add My Workout widgets and controls from iOS. Open My Workout on your paired Apple Watch to log sets.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("Widgets, Live Activities, Apple Health, and Apple Watch require a native install with the corresponding Apple capabilities.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func pick(_ mode: ImportMode) { importMode = mode; showImporter = true }

    private func read(_ data: Data) throws {
        let decoder = JSONDecoder()
        switch importMode {
        case .program:
            let program = try decoder.decode(Program.self, from: data)
            guard program.isValid else { throw CocoaError(.fileReadCorruptFile) }
            let copy = program.copy(named: program.name)
            store.update { $0.saveProgram(copy); $0.switchProgram(to: copy.id) }
        case .backup:
            let backup = try decoder.decode(TrainingLog.self, from: data)
            guard backup.isValid else { throw CocoaError(.fileReadCorruptFile) }
            pendingRestore = backup
            showRestore = true
        case .historyCSV:
            csvData = data
            csvPreview = WorkoutFiles.previewHistoryCSV(data, into: store.log)
            showCSV = true
        case nil: break
        }
    }

    private func output(_ type: UTType, name: String, data: () throws -> Data) {
        do {
            export = ExportDocument(data: try data())
            exportType = type
            exportName = name
            showExporter = true
        } catch { store.error = "Couldn’t export your data. \(error.localizedDescription)" }
    }
}
#endif
