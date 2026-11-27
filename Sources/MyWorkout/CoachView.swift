#if os(iOS)
import SwiftUI
import WorkoutCore

struct CoachView: View {
    let store: WorkoutStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var composing: Bool
    var close: (() -> Void)? = nil
    var initialPrompt: String? = nil
    @State private var appliedInitialPrompt = false
    @State private var overlayToken = UUID()
    var onComposerFocus: (Bool) -> Void = { _ in }
    private var conversationID: UUID? { store.coachWorkspace.selectedID }
    private var busy: Bool { conversationID.map { store.coachBusy.contains($0) } ?? false }
    private var input: Binding<String> {
        let id = conversationID
        return Binding(get: { id.map { store.coachDrafts[$0, default: ""] } ?? store.coachEmptyDraft },
                       set: { value in
            if let id { store.coachDrafts[id] = value }
            else { store.coachEmptyDraft = value }
        })
    }
    private enum Destination: Identifiable {
        case programDraft(ActionReview), providers, history, consent(AIProvider), review(CoachMessage), file(CoachFileRequest), share(CoachShareRequest), action(ActionReview), sequence(UUID, [CoachAction]), videos(UUID?)
        var id: String {
            switch self {
            case let .programDraft(review): "program-\(review.id)"
            case .providers: "providers"
            case .history: "history"
            case .consent: "consent"
            case .review: "review"
            case .file: "file"
            case let .share(request): request.id.uuidString
            case let .videos(id): "videos-" + (id?.uuidString ?? "all")
            case let .action(review): review.id
            case let .sequence(id, _): "sequence-\(id)"
            }
        }
    }
    @State private var destination: Destination?
    @State private var pendingInput: String?
    @State private var pendingRetry = false
    @State private var pendingConversion: CoachMessage?
    @State private var copiedID: UUID?
    @State private var guideUpdate: String?
    @State private var clear = false
    @State private var foodPhoto = false

