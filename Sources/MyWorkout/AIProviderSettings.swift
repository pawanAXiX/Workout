#if os(iOS)
import SwiftUI
import WorkoutCore

struct AIProviderSettings: View {
    let store: WorkoutStore
    var showProviders = true
    @State private var editing: AIProvider?
    @State private var reference: CoachReference?

    var body: some View {
        List {
            if showProviders { providerSection }
            Section {
                let privacy = store.log.coachPrivacy ?? CoachPrivacy()
                privacyToggle("Workouts", icon: "dumbbell", value: privacy.workouts) { $0.workouts = $1 }
                privacyToggle("Body measurements", icon: "ruler", value: privacy.body) { $0.body = $1 }
                privacyToggle("Nutrition", icon: "fork.knife", value: privacy.nutrition) { $0.nutrition = $1 }
                privacyToggle("Program", icon: "list.bullet.rectangle", value: privacy.program) { $0.program = $1 }
                Text("Your name, email, Google account, passwords and API keys are never shared.")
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
                    .swipeActions {
                        Button("Delete", role: .destructive) { store.update { $0.coachReferences?.removeAll { $0.id == item.id } } }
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
                .swipeActions {
                    Button("Delete", role: .destructive) {
                        if store.update({ $0.deleteProvider(provider.id) }) {
                            do { try ProtectedSecrets.shared.remove("ai.key.\(provider.id)") }
                            catch { store.error = "The provider was deleted, but its stored key could not be removed." }
                        }
                    }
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
                TextField("Title", text: $note.title)
                TextEditor(text: $note.text).frame(minHeight: 220).accessibilityLabel("Reference text")
                Text("\(note.text.count)/8,000 characters").font(.caption)
                Toggle("Include in Coach instructions", isOn: $note.enabled)
                if let failure { Text(failure).foregroundStyle(.red) }
            }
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
    @State private var work: Task<Void, Never>?
    @State private var showModels = false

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
                        TextField("Name", text: $provider.name)
                        TextField("Base URL", text: $provider.baseURL)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .disabled(preset != "Custom (OpenAI-compatible)")
                    }
                    Section("API key") {
                        if savedKey != nil && !replaceKey {
                            Text("••••••••")
                            Button("Replace key") { replaceKey = true }
                        } else {
                            Group {
                                if showKey { TextField("API key", text: $key) }
                                else { SecureField("API key", text: $key) }
                            }.textInputAutocapitalization(.never).autocorrectionDisabled()
                            Toggle("Show key", isOn: $showKey)
                        }
                        Text(ProtectedSecrets.shared.storageText).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("Model") {
                    TextField("Model ID", text: $provider.model)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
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
                }
            }
            .navigationTitle("AI provider")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { work?.cancel(); dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!provider.isValid || busy) }
            }
            .sheet(isPresented: $showModels) {
                NavigationStack {
                    List {
                        Toggle("Show all models", isOn: $showAll).onChange(of: showAll) { _, _ in fetchModels() }
                        TextField("Search models", text: $searching)
                        if busy { ProgressView() }
                        if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
                        ForEach((provider.cachedModels ?? []).filter {
                            searching.isEmpty || $0.id.localizedCaseInsensitiveContains(searching)
                                || ($0.displayName?.localizedCaseInsensitiveContains(searching) ?? false)
                        }) { model in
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
                    .navigationTitle("Choose model")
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
            catch NetworkFailure.unauthorized { status = "The key was rejected." }
            catch { status = NetworkFailure.mapped(error).localizedDescription }
        }
    }

    private func testConnection() {
        busy = true
        let client = client()
        work = Task {
            defer { busy = false }
            do {
                try await client.testConnection()
                status = "Connection successful."
            } catch is CancellationError { }
            catch { status = NetworkFailure.mapped(error).localizedDescription }
        }
    }

    private func save() {
        do {
            if !modelOnly && (replaceKey || savedKey == nil) {
                guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { status = "Enter an API key."; return }
                try ProtectedSecrets.shared.set(key.trimmingCharacters(in: .whitespacesAndNewlines), for: "ai.key.\(provider.id)")
            }
            if store.update({ $0.saveProvider(provider) }) { dismiss() }
        } catch { status = "The API key couldn’t be saved." }
    }
}
#endif
