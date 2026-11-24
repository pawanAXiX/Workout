#if os(iOS)
import SwiftUI
import WorkoutCore

struct CoachView: View {
    let store: WorkoutStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var input = ""
    @State private var busy = false
    @State private var work: Task<Void, Never>?
    @State private var manage = false
    @State private var history = false
    @State private var consent: AIProvider?
    @State private var pendingInput: String?
    @State private var review: CoachMessage?
    @State private var clear = false
    @State private var conversionStatus: [UUID: String] = [:]

    private var messages: [CoachMessage] { store.coachWorkspace.current?.messages ?? [] }
    private let suggestions = ["Review my last week", "Is my plan balanced?", "How many calories should I eat?", "What should I change on Pull day?"]

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        if store.log.activeProvider == nil {
                            ContentUnavailableView {
                                Label("Your training companion", systemImage: "bubble.left.and.bubble.right")
                            } description: {
                                Text("Add an AI provider to start chatting")
                            } actions: { Button("Add AI provider") { manage = true }.buttonStyle(.borderedProminent) }
                        } else if messages.isEmpty {
                            Text("Make your next workout count.").font(.title2.bold())
                            Text("Ask about your training, recovery or nutrition.").foregroundStyle(.secondary)
                            ForEach(suggestions, id: \.self) { suggestion in
                                Button { send(suggestion) } label: {
                                    HStack { Text(suggestion).multilineTextAlignment(.leading); Spacer(); Image(systemName: "arrow.up.right") }
                                        .padding().background(reduceTransparency ? AnyShapeStyle(Palette.surface) : AnyShapeStyle(.thinMaterial), in: RoundedRectangle(cornerRadius: 18))
                                }.disabled(busy)
                            }
                        }
                        ForEach(messages) { message in
                            bubble(message).id(message.id)
                        }
                        if busy {
                            HStack { ProgressView(); Text("Coach is thinking…").foregroundStyle(.secondary); Spacer(); Button("Stop") { work?.cancel() } }
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }.padding()
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: messages.count) { _, _ in
                    if reduceMotion { proxy.scrollTo("bottom", anchor: .bottom) }
                    else { withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
                }
                .onChange(of: busy) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(store.coachWorkspace.current?.title ?? "Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        ForEach((store.log.aiProviders ?? []).filter { !$0.model.isEmpty }) { provider in
                            Button { store.update { $0.setActiveProvider(provider.id) } } label: {
                                Label(provider.name + " · " + provider.model, systemImage: provider.isActive ? "checkmark.circle.fill" : "circle")
                            }
                        }
                        Button("Manage in Settings") { manage = true }
                    } label: { Label(store.log.activeProvider?.name ?? "Provider", systemImage: "cpu").font(.subheadline) }
                    .disabled(busy)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let model = store.log.activeProvider?.model { Text(model) }
                        Button("New chat", systemImage: "square.and.pencil") { store.saveCoach { $0.newConversation() } }
                        Button("Chat history", systemImage: "clock") { history = true }
                        Button("Clear chat", systemImage: "trash", role: .destructive) { clear = true }
                    } label: { Image(systemName: "ellipsis.circle") }.disabled(busy)
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(alignment: .bottom) {
                    TextField("Ask Coach…", text: $input, axis: .vertical).lineLimit(1...6)
                        .padding(12).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                        .accessibilityLabel("Message to Coach")
                    Button { let text = input; input = ""; send(text) } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.title).frame(minWidth: 44, minHeight: 44)
                    }.disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy || store.log.activeProvider == nil)
                    .accessibilityLabel("Send message")
                }.padding(.horizontal).padding(.vertical, 8).background(.bar)
            }
            .sheet(isPresented: $manage) { NavigationStack { AIProviderSettings(store: store).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { manage = false } } } } }
            .sheet(isPresented: $history) {
                NavigationStack {
                    List(store.coachWorkspace.conversations.sorted { $0.updatedAt > $1.updatedAt }) { conversation in
                        Button {
                            store.saveCoach { $0.selectedID = conversation.id }
                            history = false
                        } label: {
                            VStack(alignment: .leading) { Text(conversation.title); Text(conversation.updatedAt, style: .date).font(.caption).foregroundStyle(.secondary) }
                        }
                    }.navigationTitle("Chat history")
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { history = false } } }
                }
            }
            .sheet(item: $consent) { provider in
                NavigationStack {
                    Form {
                        Text("The Coach sends your workout, body, nutrition and program data to \(provider.name) so it can answer. It never sends your name, email, passwords or keys.")
                        Text("You control the included data in Settings → AI Coach. Messages and reference notes you write are also sent to this provider.").foregroundStyle(.secondary)
                        Button("Allow") {
                            if store.saveCoach({ $0.consentedProviders.insert(provider.id) }) {
                                let text = pendingInput
                                pendingInput = nil
                                consent = nil
                                if let text { send(text) }
                            }
                        }.buttonStyle(.borderedProminent)
                        Button("Not now", role: .cancel) { pendingInput = nil; consent = nil }
                    }.navigationTitle("Share with \(provider.name)?")
                }.presentationDetents([.medium, .large])
            }
            .sheet(item: $review) { message in ProposalReview(store: store, message: message) }
            .confirmationDialog("Delete this conversation?", isPresented: $clear, titleVisibility: .visible) {
                Button("Clear chat", role: .destructive) { store.saveCoach { $0.clearCurrent() } }
            }
        }
        .onDisappear { work?.cancel() }
    }

    @ViewBuilder private func bubble(_ message: CoachMessage) -> some View {
        VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 10) {
            HStack {
                if message.role == .user { Spacer(minLength: 32) }
                VStack(alignment: .leading, spacing: 10) {
                    Text((try? AttributedString(markdown: message.displayText,
                         options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(message.displayText))
                        .textSelection(.enabled)
                    if message.isError == true { Button("Retry") { retry() }.disabled(busy) }
                }
                .padding(14)
                .background(message.role == .user ? Color.accentColor.opacity(0.12) : Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
                .contextMenu { Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.displayText } }
                if message.role == .assistant { Spacer(minLength: 12) }
            }
            if message.role == .assistant && message.isError != true {
                proposalCard(message)
                if message.canConvert && message.proposalStatus != "dismissed" {
                    Button("Make this applyable") { convert(message) }.font(.footnote).disabled(busy)
                }
                if let status = conversionStatus[message.id] { Text(status).font(.caption).foregroundStyle(.secondary) }
            }
        }.frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
    }

    @ViewBuilder private func proposalCard(_ message: CoachMessage) -> some View {
        if let proposal = message.proposal, !proposal.changes.isEmpty {
            let issues = ProgramChanges.validate(proposal, program: store.log.program)
            VStack(alignment: .leading, spacing: 10) {
                Label(proposal.title, systemImage: "sparkles").font(.headline)
                if let reason = proposal.reason { Text(reason).font(.subheadline).foregroundStyle(.secondary) }
                if message.proposalStatus == "applied" {
                    Text("Applied to future workouts.")
                    if store.coachWorkspace.lastAppliedMessageID == message.id {
                        Button("Undo") { store.undoCoachChange() }.disabled(store.log.active != nil)
                    }
                } else if message.proposalStatus == "dismissed" { Text("Dismissed").foregroundStyle(.secondary) }
                else if issues.isEmpty {
                    ForEach(Array(ProgramChanges.summary(proposal).enumerated()), id: \.offset) { _, line in Text(line).font(.subheadline) }
                    if store.log.active != nil { Text("Finish or discard your workout first.").font(.caption).foregroundStyle(.secondary) }
                    Button("Review & apply") { review = message }.buttonStyle(.borderedProminent).disabled(store.log.active != nil || busy)
                    Button("Dismiss", role: .cancel) {
                        var changed = message; changed.proposalStatus = "dismissed"
                        store.saveCoach { $0.updateMessage(changed) }
                    }
                } else {
                    ForEach(issues, id: \.self) { Text($0).font(.subheadline) }
                    Button("Ask the Coach to fix this") { send("Please fix your suggestion: " + issues.joined(separator: "; ")) }.disabled(busy)
                }
            }.padding().frame(maxWidth: .infinity, alignment: .leading)
                .background(reduceTransparency ? AnyShapeStyle(Palette.surface) : AnyShapeStyle(.thinMaterial), in: RoundedRectangle(cornerRadius: 20))
        } else if !ProgramChanges.extract(message.text).blocks.isEmpty {
            Text("Suggestion couldn’t be read").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func retry() {
        guard let text = messages.last(where: { $0.role == .user })?.text else { return }
        send(text, retry: true)
    }

    private func send(_ raw: String, retry: Bool = false) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy, let provider = store.log.activeProvider else { return }
        guard store.coachWorkspace.consentedProviders.contains(provider.id) else {
            pendingInput = text; consent = provider; return
        }
        guard let key = try? ProtectedSecrets.shared.get("ai.key.\(provider.id)"), !key.isEmpty else {
            store.error = "Add an API key for \(provider.name) in Settings → AI Coach."; return
        }
        guard store.saveCoach({ workspace in
            if workspace.current == nil { workspace.newConversation() }
            if !retry, let id = workspace.selectedID { workspace.add(CoachMessage(role: .user, text: text), to: id) }
        }), let conversation = store.coachWorkspace.current else { return }
        let id = conversation.id
        let turns = Array(conversation.messages.filter { $0.isError != true }.suffix(20)).map { ChatTurn(role: $0.role, text: $0.text) }
        let snapshot = store.log
        let client = AIClient(provider: provider, key: key)
        busy = true
        work = Task {
            defer { busy = false }
            do {
                let prompt = try await Task.detached(priority: .userInitiated) { try CoachContextBuilder.prompt(snapshot) }.value
                try Task.checkCancellation()
                let reply = try await client.send(system: prompt, messages: turns)
                try Task.checkCancellation()
                var message = CoachMessage(role: .assistant, text: reply)
                if let proposal = message.proposal {
                    message.proposalStatus = ProgramChanges.validate(proposal, program: store.log.program).isEmpty ? "pending" : "invalid"
                }
                store.saveCoach { $0.add(message, to: id) }
            } catch {
                guard !Task.isCancelled else { return }
                var message = CoachMessage(role: .assistant, text: (error as? FileFormatError)?.localizedDescription ?? NetworkFailure.mapped(error).localizedDescription)
                message.isError = true
                store.saveCoach { $0.add(message, to: id) }
            }
        }
    }

    private func convert(_ message: CoachMessage) {
        guard !busy, let provider = store.log.activeProvider else { return }
        guard store.coachWorkspace.consentedProviders.contains(provider.id) else { consent = provider; return }
        guard (store.log.coachPrivacy ?? CoachPrivacy()).program else {
            conversionStatus[message.id] = "Enable Program sharing in AI Coach settings to convert this advice."; return
        }
        guard let key = try? ProtectedSecrets.shared.get("ai.key.\(provider.id)") else { store.error = "Add this provider’s API key in Settings."; return }
        let snapshot = store.log
        let client = AIClient(provider: provider, key: key)
        busy = true
        work = Task {
            defer { busy = false }
            do {
                let context = try await Task.detached { try CoachContextBuilder.build(snapshot, programOnly: true) }.value
                let reply = try await client.send(system: CoachPrompt.conversion + "\nDATA:\n" + context,
                                                  messages: [.init(role: .user, text: message.text)])
                try Task.checkCancellation()
                guard let proposal = ProgramChanges.extract(reply).proposal else { throw NetworkFailure.unreadable }
                if proposal.changes.isEmpty {
                    conversionStatus[message.id] = "There’s nothing concrete to apply in that message."; return
                }
                guard ProgramChanges.validate(proposal, program: store.log.program).isEmpty else { throw NetworkFailure.unreadable }
                var changed = message
                changed.proposalJSON = String(decoding: try JSONEncoder().encode(proposal), as: UTF8.self)
                changed.proposalStatus = "pending"
                store.saveCoach { $0.updateMessage(changed) }
            } catch {
                if !Task.isCancelled { conversionStatus[message.id] = "Couldn’t turn that into a change." }
            }
        }
    }
}

private struct ProposalReview: View {
    let store: WorkoutStore
    let message: CoachMessage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let proposal = message.proposal {
                    Section {
                        Text(proposal.title).font(.headline)
                        if let reason = proposal.reason { Text(reason) }
                        Text("Changes apply to future workouts. Completed sessions stay as logged.").foregroundStyle(.secondary)
                    }
                    if let after = try? ProgramChanges.applying(proposal, to: store.log.program) {
                        ForEach(Array(store.log.program.steps.enumerated()), id: \.offset) { index, before in
                            let edited = after.steps[index]
                            if before.exercises.map(ExerciseSpec.init) != edited.exercises.map(ExerciseSpec.init) {
                                Section(before.name) {
                                    Text("Before").font(.caption.bold()).foregroundStyle(.secondary)
                                    ForEach(before.exercises) { lift in Text(line(lift)) }
                                    Text("After").font(.caption.bold()).foregroundStyle(.secondary)
                                    ForEach(edited.exercises) { lift in Text(line(lift)) }
                                }
                            }
                        }
                        if after.deloadEveryWeeks != store.log.program.deloadEveryWeeks {
                            Text("Deload interval: \(store.log.program.deloadEveryWeeks) → \(after.deloadEveryWeeks) weeks")
                        }
                        Section {
                            if store.log.active != nil { Text("Finish or discard your workout first.") }
                            Button("Apply to future workouts") {
                                store.applyProposal(message: message)
                                if store.coachWorkspace.conversations.flatMap(\.messages).first(where: { $0.id == message.id })?.proposalStatus == "applied" { dismiss() }
                            }.disabled(store.log.active != nil)
                        }
                    } else { Text("This suggestion no longer matches your program. Ask the Coach to update it.") }
                }
            }.navigationTitle("Review changes")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func line(_ lift: Exercise) -> String {
        "\(lift.name) · \(lift.sets) × \(lift.low)–\(lift.high)\(lift.perLeg ? " each leg" : "") · \(lift.restSeconds)s · \(lift.category.rawValue) · \(ExerciseCatalog.muscleCaption(for: lift) ?? "Muscles not set")"
    }
}
#endif