    private var messages: [CoachMessage] { store.coachWorkspace.current?.messages ?? [] }
    private let suggestions = [
        ("Review my last week", "chart.bar"),
        ("Is my plan balanced?", "slider.horizontal.3"),
        ("How many calories should I eat?", "fork.knife"),
        ("What should I change on Pull day?", "dumbbell")
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                conversationBar
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            if store.log.activeProvider == nil {
                                ContentUnavailableView {
                                    Label("Your training companion", systemImage: "bubble.left.and.bubble.right")
                                } description: {
                                    Text("You can log data or open screens now. Add an AI provider for training advice and other requests.")
                                } actions: { Button("Add AI provider") { destination = .providers }.buttonStyle(.borderedProminent) }
                            } else if messages.isEmpty {
                                Text("Make your next workout count.").font(.title2.bold())
                                Text("Ask about your training, recovery or nutrition.").foregroundStyle(.secondary)
                                ForEach(suggestions.indices, id: \.self) { index in
                                        let (suggestion, icon) = suggestions[index]
                                    Button { send(suggestion) } label: {
                                        HStack { Label(suggestion, systemImage: icon).multilineTextAlignment(.leading); Spacer(); Image(systemName: "arrow.up.right") }
                                            .padding().background(Palette.surface, in: RoundedRectangle(cornerRadius: 18))
                                    }.disabled(busy)
                                }
                            }
                            ForEach(messages) { message in
                                bubble(message).id(message.id)
                            }
                            if busy {
                                HStack {
                                    ProgressView()
                                    Text("Coach is thinking…").foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Stop", systemImage: "stop.fill") { store.cancelCoach(in: conversationID) }
                                        .buttonStyle(OutlineAction())
                                }
                            }
                            followUps
                            Color.clear.frame(height: 1).id("bottom")
                        }.padding()
                    }
                    .contentShape(Rectangle())
                    .simultaneousGesture(TapGesture().onEnded { composing = false })
                    .scrollDismissesKeyboard(.interactively)
                    .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
                    .onChange(of: messages.last?.id) { _, _ in
                        if messages.last?.role == .assistant { WorkoutAccessibility.announce("Coach reply is ready") }
                        if reduceMotion { proxy.scrollTo("bottom", anchor: .bottom) }
                        else { withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
                    }
                    .onChange(of: busy) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                    .onChange(of: conversationID) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                }
                composer
            }
            .background(Palette.paper)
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
                        Button("Manage in Settings") { destination = .providers }
                    } label: { Label(store.log.activeProvider?.name ?? "Provider", systemImage: "cpu").font(.subheadline) }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if let close {
                        Button("Done", action: close)
                    }
                    if composing {
                        Button("Hide keyboard", systemImage: "keyboard.chevron.compact.down") { composing = false }
                            .labelStyle(.iconOnly)
                    } else {
                        Button("Delete conversation", systemImage: "trash", role: .destructive) { clear = true }
                            .labelStyle(.iconOnly)
                            .disabled(conversationID == nil || busy)
                    }
                }
            }
            .sheet(item: $destination, onDismiss: { resetPendingConsent(); store.setCoachOverlay(overlayToken,presented:false) }) { route in
                sheet(route)
            }
            .alert("Delete this conversation?", isPresented: $clear) {
                Button("Cancel", role: .cancel) {}
                Button("Delete chat", role: .destructive) {
                    if let id = conversationID, !store.coachBusy.contains(id), store.saveCoach({ $0.clearCurrent() }) {
                        store.coachDrafts[id] = nil
                    }
                }
            } message: { Text("Your other conversations will stay in History.") }
        }
        .onAppear {
            if let initialPrompt, !appliedInitialPrompt {
                appliedInitialPrompt = true
                if input.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                    input.wrappedValue = initialPrompt
                } else {
                    pendingInput = nil
                    // Keep the user's draft and append the contextual question for review.
                    input.wrappedValue += "\n\n" + initialPrompt
                }
            }
        }
        .onChange(of: destination?.id) { _, item in if item != nil { store.setCoachOverlay(overlayToken,presented:true) } }
        .onChange(of: conversationID) { _, _ in guideUpdate = nil }
        .onChange(of: composing) { _, focused in onComposerFocus(focused) }
        .onDisappear { onComposerFocus(false); store.setCoachOverlay(overlayToken,presented:false) }
    }

    private var conversationBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button("History", systemImage: "clock.arrow.circlepath") {
                    composing = false
                    destination = .history
                }
                .buttonStyle(OutlineAction())
                .accessibilityHint("\(store.coachWorkspace.conversations.count) saved conversations")
                Spacer()
                Button("New chat", systemImage: "square.and.pencil") {
                    composing = false
                    if store.saveCoach({ $0.newConversation() }) { store.coachEmptyDraft = "" }
                }.buttonStyle(OutlineAction())
            }
            let items = store.coachVideos()
            if !items.isEmpty {
                HStack(spacing: 10) {
                    Button("Videos (\(items.count))", systemImage: "play.rectangle") {
                        composing = false
                        destination = .videos(nil)
                    }.buttonStyle(OutlineAction())
                    Button("Update all guides", systemImage: "bookmark") {
                        composing = false
                        if let changed = store.saveCoachGuides(items) {
                            guideUpdate = changed == 0 ? "Your matched guides are already up to date." : "Updated \(changed) exercise guide\(changed == 1 ? "" : "s")."
                        } else { guideUpdate = "The guides couldn’t be saved." }
                    }.buttonStyle(OutlineAction())
                        .disabled(store.preferredGuideAssignments(items).isEmpty)
                }
                if let guideUpdate { Text(guideUpdate).font(.caption).foregroundStyle(Palette.muted) }
            }
        }.padding(.horizontal, 16).padding(.vertical, 6)
            .background(Palette.paper)
    }

    @ViewBuilder private var followUps: some View {
        if !busy, let latest = messages.last, latest.role == .assistant,
           !latest.followUps.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Suggested replies", systemImage: "text.bubble").font(.subheadline.bold())
                ForEach(latest.followUps, id: \.self) { reply in
                    Button(reply, systemImage: "arrow.turn.down.right") {
                        input.wrappedValue = reply
                        composing = true
                    }.buttonStyle(OutlineAction())
                    .accessibilityHint("Puts this suggestion in the message field")
                }
            }.padding(.top, 4)
        }
    }

    private var composer: some View {
        let canSend = !input.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !busy
        return HStack(alignment: .bottom, spacing: 10) {
            Button("Food Photo", systemImage: "photo") { foodPhoto = true }
                .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44).disabled(busy)
                .sheet(isPresented: $foodPhoto) {
                    NavigationStack {
                        FoodPhotoView(store: store) { entry in store.addCoachFoodPhoto(entry) }
                    }
                }
            TextField("Message Coach", text: input, axis: .vertical)
                .lineLimit(1...5)
                .focused($composing)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .frame(minHeight: 46)
                .background(Palette.surface, in: .rect(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(composing ? Palette.accent : Palette.rule).allowsHitTesting(false) }
                .accessibilityLabel("Message to Coach")
            Button { send(input.wrappedValue) } label: {
                Image(systemName: "arrow.up")
                    .font(.body.bold())
                    .frame(width: 46, height: 46)
                    .foregroundStyle(Palette.onAccent)
                    .background(Palette.accent, in: .rect(cornerRadius: 16))
                    .opacity(canSend ? 1 : 0.45)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel("Send message")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Palette.paper)
        .overlay(alignment: .top) { Rectangle().fill(Palette.rule).frame(height: 1).allowsHitTesting(false) }
    }

    @ViewBuilder private func sheet(_ route: Destination) -> some View {
        switch route {
        case let .programDraft(review):
            CoachProgramReview(action: review.action, store: store) { program in
                try await store.performCoachAction(messageID: review.messageID, index: review.index, reviewedProgram: program)
            }
        case .providers:
            NavigationStack {
                AIProviderSettings(store: store)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { destination = nil } } }
            }
        case .history:
            CoachHistoryScreen(store: store)
        case let .consent(provider):
                NavigationStack {
                    Form {
                        Text("Coach shares your enabled workout, body, nutrition and program data with \(provider.name). Account credentials and API keys are excluded from the generated app context.")
                        Text("You control the included data in Settings → AI Coach. Messages and reference notes you write are also sent to this provider.").foregroundStyle(.secondary)
                        Button("Allow") {
                            if store.saveCoach({ $0.consentedProviders.insert(provider.id) }) {
                                let text = pendingInput
                                let retry = pendingRetry
                                let conversion = pendingConversion
                                resetPendingConsent()
                                destination = nil
                                if let conversion { store.convertCoach(conversion, provider: provider) }
                                else if let text { send(text, retry: retry) }
                            }
                        }.buttonStyle(.borderedProminent)
                        Button("Not now", role: .cancel) { resetPendingConsent(); destination = nil }
                    }.navigationTitle("Share with \(provider.name)?")
                }.presentationDetents([.medium, .large])
        case let .review(message):
            ProposalReview(store: store, message: message)
        case let .file(request):
            NavigationStack { SettingsView(store:store,coachFile:request) }
        case let .share(request):
            CoachShareSheet(request: request) { completed, error in
                let result: String
                if let error { result = error.localizedDescription }
                else { result = completed ? "Shared \(request.title)." : "Sharing canceled." }
                _ = store.recordCoachOutcome(messageID: request.messageID, index: request.index, summary: result,
                                             failed: !completed || error != nil)
                destination = nil
            }
        case let .videos(id):
            CoachVideoPanel(store: store, messageID: id)
        case let .action(review):
            CoachActionConfirmation(actions: [review.action]) {
                try await store.performCoachAction(messageID: review.messageID, index: review.index)
            }
        case let .sequence(id, actions):
            CoachActionConfirmation(actions: actions) { try store.performCoachSequence(messageID: id) }
        }
    }

    @ViewBuilder private func bubble(_ message: CoachMessage) -> some View {
        VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 10) {
            HStack {
                if message.role == .user { Spacer(minLength: 32) }
                VStack(alignment: .leading, spacing: 10) {
                    Text((try? AttributedString(markdown: message.displayText,
                         options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(message.displayText))
                        .textSelection(.enabled)
                    HStack {
                        if !message.displayText.isEmpty {
                            Button(copiedID == message.id ? "Copied" : "Copy", systemImage: copiedID == message.id ? "checkmark" : "doc.on.doc") {
                                copy(message)
                            }.buttonStyle(OutlineAction())
                        }
                        if message.isError == true {
                            Button("Retry", systemImage: "arrow.clockwise") { retry() }
                                .buttonStyle(OutlineAction()).disabled(busy)
                        }
                    }
                }
                .padding(14)
                .background(message.role == .user ? Palette.lilac : Palette.surface, in: RoundedRectangle(cornerRadius: 20))
                .contextMenu {
                    Button("Copy", systemImage: "doc.on.doc") { copy(message) }
                    if message.canConvert && message.proposalStatus != "dismissed" {
                        Button("Prepare program changes", systemImage: "list.bullet.clipboard") { convert(message) }.disabled(busy)
                    }
                }
                if message.role == .assistant { Spacer(minLength: 12) }
            }
            if message.role == .assistant && message.isError != true {
                if !message.videoResults.isEmpty || store.videoSync.collectingFor == message.id {
                    Button(message.videoResults.isEmpty ? "View guide search" : "Videos (\(message.videoResults.count))", systemImage: "play.rectangle") {
                        composing = false
                        destination = .videos(message.id)
                    }.buttonStyle(OutlineAction())
                }
                messageActions(message)
                if let status = store.coachConversionStatus[message.id] { Text(status).font(.caption).foregroundStyle(.secondary) }
            }
        }.frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
    }

    @ViewBuilder private func proposalCard(_ message: CoachMessage) -> some View {
        if let proposal = message.proposal, !proposal.changes.isEmpty {
            let issues = proposalIssues(message, proposal: proposal)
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
                    Button("Review & apply", systemImage: "checklist") {
                        composing = false
                        destination = .review(message)
                    }.buttonStyle(PrimaryButton())

                } else {
                    ForEach(issues, id: \.self) { Text($0).font(.subheadline) }
                    Button("Ask the Coach to fix this") { send("Please fix your suggestion: " + issues.joined(separator: "; ")) }.disabled(busy)
                }
                if message.proposalStatus != "applied" && message.proposalStatus != "dismissed" {
                    Button("Dismiss", systemImage: "xmark") {
                        store.saveCoach { workspace in _ = try? workspace.dismissProposal(messageID: message.id) }
                    }.buttonStyle(OutlineAction())
                }
            }.padding().frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20))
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
        guard !text.isEmpty, !busy else { return }
        composing = false
        let draft = input
        if !retry, let saved = store.runLocalCoachCommand(text) {
            if saved { draft.wrappedValue = "" }
            return
        }
        guard let provider = store.log.activeProvider else { destination = .providers; return }
        guard store.coachWorkspace.consentedProviders.contains(provider.id) else {
            pendingInput = text
            pendingRetry = retry
            pendingConversion = nil
            destination = .consent(provider)
            return
        }
        if store.sendCoach(text, provider: provider, retry: retry), draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines) == text {
            draft.wrappedValue = ""
        }
    }

    private func proposalIssues(_ message: CoachMessage, proposal: ChangeProposal) -> [String] {
        do { return ProgramChanges.validate(proposal, program: try message.programForProposal(in: store.log)) }
        catch { return [error.localizedDescription] }
    }

    private func convert(_ message: CoachMessage) {
        guard !busy, let provider = store.log.activeProvider else { return }
        guard store.coachWorkspace.consentedProviders.contains(provider.id) else {
            pendingConversion = message
            pendingInput = nil
            destination = .consent(provider)
            return
        }
        store.convertCoach(message, provider: provider)
    }

    private func resetPendingConsent() {
        pendingInput = nil
        pendingRetry = false
        pendingConversion = nil
    }

    private func copy(_ message: CoachMessage) {
        UIPasteboard.general.string = message.displayText
        copiedID = message.id
    }

    private struct ActionReview: Identifiable {
        let messageID: UUID
        let index: Int
        let action: CoachAction
        var id: String { "\(messageID)-\(index)" }
    }

    @ViewBuilder private func messageActions(_ message: CoachMessage) -> some View {
        let actions = (message.controls?.actions ?? []).filter { !$0.kind.isReadOnly }
        let proposal = message.proposal
        if !actions.isEmpty || proposal != nil {
            if message.appActionsCollapsed != true,
               message.id == messages.last(where: { $0.role == .assistant && $0.isError != true })?.id,
               (message.actionResults?.count ?? 0) < actions.count
                    || (proposal != nil && message.proposalStatus != "applied" && message.proposalStatus != "dismissed") {
                actionCards(message)
                proposalCard(message)
                Button("Hide actions", systemImage: "chevron.up") {
                    store.saveCoach { workspace in
                        guard var latest = workspace.current?.messages.first(where: { $0.id == message.id }) else { return }
                        latest.appActionsCollapsed = true
                        workspace.updateMessage(latest)
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.muted)
            } else {
                let result = message.actionResults?.values.first
                DisclosureGroup {
                    actionCards(message)
                    proposalCard(message)
                } label: {
                    Label(actions.count == 1 && proposal == nil ? (result ?? actions[0].title) : "App actions",
                          systemImage: result != nil ? "checkmark.circle" : "checklist")
                        .font(.subheadline.weight(.semibold))
                }
                .tint(Palette.muted)
            }
        }
    }

    @ViewBuilder private func actionCards(_ message: CoachMessage) -> some View {
        if let actions = message.controls?.actions, actions.contains(where: { !$0.kind.isReadOnly }) {
            let multipleSearches = actions.filter { $0.kind == .syncWorkoutVideo }.count > 1
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(actions.enumerated()).filter { !$0.element.kind.isReadOnly }, id: \.offset) { index, action in
                    VStack(alignment: .leading, spacing: 5) {
                        if let result = message.actionResults?[index] {
                            Label(result, systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(Palette.muted)
                        } else {
                            let details = cardDetails(action, message: message)
                            if action.kind == .createProgram, let draft = try? action.makeProgramDraft() {
                                Text(draft.name).font(.headline)
                                Text("\(draft.steps.filter { !$0.isRest }.count) workouts · \(draft.steps.filter { $0.isRest }.count) rest steps")
                                    .font(.subheadline).foregroundStyle(Palette.muted)
                            } else {
                                if !details.isEmpty { Text(details).font(.subheadline).foregroundStyle(Palette.muted) }
                            }
                            if let failure = message.failedActions?[index] {
                                Label(failure, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(Palette.danger)
                            }
                            if action.kind == .syncWorkoutVideo {
                                if store.videoSync.collectingFor == message.id {
                                    ProgressView("Searching for guides…").font(.subheadline)
                                } else if let summary = message.videoSearchStatus {
                                    Text(summary).font(.caption).foregroundStyle(Palette.muted)
                                }
                            }
                            if action.kind != .syncWorkoutVideo || multipleSearches
                                || (message.videoResults.isEmpty && store.videoSync.collectingFor != message.id) {
                                actionButton(action, message: message, index: index)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let sequence = message.pendingActionSequence, !sequence.writes.contains(where: { $0.action.kind == .createProgram }) {
                    let review = (sequence.writes + [sequence.navigation].compactMap { $0 }).map(\.action)
                    Button(review.contains(where: \.destructive) ? "Review all \(review.count) actions" : "Apply all \(review.count) actions",
                           systemImage: "checklist") {
                        composing = false
                        if review.contains(where: \.destructive) {
                            destination = .sequence(message.id, review)
                        } else {
                            do { _ = try store.performCoachSequence(messageID: message.id) }
                            catch { store.error = error.localizedDescription }
                        }
                    }
                    .buttonStyle(OutlineAction())
                    .disabled(sequence.writes.contains { store.coachActionsInFlight.contains("\(message.id)-\($0.index)") })
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: .rect(cornerRadius: 14))
        }
    }

    private func cardDetails(_ action: CoachAction, message: CoachMessage) -> String {
        if [.applyCoachProposal, .dismissCoachProposal].contains(action.kind),
           let item = try? store.coachWorkspace.proposalMessage(originID: message.id, selector: action.entryID),
           let proposal = item.proposal {
            return ([proposal.title] + ProgramChanges.summary(proposal)).joined(separator: "\n")
        }
        guard action.kind == .logSet, action.useSetDefaults == true,
              let exercise = try? action.activeSetExercise(in: store.log),
              let values = try? action.logSetInput(in: store.log) else { return action.details }
        let weight = values.weight.map { "\($0.formatted()) kg" } ?? "Bodyweight"
        let reserve = values.rir.map { "\($0 == 3 ? "3+" : String($0)) estimated RIR" }
        let form = values.goodForm ? "Good form" : "Flagged form"
        return [exercise.name, "\(values.reps) reps · \(weight)", reserve,
                values.isWarmup ? "Warm-up set" : "Working set", form].compactMap { $0 }.joined(separator: "\n")
    }

    @ViewBuilder
    private func actionButton(_ action: CoachAction, message: CoachMessage, index: Int) -> some View {
        let review = ActionReview(messageID: message.id, index: index, action: action)
        if action.kind == .createProgram {
            Button("Review program", systemImage: "list.bullet.rectangle") {
                composing = false
                destination = .programDraft(review)
            }.buttonStyle(.borderedProminent).tint(Palette.accent)
        } else if action.opensScreen {
            let multipleSearches = (message.controls?.actions ?? []).filter { $0.kind == .syncWorkoutVideo }.count > 1
            let hasPendingGuides = message.videoSearchRetryExercises?.isEmpty == false
            let videoButton = multipleSearches ? action.title
                : (hasPendingGuides ? "Resume guide search" : (message.videoResults.isEmpty ? "Find guides" : "Review videos"))
            Button(action.kind == .syncWorkoutVideo ? videoButton : action.title, systemImage: "arrow.up.right") {
                composing = false
                open(action, message: message, index: index)
            }.buttonStyle(OutlineAction())
                .disabled(action.kind == .syncWorkoutVideo && store.videoSync.busy)
        } else if action.destructive {
            Button(action.title, systemImage: action.symbol, role: .destructive) {
                composing = false
                destination = .action(review)
            }.buttonStyle(OutlineAction())
        } else if store.coachActionsInFlight.contains(review.id) {
            ProgressView("Saving…").font(.subheadline)
        } else {
            Button(action.inlineTitle, systemImage: "checkmark") {
                composing = false
                Task {
                    do { _ = try await store.performCoachAction(messageID: message.id, index: index) }
                    catch {
                        _ = store.recordCoachOutcome(messageID: message.id, index: index,
                                                     summary: error.localizedDescription, failed: true)
                    }
                }
            }.buttonStyle(.borderedProminent)
                .tint(Palette.accent)
        }
    }

    private func open(_ action: CoachAction, message: CoachMessage, index: Int) {
        switch action.kind {
        case .syncWorkoutVideo:
            let multipleSearches = (message.controls?.actions ?? []).filter { $0.kind == .syncWorkoutVideo }.count > 1
            if !multipleSearches, let remaining = message.videoSearchRetryExercises, !remaining.isEmpty {
                store.videoSync.start(store: store, coachMessageID: message.id, scope: message.videoSearchRetryScope ?? action.videoScope,
                                      matchOverride: message.videoSearchRetryMatch ?? action.videoMatch, exercises: remaining)
            } else if multipleSearches || message.videoResults.isEmpty {
                store.videoSync.start(store: store, action: action, messageID: message.id)
            }
            destination = .videos(message.id)
        case .shareWorkoutSummary:
            do {
                let entry = try action.summaryEntry(in: store.log)
                destination = .share(.init(text: WorkoutRecap.shareText(entry: entry, log: store.log),
                    title: "workout summary", messageID: message.id, index: index))
            } catch {
                _ = store.recordCoachOutcome(messageID: message.id, index: index, summary: error.localizedDescription, failed: true)
            }
        case .shareFile, .shareFileExample:
            do {
                guard let format = action.format else { throw FileFormatError.message("Choose a file format.") }
                let file: SharedFormat
                if action.kind == .shareFileExample {
                    let example = try ExportFormat(coachFormat: format)
                    file = SharedFormat(data: try FormatExamples.data(example), name: example == .csv ? "History.csv" : "Example.json",
                                        type: example == .csv ? .commaSeparatedText : .json)
                } else {
                    file = try WorkoutFileExport.file(format: format, log: store.log, program: action.program)
                }
                destination = .share(.init(fileURL: try file.temporaryURL(),
                                           title: action.kind == .shareFileExample ? "the \(format.label) example" : format.label,
                                           messageID: message.id, index: index))
            } catch {
                _ = store.recordCoachOutcome(messageID: message.id, index: index, summary: error.localizedDescription, failed: true)
            }
        case .exportFile, .importFile:
            guard let format = action.format, action.kind == .exportFile || format.supportsImport else {
                store.error = "Choose a supported file format."; return
            }
            destination = .file(CoachFileRequest(format: format, importing: action.kind == .importFile,
                                                 messageID: message.id, index: index, program: action.program))
        case .openScreen:
            store.queueCoachNavigation(action, messageID: message.id, index: index)
        default: break
        }
    }

}

struct CoachHistoryScreen: View {
    let store: WorkoutStore
    @Environment(\.dismiss) private var dismiss
    @State private var renaming: CoachConversation?
    @State private var removing: CoachConversation?
    @State private var title = ""
    @State private var failure: String?

    var body: some View {
            NavigationStack {
                List {
                    if store.coachWorkspace.conversations.isEmpty {
                        ContentUnavailableView("No saved chats", systemImage: "clock")
                    }
                    ForEach(store.coachWorkspace.conversations.sorted { $0.updatedAt > $1.updatedAt }) { conversation in
                        Button {
                            if store.saveCoach({ $0.selectedID = conversation.id }) { dismiss() }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(conversation.title).font(.headline)
                                    Text(conversation.updatedAt, style: .relative).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if store.coachBusy.contains(conversation.id) { ProgressView().accessibilityLabel("Coach is replying") }
                                if conversation.id == store.coachWorkspace.selectedID { Image(systemName: "checkmark.circle.fill") }
                            }
                        }
                        .contextMenu {
                            Button("Rename Chat", systemImage: "pencil") { title = conversation.title; renaming = conversation }
                            Button("Delete Chat", systemImage: "trash", role: .destructive) { removing = conversation }
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { removing = conversation }
                            Button("Rename") { title = conversation.title; renaming = conversation }
                        }
                    }
                    if let failure { Text(failure).foregroundStyle(.red) }
                }
                .alert("Rename Chat", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                    TextField("Title", text: $title)
                    Button("Cancel", role: .cancel) { renaming = nil }
                    Button("Save") {
                        do {
                            guard let id = renaming?.id else { return }
                            var workspace = store.coachWorkspace
                            try workspace.renameConversation(id, title: title)
                            if !store.saveCoach({ $0 = workspace }) { failure = store.error }
                        } catch { failure = error.localizedDescription }
                        renaming = nil
                    }
                }
                .confirmationDialog("Delete this chat and all its messages?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                    Button("Delete Chat", role: .destructive) {
                        if let id = removing?.id {
                            store.cancelCoach(in: id)
                            if !store.saveCoach({ $0.deleteConversation(id) }) { failure = store.error }
                        }
                        removing = nil
                    }
                }
                .navigationTitle("Chat history")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
    }
}

struct ProposalReview: View {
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
                    if let plan = try? message.programForProposal(in: store.log),
                       let after = try? ProgramChanges.applying(proposal, to: plan) {
                        ForEach(Array(plan.steps.enumerated()), id: \.offset) { index, before in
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
                        if after.deloadEveryWeeks != plan.deloadEveryWeeks {
                            Text("Deload interval: \(plan.deloadEveryWeeks) → \(after.deloadEveryWeeks) weeks")
                        }
                    } else { Text("This suggestion no longer matches your program. Ask the Coach to update it.") }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let proposal = message.proposal, let plan = try? message.programForProposal(in: store.log),
                   ProgramChanges.validate(proposal, program: plan).isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        if store.log.active != nil {
                            Label("Finish or discard your workout first.", systemImage: "lock")
                                .font(.footnote).foregroundStyle(Palette.muted)
                        }
                        Button("Apply to future workouts", systemImage: "checkmark.circle.fill") {
                            store.applyProposal(message: message)
                            if store.coachWorkspace.conversations.flatMap(\.messages)
                                .first(where: { $0.id == message.id })?.proposalStatus == "applied" { dismiss() }
                        }.buttonStyle(PrimaryButton()).disabled(store.log.active != nil)
                    }.padding(16).background(Palette.paper)
                }
            }
            .navigationTitle("Review changes")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func line(_ lift: Exercise) -> String {
        "\(lift.name) · \(lift.sets) × \(lift.low)–\(lift.high)\(lift.perLeg ? " each leg" : "") · \(lift.restSeconds)s · \(lift.category.rawValue) · \(ExerciseCatalog.muscleCaption(for: lift) ?? "Muscles not set")"
    }
}
#endif
