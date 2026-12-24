#if os(iOS)
import SwiftUI
import WorkoutCore

struct AIProviderSettings: View {
    let store: WorkoutStore
    var showProviders = true
    @State private var editing: AIProvider?
    @State private var reference: CoachReference?
    @State private var removal: Removal?

    private enum Removal {
        case provider(AIProvider)
        case note(CoachReference)

        var title: String {
            switch self {
            case .provider(let provider): "Delete \(provider.name)?"
            case .note(let note): "Delete \(note.title)?"
            }
        }
    }

    var body: some View {
        List {
            if showProviders { providerSection }
            Section {
                let privacy = store.log.coachPrivacy ?? CoachPrivacy()
                privacyToggle("Workouts", icon: "dumbbell", value: privacy.workouts) { $0.workouts = $1 }
                privacyToggle("Body measurements", icon: "ruler", value: privacy.body) { $0.body = $1 }
                privacyToggle("Nutrition", icon: "fork.knife", value: privacy.nutrition) { $0.nutrition = $1 }
                privacyToggle("Program", icon: "list.bullet.rectangle", value: privacy.program) { $0.program = $1 }
                Text("My Workout sends the training details you enable here. Your provider receives its API key for authentication.")
                    .font(.footnote).foregroundStyle(.secondary)
                Text(ProtectedSecrets.shared.storageText).font(.caption).foregroundStyle(.secondary)
            } header: { Text("Data shared with the Coach") }
            Section {
                ForEach(store.log.coachReferences ?? []) { item in
                    Button { reference = item } label: {
                        HStack {
                            Text(item.title)
                            Spacer()
                            Text(item.enabled ? "Enabled" : "Disabled").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions(allowsFullSwipe: false) {
                        Button("Delete", role: .destructive) { removal = .note(item) }
                    }
                }
                Button("Add reference note") { reference = CoachReference(title: "", text: "") }
                Text("Paste a section from a book, article or program you trust.").font(.footnote).foregroundStyle(.secondary)
            } header: { Text("Reference notes") }
        }
        .workoutFormSurface()
        .navigationTitle("AI Coach")
        .sheet(item: $editing) { AIProviderForm(store: store, provider: $0) }
        .sheet(item: $reference) { ReferenceNoteForm(store: store, note: $0) }
        .confirmationDialog(
            removal?.title ?? "Delete?",
            isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
            titleVisibility: .visible,
            presenting: removal
        ) { removal in
            Button("Delete", role: .destructive) { delete(removal) }
            Button("Cancel", role: .cancel) {}
        } message: { removal in
            switch removal {
            case .provider:
                Text("This removes the provider and its saved API key from My Workout.")
            case .note:
                Text("Coach will no longer receive this reference note.")
            }
        }
    }

    private func delete(_ removal: Removal) {
        switch removal {
        case .provider(let provider):
            if store.update({ $0.deleteProvider(provider.id) }) {
                do { try ProtectedSecrets.shared.remove("ai.key.\(provider.id)") }
                catch { store.error = "The provider was deleted, but its stored key could not be removed." }
            }
        case .note(let note):
            store.update { $0.coachReferences?.removeAll { $0.id == note.id } }
        }
    }

    private var providerSection: some View {
        Section("Providers") {
            ForEach(store.log.aiProviders ?? []) { provider in
                Button { editing = provider } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(provider.name).font(.headline)
                            if provider.isActive { Text("Active").font(.caption).foregroundStyle(Palette.accent) }
                        }
                        Text(provider.model.isEmpty ? "Choose a model" : provider.model).font(.caption).foregroundStyle(.secondary)
                        if (try? ProtectedSecrets.shared.get("ai.key.\(provider.id)")) == nil {
                            Text("Key needed").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .swipeActions(allowsFullSwipe: false) {
                    Button("Delete", role: .destructive) { removal = .provider(provider) }
                }
            }
            Button("Add AI provider", systemImage: "plus.circle.fill") {
                editing = AIProvider(name: "OpenAI", kind: .openai)
            }
            .buttonStyle(PrimaryButton())
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
        }
    }

    private func privacyToggle(_ title: String, icon: String, value: Bool, change: @escaping (inout CoachPrivacy, Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { value }, set: { value in
            store.update {
                var privacy = $0.coachPrivacy ?? CoachPrivacy()
                change(&privacy, value)
                $0.coachPrivacy = privacy
            }
        })) { Label(title, systemImage: icon) }
    }
}

struct ReferenceNoteForm: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    @State var note: CoachReference
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                WorkoutTextField(title: "Title", text: $note.title)
                WorkoutTextField(title: "Reference Text", text: $note.text, multiline: true,
                                 issue: note.text.count > 8_000 ? "Keep reference text within 8,000 characters." : nil)
                Text("\(note.text.count)/8,000 characters").font(.caption)
                Toggle("Include in Coach instructions", isOn: $note.enabled)
                if let failure { WorkoutIssue(message: failure) }
            }
            .workoutFormSurface()
            .navigationTitle("Reference note")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            var draft = store.log
                            try draft.saveCoachReference(note)
                            if store.commit(draft) { dismiss() }
                        } catch { failure = error.localizedDescription }
                    }
                }
            }
        }
    }
}

struct AIProviderForm: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    private let modelOnly: Bool
    @State var provider: AIProvider
    @State private var preset = "OpenAI"
    @State private var key = ""
    @State private var replaceKey = false
    @State private var showKey = false
    @State private var showAll = false
    @State private var searching = ""
    @State private var busy = false
    @State private var status: String?
    @State private var issue: String?
    @State private var work: Task<Void, Never>?
    @State private var showModels = false
    @State private var validating = false
    @FocusState private var keyFocused: Bool

    private var nameIssue: String? {
        validating && provider.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Enter a provider name." : nil
    }

    private var urlIssue: String? {
        guard validating else { return nil }
        var endpoint = provider
        endpoint.name = "Provider"
        endpoint.isActive = false
        return endpoint.isValid ? nil : "Enter an HTTPS base URL without credentials, a query, or a fragment."
    }

    private var modelIssue: String? {
        validating && provider.isActive && provider.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Choose a model to activate this provider." : nil
    }

    private var keyIssue: String? {
        validating && !modelOnly && effectiveKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Enter the provider’s API key." : nil
    }

    init(store: WorkoutStore, provider: AIProvider, modelOnly: Bool = false,
         initialModel: String? = nil, opensModelPicker: Bool = false, initialSearch: String = "", showAllModels: Bool = false) {
        self.store = store
        self.modelOnly = modelOnly
        var draft = provider
        if let initialModel { draft.model = initialModel }
        _provider = State(initialValue: draft)
        _showModels = State(initialValue: opensModelPicker)
        _searching = State(initialValue: initialSearch)
        _showAll = State(initialValue: showAllModels)
        _preset = State(initialValue: provider.kind == .openaiCompatible
            ? (provider.baseURL == "https://openrouter.ai/api/v1" ? "OpenRouter" : "Custom (OpenAI-compatible)")
            : provider.kind.title)
    }

    private var savedKey: String? { try? ProtectedSecrets.shared.get("ai.key.\(provider.id)") }
    private var effectiveKey: String { replaceKey || savedKey == nil ? key : savedKey ?? "" }
    private let presets = ["OpenAI", "Anthropic (Claude)", "Google Gemini", "OpenRouter", "Custom (OpenAI-compatible)"]

    var body: some View {
        NavigationStack {
            Form {
                if modelOnly {
                    Section("Provider") { Text(provider.name) }
                } else {
                    Section("Provider") {
                        Picker("Preset", selection: $preset) {
                            ForEach(presets, id: \.self) { Text($0).tag($0) }
                        }
                        .onChange(of: preset) { _, name in
                            switch name {
                            case "Anthropic (Claude)": provider.kind = .anthropic
                            case "Google Gemini": provider.kind = .gemini
                            case "OpenRouter", "Custom (OpenAI-compatible)": provider.kind = .openaiCompatible
                            default: provider.kind = .openai
                            }
                            provider.name = name
                            if name != "Custom (OpenAI-compatible)" { provider.baseURL = provider.kind.defaultURL }
                            provider.cachedModels = nil
                            provider.modelsFetchedAt = nil
                            provider.modelsFetchedAll = nil
                            provider.model = ""
                        }
                        WorkoutTextField(title: "Provider Name", text: $provider.name, issue: nameIssue)
                        WorkoutTextField(title: "Base URL", text: $provider.baseURL, prompt: "https://", keyboard: .URL,
                                         literal: true, issue: urlIssue)
                            .disabled(preset != "Custom (OpenAI-compatible)")
                    }
                    Section("API key") {
                        if savedKey != nil && !replaceKey {
                            Label("API key saved", systemImage: "checkmark.circle")
                            Button("Replace key") { replaceKey = true }
                        } else {
                            WorkoutField(title: "API Key", issue: keyIssue, focused: keyFocused, activate: { keyFocused = true }) {
                                Group {
                                    if showKey { TextField("API Key", text: $key) }
                                    else { SecureField("API Key", text: $key) }
                                }
                                .textFieldStyle(.plain)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .focused($keyFocused)
                            }
                            Toggle("Show Key", isOn: $showKey)
                        }
                        Text(ProtectedSecrets.shared.storageText).font(.caption).foregroundStyle(.secondary)
                    }
                    .onChange(of: key) { _, _ in issue = nil }
                }
                Section("Model") {
                    WorkoutTextField(title: "Model ID", text: $provider.model, literal: true, issue: modelIssue)
                    Text("Paste any model ID your provider supports.").font(.caption).foregroundStyle(.secondary)
                    Button("Choose model") {
                        showModels = true
                        if !provider.hasFreshModels(showAll: showAll) { fetchModels() }
                    }
                    Button("Fetch models") { fetchModels() }.disabled(busy)
                    Toggle("Use this provider", isOn: $provider.isActive)
                    Button("Test connection") { testConnection() }.disabled(busy || provider.model.isEmpty || effectiveKey.isEmpty)
                    if busy { ProgressView().accessibilityLabel("Contacting AI provider") }
                    if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
                    if let issue { WorkoutIssue(message: issue) }
                }
            }
            .workoutFormSurface()
            .navigationTitle("AI provider")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { work?.cancel(); dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(busy) }
            }
            .sheet(isPresented: $showModels) {
                NavigationStack {
                    List {
                        Toggle("Show all models", isOn: $showAll)
                            .disabled(busy)
                            .onChange(of: showAll) { _, _ in fetchModels() }
                        if busy { ProgressView() }
                        if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
                        if let issue { WorkoutIssue(message: issue) }
                        let models = (provider.cachedModels ?? []).filter {
                            searching.isEmpty || $0.id.localizedCaseInsensitiveContains(searching)
                                || ($0.displayName?.localizedCaseInsensitiveContains(searching) ?? false)
                        }
                        if !busy && models.isEmpty && issue == nil {
                            ContentUnavailableView(searching.isEmpty ? "No Models Available" : "No Matching Models",
                                                   systemImage: "magnifyingglass",
                                                   description: Text(searching.isEmpty ? "Refresh the list or enter a model ID manually." : "Try another name or model ID."))
                        }
                        ForEach(models) { model in
                            Button {
                                provider.model = model.id
                                showModels = false
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(model.displayName ?? model.id)
                                    Text(model.id).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .workoutFormSurface()
                    .navigationTitle("Choose model")
                    .searchable(text: $searching, prompt: "Search models")
                    .onAppear {
                        if !provider.hasFreshModels(showAll: showAll) { fetchModels() }
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Done") { showModels = false } }
                        ToolbarItem(placement: .primaryAction) { Button("Refresh") { fetchModels() }.disabled(busy) }
                    }
                }
            }
            .onDisappear { work?.cancel() }
        }
    }

    private func client() -> AIClient {
        var configured = provider
        // Listing models must be usable before selecting the first model.
        configured.isActive = false
        return AIClient(provider: configured, key: effectiveKey)
    }

    private func fetchModels() {
        guard !busy else { return }
        busy = true
        status = nil
        issue = nil
        let client = client()
        let all = showAll
        work = Task {
            defer { busy = false }
            do {
                let models = try await client.models(showAll: all)
                try Task.checkCancellation()
                provider.cacheModels(models, showAll: all)
                status = models.isEmpty ? "No models found. Enter a model ID manually." : "\(models.count) models · updated just now"
            } catch is CancellationError { }
            catch NetworkFailure.unauthorized { issue = "The provider rejected this API key. Check it or enter a replacement." }
            catch { issue = NetworkFailure.mapped(error).localizedDescription }
        }
    }

    private func testConnection() {
        busy = true
        status = nil
        issue = nil
        let client = client()
        work = Task {
            defer { busy = false }
            do {
                try await client.testConnection()
                status = "Connection successful."
            } catch is CancellationError { }
            catch { issue = NetworkFailure.mapped(error).localizedDescription }
        }
    }

    private func save() {
        validating = true
        issue = nil
        guard provider.isValid, keyIssue == nil else {
            if nameIssue == nil && urlIssue == nil && modelIssue == nil { keyFocused = true }
            WorkoutAccessibility.announce(nameIssue ?? urlIssue ?? modelIssue ?? keyIssue ?? "Check the provider settings.")
            return
        }
        do {
            if !modelOnly && (replaceKey || savedKey == nil) {
                guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { issue = "Enter an API key."; return }
                try ProtectedSecrets.shared.set(key.trimmingCharacters(in: .whitespacesAndNewlines), for: "ai.key.\(provider.id)")
            }
            if store.update({ $0.saveProvider(provider) }) { dismiss() }
        } catch { issue = "The API key couldn’t be saved." }
    }
}
#endif
