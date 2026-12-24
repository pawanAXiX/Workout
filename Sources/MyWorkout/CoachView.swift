#if os(iOS)
import SwiftUI
import WorkoutCore
import PhotosUI
import UniformTypeIdentifiers
import PDFKit

struct CoachView: View {
    let store: WorkoutStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @FocusState private var composing: Bool
    var close: (() -> Void)? = nil
    var initialPrompt: String? = nil
    var loggerTarget: CoachLoggerTarget? = nil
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
    @State private var pendingRequest: CoachReplyRequest?
    @State private var consentConversation: UUID?
    @State private var sendIssue: String?
    @State private var atBottom = true
    @State private var pendingConversion: CoachMessage?
    @State private var pendingFoodAnalysis = false
    @State private var copiedID: UUID?
    @State private var guideUpdate: String?
    @State private var clear = false
    @State private var sidebarFailure: String?
    @State private var foodPhoto = false
    @State private var openFoodPhotoAfterConsent = false
    @State private var photoSelection: PhotosPickerItem?
    @State private var filePicker = false
    private var draftAttachments: [CoachAttachment] {
        get { conversationID.flatMap { store.coachAttachmentDrafts[$0] } ?? (conversationID == nil ? store.coachEmptyAttachments : []) }
        nonmutating set { if let id = conversationID { store.coachAttachmentDrafts[id] = newValue } else { store.coachEmptyAttachments = newValue } }
    }
    private var draftPhoto: Data? {
        get { if let id = conversationID { return store.coachPhotoDrafts[id] }; return store.coachEmptyPhoto }
        nonmutating set { if let id = conversationID { store.coachPhotoDrafts[id] = newValue } else { store.coachEmptyPhoto = newValue } }
    }
    @State private var attachmentLoading = false
    @State private var showAttachmentOptions = false
    @State private var addingProvider: AIProvider?

    private var messages: [CoachMessage] { store.coachWorkspace.current?.messages ?? [] }
    private var usesSplitLayout: Bool { horizontalSizeClass == .regular && close == nil }
    private var contentWidth: CGFloat { usesSplitLayout ? 720 : Palette.pageWidth }
    private var coachPrivacy: CoachPrivacy { store.log.coachPrivacy ?? CoachPrivacy() }

    var body: some View {
        Group {
            if usesSplitLayout {
                NavigationSplitView {
                    conversationSidebar
                        .navigationSplitViewColumnWidth(min: 280, ideal: 320, max: 380)
                } detail: {
                    NavigationStack { conversationPane }
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack { conversationPane }
            }
        }
        .sheet(item: $destination, onDismiss: {
            resetPendingConsent()
            store.setCoachOverlay(overlayToken, presented: false)
            if openFoodPhotoAfterConsent {
                openFoodPhotoAfterConsent = false
                foodPhoto = draftPhoto != nil
            }
        }) { route in
            sheet(route)
        }
        .alert("Delete this conversation?", isPresented: $clear) {
            Button("Cancel", role: .cancel) {}
            Button("Delete chat", role: .destructive) {
                if let id = conversationID, !store.coachBusy.contains(id), store.saveCoach({ $0.clearCurrent() }) {
                    store.coachDrafts[id] = nil
                    store.coachAttachmentDrafts[id] = nil; store.coachPhotoDrafts[id] = nil
                }
            }
        } message: { Text("Your other conversations will stay in History.") }
        .onAppear {
            if let initialPrompt, !appliedInitialPrompt {
                appliedInitialPrompt = true
                if input.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                    input.wrappedValue = initialPrompt
                } else {
                    pendingRequest = nil
                    // Keep the user's draft and append the contextual question for review.
                    input.wrappedValue += "\n\n" + initialPrompt
                }
            }
        }
        .onChange(of: destination?.id) { _, item in if item != nil { store.setCoachOverlay(overlayToken,presented:true) } }
        .onChange(of: conversationID) { _, _ in guideUpdate = nil; sendIssue = nil }
        .onChange(of: input.wrappedValue) { _, _ in sendIssue = nil }
        .onChange(of: store.log.activeProvider?.id) { _, _ in sendIssue = nil }
        .onChange(of: composing) { _, focused in onComposerFocus(focused) }
        .onDisappear { onComposerFocus(false); store.setCoachOverlay(overlayToken, presented:false) }
    }

    private var conversationPane: some View {
        VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            if let provider = store.log.activeProvider {
                                Button { destination = .providers } label: {
                                    Label(store.coachWorkspace.consentedProviders.contains(provider.id)
                                          ? (coachPrivacy.workouts ? "Workout history shared · You review changes" : "History sharing off · You review changes")
                                          : "Sharing not yet authorized", systemImage: "lock.shield")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(Palette.ink)
                                        .padding(10)
                                        .frame(minHeight: 44)
                                        .background(Palette.peach, in: .rect(cornerRadius: 12))
                                }.buttonStyle(WorkoutRowButtonStyle())
                            }
                            if messages.isEmpty { chatIntro }
                            ForEach(messages) { message in
                                bubble(message).id(message.id)
                            }
                            if busy {
                                ProgressView("Coach is working…")
                                    .foregroundStyle(Palette.muted)
                            }
                            followUps
                            Color.clear.frame(height: 1).id("bottom")
                                .onAppear { atBottom = true }
                                .onDisappear { atBottom = false }
                        }
                        .padding(Palette.pageInset)
                        .frame(maxWidth: contentWidth)
                        .frame(maxWidth: .infinity)
                    }
                    .contentShape(Rectangle())
                    .simultaneousGesture(TapGesture().onEnded { composing = false })
                    .scrollDismissesKeyboard(.interactively)
                    .overlay(alignment: .bottomTrailing) {
                        if !atBottom && !messages.isEmpty {
                            messageIcon("Jump to Latest", symbol: "arrow.down") {
                                proxy.scrollTo("bottom", anchor: .bottom)
                            }
                            .background(Palette.surface, in: .circle)
                            .padding(12)
                        }
                    }
                    .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
                    .onChange(of: messages.last?.id) { _, _ in
                        guard let message = messages.last else { return }
                        if message.role == .assistant {
                            WorkoutAccessibility.announce(message.isError == true ? message.displayText : "Coach reply is ready")
                        }
                        if atBottom || message.role == .user {
                            if reduceMotion { proxy.scrollTo("bottom", anchor: .bottom) }
                            else { withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
                        }
                    }
                    .onChange(of: conversationID) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                }
                composer
            }
            .background(Palette.paper)
            .navigationTitle(store.coachWorkspace.current?.title ?? "Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        composing = false
                        destination = .providers
                    } label: {
                        Label(store.log.activeProvider?.name ?? "Add Provider", systemImage: "cpu")
                            .font(WorkoutDesign.font(.footnote, bold: true))
                            .lineLimit(1)
                            .frame(minHeight: 44)
                    }
                    .accessibilityLabel(store.log.activeProvider.map { "AI provider: \($0.name)" } ?? "Add AI Provider")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if let close { Button("Done", action: close) }
                    else {
                        Button("New Chat", systemImage: "square.and.pencil", action: newChat)
                            .labelStyle(.iconOnly)
                    }
                    Menu {
                        Button("Chat History", systemImage: "clock.arrow.circlepath") { destination = .history }
                        if close != nil { Button("New Chat", systemImage: "square.and.pencil", action: newChat) }
                        let items = store.coachVideos()
                        if !items.isEmpty { Section { guideActions(items) } }
                        if composing {
                            Button("Hide Keyboard", systemImage: "keyboard.chevron.compact.down") { composing = false }
                        }
                        Button(role: .destructive) { clear = true } label: {
                            Label("Delete Conversation", systemImage: "trash")
                        }
                            .disabled(conversationID == nil || busy)
                    } label: {
                        Label("Chat Options", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                    }
                }
            }
    }

    private var conversationSidebar: some View {
        List {
            Button("New Chat", systemImage: "square.and.pencil", action: newChat)
            ForEach(store.coachWorkspace.conversations.sorted { $0.updatedAt > $1.updatedAt }) { conversation in
                Button {
                    composing = false
                    if store.saveCoach(reportFailure: false, { $0.selectedID = conversation.id }) {
                        sidebarFailure = nil
                    } else { sidebarFailure = "The chat couldn’t be opened. Try again." }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(conversation.title).font(.headline)
                            Text(conversation.updatedAt, style: .relative).font(.caption).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        if store.coachBusy.contains(conversation.id) { ProgressView().accessibilityLabel("Coach is replying") }
                        if conversation.id == conversationID {
                            Image(systemName: "checkmark").accessibilityHidden(true)
                        }
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityAddTraits(conversation.id == conversationID ? .isSelected : [])
            }
            if let sidebarFailure { WorkoutIssue(message: sidebarFailure) }
        }
        .workoutFormSurface()
        .navigationTitle("Chats")
    }

    private var chatIntro: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.log.activeProvider == nil {
                Text("Log a workout or meal").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text("Enter a set or meal below. Connect a provider for personalized advice.")
                    .foregroundStyle(Palette.muted)
                Button("Connect a provider", systemImage: "link") { destination = .providers }
                    .buttonStyle(OutlineAction())
            } else {
                Text("How can I help?").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                ForEach(CoachPreset.all.prefix(3)) { preset in presetRow(preset) }
                DisclosureGroup("More examples") {
                    ForEach(CoachPreset.all.dropFirst(3)) { preset in presetRow(preset) }
                }.font(.body.weight(.medium)).padding(.vertical, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func presetRow(_ preset: CoachPreset) -> some View {
        Button { applyPreset(preset) } label: {
            HStack(spacing: 12) {
                Image(systemName: preset.symbol).foregroundStyle(Palette.accent).frame(minWidth: 26)
                Text(preset.title).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.left").foregroundStyle(Palette.muted).font(.footnote)
            }
            .padding(.vertical, 8).frame(minHeight: 48).contentShape(.rect)
        }
        .buttonStyle(WorkoutRowButtonStyle())
        .accessibilityLabel(Text(preset.accessibilityLabel))
        .accessibilityHint(Text(preset.accessibilityHint))
        .disabled(busy)
        Divider().accessibilityHidden(true)
    }

    private func newChat() {
        composing = false
        let unattachedDraft = conversationID == nil ? store.coachEmptyDraft : ""
        let unattachedAttachments = conversationID == nil ? store.coachEmptyAttachments : []
        let unattachedPhoto = conversationID == nil ? store.coachEmptyPhoto : nil
        var previousID: UUID?
        if store.saveCoach({ workspace in
            if !unattachedDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !unattachedAttachments.isEmpty {
                workspace.newConversation()
                previousID = workspace.selectedID
            }
            workspace.newConversation()
        }) {
            if let previousID {
                store.coachDrafts[previousID] = unattachedDraft
                store.coachAttachmentDrafts[previousID] = unattachedAttachments
                store.coachPhotoDrafts[previousID] = unattachedPhoto
            }
            store.coachEmptyDraft = ""; store.coachEmptyAttachments = []; store.coachEmptyPhoto = nil
        }
    }

    private func insertSuggestion(_ suggestion: String) {
        let draft = input.wrappedValue
        input.wrappedValue = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? suggestion : draft + "\n\n" + suggestion
        composing = true
    }

    private func applyPreset(_ preset: CoachPreset) {
        let draft = input.wrappedValue
        input.wrappedValue = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? preset.request : draft + "\n\n" + preset.request
        composing = true
    }

    @ViewBuilder
    private func guideActions(_ items: [CoachVideoItem]) -> some View {
        Button("Videos (\(items.count))", systemImage: "play.rectangle") {
            composing = false
            destination = .videos(nil)
        }
        Button("Update all guides", systemImage: "bookmark") {
            composing = false
            if let changed = store.saveCoachGuides(items) {
                guideUpdate = changed == 0 ? "Your matched guides are already up to date." : "Updated \(changed) exercise guide\(changed == 1 ? "" : "s")."
            } else { guideUpdate = "The guides couldn’t be saved." }
        }
        .disabled(store.preferredGuideAssignments(items).isEmpty)
    }

    @ViewBuilder private var followUps: some View {
        if !busy, let latest = messages.last, latest.role == .assistant,
           !latest.followUps.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Suggested replies", systemImage: "text.bubble").font(.subheadline.bold())
                ForEach(latest.followUps, id: \.self) { reply in
                    Button(reply) { insertSuggestion(reply) }.buttonStyle(OutlineAction())
                    .accessibilityHint("Puts this suggestion in the message field")
                }
            }.padding(.top, 4)
        }
    }

    private var composer: some View {
        let replying = busy
        let canSend = (!input.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !draftAttachments.isEmpty) && !attachmentLoading
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 8))
        return VStack(alignment: .leading, spacing: 8) {
            if let sendIssue { WorkoutIssue(message: sendIssue) }
            if let guideUpdate { Text(guideUpdate).font(.footnote).foregroundStyle(Palette.muted) }
            if !draftAttachments.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(draftAttachments) { attachment in
                            Button {
                                draftAttachments.removeAll { $0.id == attachment.id }
                                if attachment.kind == .photo { draftPhoto = nil }
                            } label: {
                                HStack(spacing: 6) {
                                    if attachment.kind == .photo, let photo = draftPhoto, let image = UIImage(data: photo) {
                                        Image(uiImage: image).resizable().scaledToFill().frame(width: 32, height: 32).clipShape(.rect(cornerRadius: 8))
                                    } else { Image(systemName: attachment.kind == .workouts ? "dumbbell" : "doc.text") }
                                    Text(attachment.name).lineLimit(1)
                                    Image(systemName: "xmark.circle.fill")
                                }.padding(.horizontal, 8).frame(minHeight: 44).background(Palette.surface, in: .rect(cornerRadius: 12))
                            }
                                .accessibilityLabel("Remove \(attachment.name)")
                        }
                    }.font(.footnote)
                }
                if draftPhoto != nil {
                    Button("Calculate Nutrients", systemImage: "fork.knife") {
                        guard let provider = store.log.activeProvider else {
                            sendIssue = "Choose an AI provider before calculating nutrients."
                            destination = .providers; return
                        }
                        guard store.coachWorkspace.consentedProviders.contains(provider.id) else {
                            consentConversation = conversationID; pendingFoodAnalysis = true
                            destination = .consent(provider); return
                        }
                        foodPhoto = true
                    }
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .foregroundStyle(CoachActionPhase.applied.foreground)
                    .background(CoachActionPhase.applied.surface, in: .capsule)
                }
            }
            if attachmentLoading { ProgressView("Preparing attachment…") }
            if showAttachmentOptions {
                (textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))) {
                    PhotosPicker(selection: $photoSelection, matching: .images) {
                        Label("Photos", systemImage: "photo.on.rectangle")
                    }
                    Button("Files", systemImage: "folder") { filePicker = true }
                    Menu("Workout Logs", systemImage: "dumbbell") {
                        Button("All Past Workouts") { attachWorkouts(nil) }
                        ForEach(store.log.program.steps.filter { !$0.isRest }) { step in
                            Button("All \(step.name) Logs") { attachWorkouts(step) }
                        }
                        Menu("By Year") {
                            ForEach(Array(Set(store.log.visibleHistory.map { Calendar.current.component(.year, from: $0.started) })).sorted(by: >), id: \.self) { year in
                                Button("\(String(year)) Workouts") { attachWorkouts(nil, year: year) }
                            }
                        }
                    }
                }
                .font(.footnote.weight(.semibold))
                .labelStyle(.titleAndIcon)
                .frame(minHeight: 44)
            }
            layout {
                Button { showAttachmentOptions.toggle() } label: {
                    Image(systemName: showAttachmentOptions ? "xmark" : "plus").font(.body.weight(.medium)).frame(minWidth: 44, minHeight: 44)
                        .foregroundStyle(Palette.accent).contentShape(.rect)
                }
                .accessibilityLabel(showAttachmentOptions ? "Hide attachments" : "Add attachment")
                .disabled(busy || attachmentLoading)
                .sheet(isPresented: $foodPhoto) {
                    NavigationStack {
                        FoodPhotoView(store: store, initialPhoto: draftPhoto) { entry in store.addCoachFoodPhoto(entry) }
                    }
                }
                .fileImporter(isPresented: $filePicker, allowedContentTypes: [.plainText, .pdf, .image, .json, .commaSeparatedText]) { result in
                    switch result {
                    case .success(let url): attachFile(url)
                    case .failure(let error): sendIssue = error.localizedDescription
                    }
                }
                .onChange(of: photoSelection) { _, item in
                    guard let item else { return }
                    let origin = conversationID
                    attachmentLoading = true
                    Task {
                        defer { attachmentLoading = false; photoSelection = nil }
                        do {
                            guard let bytes = try await item.loadTransferable(type: Data.self) else { throw NetworkFailure.unreadable }
                            let photo = try await Task.detached { try FoodPhotoImage.prepare(bytes) }.value
                            guard origin == conversationID else { sendIssue = "The chat changed. Choose the photo again."; return }
                            draftPhoto = photo
                            draftAttachments.removeAll { $0.kind == .photo }
                            draftAttachments.append(.init(kind: .photo, name: "Photo"))
                        } catch { sendIssue = error.localizedDescription }
                    }
                }
                WorkoutField(title: "Message to Coach", focused: composing, showsTitle: false, activate: { composing = true }) {
                    TextField("Message Coach", text: input, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(1...5)
                        .focused($composing)
                }
                Button {
                    if replying { store.cancelCoach(in: conversationID) }
                    else { send(input.wrappedValue) }
                } label: {
                    Label(replying ? "Stop Reply" : "Send Message", systemImage: replying ? "stop.fill" : "arrow.up")
                        .labelStyle(.iconOnly)
                        .font(.body.bold())
                        .frame(minWidth: 48, minHeight: 48)
                        .foregroundStyle(Palette.onAccent)
                        .background(Palette.accent, in: .circle)
                        .opacity(replying || canSend ? 1 : 0.45)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(replying ? "Stop reply" : "Send message")
                .disabled(!replying && !canSend)
            }
            .padding(.vertical, 4)
        }
        .padding(.horizontal, Palette.pageInset).padding(.vertical, 8)
        .frame(maxWidth: contentWidth)
        .frame(maxWidth: .infinity)
        .background(Palette.paper)
        .overlay(alignment: .top) { Rectangle().fill(Palette.rule).frame(height: 1).allowsHitTesting(false) }
    }

    private var providerPicker: some View {
        NavigationStack {
            List {
                Section("AI Providers") {
                    let providers = store.log.aiProviders ?? []
                    if providers.isEmpty {
                        Text("Add a provider and choose a model to get training advice.")
                            .foregroundStyle(Palette.muted)
                    }
                    ForEach(providers) { provider in
                        let active = store.log.activeProvider?.id == provider.id
                        let hasKey = store.coachClient(provider, reportMissingKey: false) != nil
                        let ready = !provider.model.isEmpty && hasKey
                        let status = provider.model.isEmpty ? "Choose a model" : hasKey ? provider.model : "API key needed"
                        Button {
                            var log = store.log
                            log.setActiveProvider(provider.id)
                            if store.commit(log, reportFailure: false) {
                                destination = nil
                                WorkoutAccessibility.announce("\(provider.name) selected")
                            } else {
                                sendIssue = "The provider selection couldn’t be saved."
                                destination = nil
                            }
                        } label: {
                            WorkoutSettingsRow(provider.name, symbol: active ? "checkmark.circle.fill" : "circle",
                                               detail: active ? "Selected · " + status : status, showsDisclosure: false)
                        }
                        .buttonStyle(WorkoutRowButtonStyle())
                        .disabled(!ready)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
                Section {
                    if (store.log.aiProviders ?? []).isEmpty {
                        Button("Add AI Provider", systemImage: "plus") {
                            var draft = AIProvider(name: "OpenAI", kind: .openai)
                            draft.isActive = true
                            addingProvider = draft
                        }
                    } else {
                        NavigationLink { AIProviderSettings(store: store) } label: {
                            Label("AI Coach Settings", systemImage: "gearshape")
                        }
                    }
                }
            }
            .workoutFormSurface()
            .navigationTitle("AI Provider")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $addingProvider) { AIProviderForm(store: store, provider: $0) }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { destination = nil } } }
        }
    }

    private func consentToggle(_ title: String, key: WritableKeyPath<CoachPrivacy, Bool>) -> some View {
        Toggle(title, isOn: Binding(get: { coachPrivacy[keyPath: key] }, set: { enabled in
            _ = store.update {
                var privacy = $0.coachPrivacy ?? CoachPrivacy()
                privacy[keyPath: key] = enabled
                $0.coachPrivacy = privacy
            }
        }))
    }

    @ViewBuilder private func sheet(_ route: Destination) -> some View {
        switch route {
        case let .programDraft(review):
            CoachProgramReview(action: review.action, store: store) { program in
                try await executeAction(review, reviewedProgram: program)
            }
        case .providers:
            providerPicker
        case .history:
            CoachHistoryScreen(store: store)
        case let .consent(provider):
                NavigationStack {
                    Form {
                        Text("Coach shares your enabled workout, body, nutrition and program data with \(provider.name). Account credentials and API keys are excluded from the generated app context.")
                        Text("You control the included data in Settings → AI Coach. Messages and any attached photos, files, or workout logs are sent to this provider. File text and workout attachments are saved with the chat for retry; photo bytes stay only in memory and are not backed up.").foregroundStyle(.secondary)
                        Section("Include in Coach context") {
                            consentToggle("Workout history", key: \.workouts)
                            consentToggle("Body measurements", key: \.body)
                            consentToggle("Nutrition", key: \.nutrition)
                            consentToggle("Program", key: \.program)
                        }
                        Button("Allow") {
                            if store.saveCoach({ $0.consentedProviders.insert(provider.id) }) {
                                let request = pendingRequest
                                let conversion = pendingConversion
                                let analyzeFood = pendingFoodAnalysis
                                let sameContext = consentConversation == conversationID && store.log.activeProvider?.id == provider.id
                                resetPendingConsent()
                                destination = nil
                                guard sameContext else {
                                    sendIssue = "The chat or provider changed. Send the request again."
                                    return
                                }
                                if let conversion { store.convertCoach(conversion, provider: provider) }
                                else if let request { perform(request, provider: provider) }
                                else if analyzeFood { openFoodPhotoAfterConsent = true }
                            }
                        }.buttonStyle(PrimaryButton())
                        Button("Not now", role: .cancel) { resetPendingConsent(); destination = nil }
                    }
                    .workoutFormSurface()
                    .navigationTitle("Share with \(provider.name)?")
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
                try await executeAction(review)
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
                    if message.isError == true {
                        Label(message.wasStopped == true ? "Reply Stopped" : "Couldn’t Get a Reply",
                              systemImage: message.wasStopped == true ? "stop.circle" : "exclamationmark.circle")
                            .font(WorkoutDesign.font(.footnote, bold: true))
                            .foregroundStyle(message.wasStopped == true ? Palette.muted : Palette.danger)
                    }
                    if let attachments = message.attachments {
                        ForEach(attachments) { attachment in
                            Label(attachment.name, systemImage: attachment.kind == .photo ? "photo" : "doc")
                                .font(.footnote)
                        }
                    }
                    if message.wasStopped != true {
                        Text((try? AttributedString(markdown: message.displayText,
                         options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(message.displayText))
                        .font(WorkoutDesign.font(.body))
                        .foregroundStyle(message.role == .user ? Palette.heroText : Palette.ink)
                            .textSelection(.enabled)
                    }
                }
                .padding(14)
                .foregroundStyle(message.role == .user ? Palette.heroText : Palette.ink)
                .background(message.role == .user ? Palette.hero : Palette.surface,
                            in: .rect(cornerRadius: Palette.panelRadius))
                .contextMenu {
                    if message.isError != true && !message.displayText.isEmpty { Button("Copy", systemImage: "doc.on.doc") { copy(message) } }
                    if message.canConvert && message.proposalStatus != "dismissed" {
                        Button("Prepare Program Changes") { convert(message) }.disabled(busy)
                    }
                }
                if message.role == .assistant { Spacer(minLength: 12) }
            }
            let canCopy = !message.displayText.isEmpty && message.isError != true
            let canRegenerate = store.coachWorkspace.current?.regeneratableMessageID == message.id
            if canCopy || canRegenerate {
                HStack(spacing: 4) {
                    if canCopy {
                        messageIcon(copiedID == message.id ? "Copied" : "Copy",
                                    symbol: copiedID == message.id ? "checkmark" : "doc.on.doc") { copy(message) }
                    }
                    if canRegenerate {
                        messageIcon("Regenerate Reply", symbol: "arrow.clockwise") { request(.regenerate(message.id)) }
                            .disabled(busy)
                    }
                }
            }
            if !busy && store.coachWorkspace.current?.recoverableMessageID == message.id {
                if message.role == .user {
                    Text("This message is waiting for a reply.").font(.footnote).foregroundStyle(Palette.muted)
                }
                Button("Retry") { request(.retry(message.id)) }.buttonStyle(OutlineAction())
            }
            if message.isAlternativeReply == true && message.isError != true {
                Text("Alternative Reply").font(.footnote).foregroundStyle(Palette.muted)
            }
            if message.role == .assistant && message.isError != true {
                if !message.videoResults.isEmpty || store.videoSync.collectingFor == message.id {
                    Button(message.videoResults.isEmpty ? "View Guide Search" : "Videos (\(message.videoResults.count))") {
                        composing = false
                        destination = .videos(message.id)
                    }.buttonStyle(OutlineAction())
                }
                if message.isAlternativeReply != true { messageActions(message) }
                if let status = store.coachConversionStatus[message.id] { Text(status).font(.caption).foregroundStyle(.secondary) }
            }
        }.frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
    }

    @ViewBuilder private func proposalCard(_ message: CoachMessage) -> some View {
        if let proposal = message.proposal, !proposal.changes.isEmpty {
            let issues = proposalIssues(message, proposal: proposal)
            let phase: CoachActionPhase = switch message.proposalStatus {
            case "applied": .applied
            case "dismissed": .dismissed
            default: issues.isEmpty ? .pending : .failed
            }
            let applied = message.proposalStatus == "applied"
            let dismissed = message.proposalStatus == "dismissed"
            let pending = !applied && !dismissed && issues.isEmpty
            VStack(alignment: .leading, spacing: 12) {
                Text(pending ? "PROPOSED CHANGE" : phase.rawValue.uppercased())
                    .font(.caption.weight(.semibold)).tracking(0.8)
                    .foregroundStyle(pending ? Palette.accent : phase.foreground)
                Text(proposal.title)
                    .font(.title2.bold())
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let receipt = message.changeReceipt {
                    DisclosureGroup(message.proposalUndone == true ? "Undone change receipt" : "Change receipt") {
                        CoachReceiptDetails(receipt: receipt)
                    }
                }
                if applied {
                    if let reason = proposal.reason {
                        Text(reason).font(.subheadline).foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Applied to future workouts.")
                    if store.coachWorkspace.lastAppliedMessageID == message.id {
                        Button("Undo") { store.undoCoachChange() }
                            .buttonStyle(OutlineAction())
                            .disabled(store.log.active != nil)
                    }
                } else if pending {
                    let summaries = ProgramChanges.summary(proposal)
                    ForEach(Array(proposal.changes.enumerated()), id: \.offset) { index, change in
                        if change.op == "replace_exercise", let old = change.exercise, let replacement = change.with {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 10) {
                                    Text(old).font(.headline).strikethrough()
                                    Spacer(minLength: 8)
                                    if let target = proposedOldTarget(step: change.step, exercise: old) {
                                        Text(target).font(.subheadline.weight(.semibold)).monospacedDigit()
                                    }
                                }
                                .foregroundStyle(Palette.muted)
                                .padding(.horizontal, 12).padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Palette.insetSurface, in: .rect(cornerRadius: Palette.fieldRadius))
                                .accessibilityElement(children: .combine)
                                .accessibilityLabel("Remove \(old) from \(change.step ?? "program")")

                                HStack(alignment: .center, spacing: 10) {
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill(Palette.accent)
                                        .frame(width: 3, height: 40)
                                        .accessibilityHidden(true)
                                    Text(replacement.name).font(.headline).foregroundStyle(Palette.ink)
                                    Spacer(minLength: 8)
                                    Text("\(replacement.sets) × \(replacement.repsMin)–\(replacement.repsMax)")
                                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                                        .foregroundStyle(Palette.ink)
                                }
                                .padding(.horizontal, 12).padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Palette.peach, in: .rect(cornerRadius: Palette.fieldRadius))
                                .accessibilityElement(children: .combine)
                                .accessibilityLabel("Add \(replacement.name), \(replacement.sets) sets of \(replacement.repsMin) to \(replacement.repsMax) reps")
                            }
                        } else {
                            Text(summaries[index])
                                .font(.subheadline)
                                .padding(.horizontal, 12).padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Palette.insetSurface, in: .rect(cornerRadius: Palette.fieldRadius))
                        }
                    }
                    if let reason = proposal.reason {
                        Text(reason).font(.subheadline).foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if store.log.active != nil {
                        Text("Finish or discard your workout first.").font(.caption).foregroundStyle(Palette.muted)
                    }
                    let buttonLayout = textSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
                    buttonLayout {
                        Button("Review changes") {
                            composing = false
                            destination = .review(message)
                        }
                        .buttonStyle(PrimaryButton(color: Palette.hero, foreground: Palette.heroText))
                        Button {
                            store.saveCoach { workspace in _ = try? workspace.dismissProposal(messageID: message.id) }
                        } label: {
                            Text("Not now")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Palette.muted)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .contentShape(.rect)
                        }
                        .buttonStyle(WorkoutRowButtonStyle())
                    }
                } else if !dismissed {
                    if let reason = proposal.reason {
                        Text(reason).font(.subheadline).foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(issues, id: \.self) { Text($0).font(.subheadline) }
                    Button("Ask the Coach to fix this") {
                        request(.send("Please fix your suggestion: " + issues.joined(separator: "; ")))
                    }.disabled(busy)
                    Button("Dismiss suggestion") {
                        store.saveCoach { workspace in _ = try? workspace.dismissProposal(messageID: message.id) }
                    }.buttonStyle(OutlineAction())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(pending ? Palette.surface : phase.surface, in: .rect(cornerRadius: Palette.panelRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Palette.panelRadius)
                    .strokeBorder(pending ? Palette.rule : phase.foreground.opacity(0.25), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        } else if !ProgramChanges.extract(message.text).blocks.isEmpty {
            Text("Suggestion couldn’t be read").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func proposedOldTarget(step: String?, exercise: String?) -> String? {
        guard let step, let exercise,
              let session = store.log.program.steps.first(where: { $0.name == step }),
              let lift = session.exercises.first(where: { $0.name == exercise }) else { return nil }
        return lift.target
    }

    private func messageIcon(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .tint(Palette.muted)
    }

    private func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!text.isEmpty || !draftAttachments.isEmpty), !busy else { return }
        composing = false
        guard draftAttachments.reduce(0, { $0 + ($1.content?.utf8.count ?? 0) }) <= 85_000 else {
            sendIssue = "The attachments are too large together. Remove one or choose a smaller workout history."; return
        }
        let draft = input
        if draftAttachments.isEmpty, let saved = store.runLocalCoachCommand(text) {
            if saved && draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines) == text {
                draft.wrappedValue = ""
            }
            return
        }
        if draftAttachments.isEmpty { request(.send(text)) }
        else { request(.sendAttached(text.isEmpty ? "Please review the attached material." : text, draftAttachments, draftPhoto)) }
    }

    private func request(_ request: CoachReplyRequest) {
        guard !busy else { return }
        composing = false
        sendIssue = nil
        guard let provider = store.log.activeProvider else {
            sendIssue = "Choose an AI provider to send this request."
            destination = .providers
            return
        }
        guard store.coachWorkspace.consentedProviders.contains(provider.id) else {
            consentConversation = conversationID
            pendingRequest = request
            pendingConversion = nil
            destination = .consent(provider)
            return
        }
        perform(request, provider: provider)
    }

    private func perform(_ request: CoachReplyRequest, provider: AIProvider) {
        let draft = input
        let draftID = conversationID
        if let issue = store.sendCoach(request, provider: provider, loggerTarget: loggerTarget) {
            sendIssue = issue
            WorkoutAccessibility.announce(issue)
        } else if case .sendAttached = request {
            draft.wrappedValue = ""
            if let draftID { store.coachAttachmentDrafts[draftID] = nil; store.coachPhotoDrafts[draftID] = nil }
            else { store.coachEmptyAttachments = []; store.coachEmptyPhoto = nil }
        } else if case let .send(text) = request,
                  draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines) == text {
            draft.wrappedValue = ""
        }
    }

    private func attachWorkouts(_ step: TrainingSession?, year: Int? = nil) {
        let entries = store.log.visibleHistory.filter { entry in
            !entry.session.isRest && (year == nil || Calendar.current.component(.year, from: entry.started) == year)
                && (step == nil || (entry.programID == store.log.program.id && entry.session.id == step?.id))
        }
        guard !entries.isEmpty else {
            sendIssue = "There are no past logs for this selection."
            return
        }
        do {
            let rows: [[String: Any]] = entries.map { entry in
                let exercises: [[String: Any]] = entry.session.exercises.map { lift in
                    let sets: [[String: Any]] = entry.visibleSets(for: lift).map { set in
                        ["id": set.id.uuidString, "reps": set.reps, "kg": set.weight as Any? ?? NSNull(),
                         "rirIsEstimated": set.recommendedReps != nil, "rir": set.rir as Any? ?? NSNull(), "warmup": set.isWarmup, "goodForm": set.goodForm]
                    }
                    return ["name": lift.name, "exerciseID": lift.exerciseID.uuidString, "sets": sets]
                }
                return ["id": entry.id.uuidString, "programID": entry.programID.uuidString,
                        "workoutID": entry.session.id.uuidString, "workout": entry.session.name,
                        "date": ISO8601DateFormatter().string(from: entry.started),
                        "completed": entry.completed != nil, "deload": entry.isDeload,
                        "note": entry.note as Any? ?? NSNull(), "exercises": exercises]
            }
            let data = try JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys])
            guard data.count <= 85_000 else { throw FileFormatError.message("This history is too large. Choose a workout or a year from Workout History.") }
            let name = step.map { "All \($0.name) Logs" } ?? year.map { "\(String($0)) Workouts" } ?? "All Past Workouts"
            draftAttachments.removeAll { $0.kind == .workouts && $0.name.hasPrefix(name + " ·") }
            draftAttachments.append(.init(kind: .workouts, name: "\(name) · \(entries.count) sessions", content: String(decoding: data, as: UTF8.self)))
            sendIssue = nil
        } catch { sendIssue = error.localizedDescription }
    }

    private func attachFile(_ url: URL) {
        let origin = conversationID
        attachmentLoading = true
        Task {
            defer { attachmentLoading = false }
            do {
                let (attachment, photo) = try await Task.detached { try Self.readAttachment(url) }.value
                guard origin == conversationID else { sendIssue = "The chat changed. Choose the file again."; return }
                if let photo {
                    draftPhoto = photo
                    draftAttachments.removeAll { $0.kind == .photo }
                }
                draftAttachments.append(attachment)
                sendIssue = nil
            } catch { sendIssue = error.localizedDescription }
        }
    }

    nonisolated private static func readAttachment(_ url: URL) throws -> (CoachAttachment, Data?) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 5_000_000 else { throw FileFormatError.message("Choose a file smaller than 5 MB.") }
        let data = try Data(contentsOf: url)
        let ext = url.pathExtension.lowercased()
        if ["jpg", "jpeg", "png", "heic", "heif"].contains(ext) {
            return (.init(kind: .photo, name: url.lastPathComponent), try FoodPhotoImage.prepare(data))
        }
        let content: String?
        if ext == "pdf" { content = PDFDocument(data: data)?.string }
        else if ["txt", "md", "csv", "json", "tsv"].contains(ext) { content = String(data: data, encoding: .utf8) }
        else { content = nil }
        guard let content, !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw FileFormatError.message("Choose a readable text, CSV, JSON or text-based PDF file. Scanned PDFs are not supported.")
        }
        guard content.utf8.count <= 85_000 else { throw FileFormatError.message("The file text is too large. Choose a file with less than 85 KB of text.") }
        return (.init(kind: .file, name: url.lastPathComponent, content: content), nil)
    }

    private func proposalIssues(_ message: CoachMessage, proposal: ChangeProposal) -> [String] {
        do { return ProgramChanges.validate(proposal, program: try message.programForProposal(in: store.log)) }
        catch { return [error.localizedDescription] }
    }

    private func convert(_ message: CoachMessage) {
        guard !busy, let provider = store.log.activeProvider else { return }
        guard store.coachWorkspace.consentedProviders.contains(provider.id) else {
            pendingConversion = message
            consentConversation = conversationID
            pendingRequest = nil
            destination = .consent(provider)
            return
        }
        store.convertCoach(message, provider: provider)
    }

    private func resetPendingConsent() {
        pendingRequest = nil
        consentConversation = nil
        pendingConversion = nil
        pendingFoodAnalysis = false
    }

    private func copy(_ message: CoachMessage) {
        UIPasteboard.general.string = message.displayText
        copiedID = message.id
        WorkoutAccessibility.announce("Copied")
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
            actionCards(message)
            proposalCard(message)
        }
    }

    @ViewBuilder private func actionCards(_ message: CoachMessage) -> some View {
        if let actions = message.controls?.actions, actions.contains(where: { !$0.kind.isReadOnly }) {
            let multipleSearches = actions.filter { $0.kind == .syncWorkoutVideo }.count > 1
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(actions.enumerated()).filter { !$0.element.kind.isReadOnly }, id: \.offset) { index, action in
                    coachActionCard(action.title, symbol: action.symbol, phase: actionPhase(action, message: message, index: index)) {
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
                            catch { sendIssue = error.localizedDescription; WorkoutAccessibility.announce(error.localizedDescription) }
                        }
                    }
                    .buttonStyle(OutlineAction())
                    .disabled(sequence.writes.contains { store.coachActionsInFlight.contains("\(message.id)-\($0.index)") })
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func actionPhase(_ action: CoachAction, message: CoachMessage, index: Int) -> CoachActionPhase {
        if message.actionResults?[index] != nil { return .applied }
        if store.coachActionsInFlight.contains("\(message.id)-\(index)") ||
            store.coachNavigationQueue.contains(where: { $0.messageID == message.id && $0.index == index }) {
            return .applying
        }
        if message.failedActions?[index] != nil { return .failed }
        if action.kind == .syncWorkoutVideo {
            if store.videoSync.collectingFor == message.id { return .searching }
            if !message.videoResults.isEmpty { return .resultsReady }
        }
        return .pending
    }

    private func coachActionCard<Content: View>(_ title: String, symbol: String, phase: CoachActionPhase,
                                                @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(phase.rawValue).font(.subheadline.weight(.medium)).foregroundStyle(phase.foreground)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(phase.surface, in: .rect(cornerRadius: Palette.panelRadius))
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
            Button("Review Program") {
                composing = false
                destination = .programDraft(review)
            }.buttonStyle(PrimaryButton())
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
            }.buttonStyle(OutlineAction(color: Palette.danger))
        } else if store.coachActionsInFlight.contains(review.id) {
            ProgressView("Saving…").font(.subheadline)
        } else {
            Button(action.inlineTitle) {
                composing = false
                Task { _ = try? await executeAction(review) }
            }.buttonStyle(PrimaryButton())
        }
    }

    private func executeAction(_ review: ActionReview, reviewedProgram: Program? = nil) async throws -> String {
        do {
            return try await store.performCoachAction(messageID: review.messageID, index: review.index,
                                                      reviewedProgram: reviewedProgram)
        } catch {
            _ = store.recordCoachOutcome(messageID: review.messageID, index: review.index,
                                         summary: error.localizedDescription, failed: true)
            throw error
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
                _ = store.recordCoachOutcome(messageID: message.id, index: index, summary: "Choose a supported file format.", failed: true); return
            }
            destination = .file(CoachFileRequest(format: format, importing: action.kind == .importFile,
                                                 messageID: message.id, index: index, program: action.program))
        case .openScreen:
            store.queueCoachNavigation(action, messageID: message.id, index: index)
        default: break
        }
    }

}

private enum CoachActionPhase: String {
    case pending = "Pending"
    case applying = "Applying"
    case applied = "Applied"
    case failed = "Failed"
    case dismissed = "Dismissed"
    case searching = "Searching"
    case resultsReady = "Results ready"

    var foreground: Color {
        switch self {
        case .applying, .applied, .searching, .resultsReady: Palette.coachSuccess
        case .failed: Palette.danger
        case .pending, .dismissed: Palette.muted
        }
    }

    var surface: Color {
        switch self {
        case .applying, .applied, .searching, .resultsReady: Palette.coachSuccessSurface
        case .failed: Palette.coachFailureSurface
        case .pending, .dismissed: Palette.surface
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
    @State private var renameIssue: String?

    var body: some View {
            NavigationStack {
                List {
                    if store.coachWorkspace.conversations.isEmpty {
                        ContentUnavailableView("No Saved Chats", systemImage: "clock",
                                               description: Text("Send a message to save your first conversation."))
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
                            Button(role: .destructive) { removing = conversation } label: {
                                Label("Delete Chat", systemImage: "trash")
                            }
                        }
                        .swipeActions(allowsFullSwipe: false) {
                            Button("Delete", role: .destructive) { removing = conversation }
                            Button("Rename") { title = conversation.title; renaming = conversation }
                        }
                    }
                    if let failure { WorkoutIssue(message: failure) }
                }
                .workoutFormSurface()
                .sheet(item: $renaming, onDismiss: { renameIssue = nil }) { conversation in
                    NavigationStack {
                        Form {
                            WorkoutTextField(title: "Chat Title", text: $title, issue: renameIssue)
                                .onChange(of: title) { _, _ in renameIssue = nil }
                        }
                        .workoutFormSurface()
                        .navigationTitle("Rename Chat")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { renaming = nil } }
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Save") { rename(conversation.id) }
                            }
                        }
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
                .navigationTitle("Chat History")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
    }

    private func rename(_ id: UUID) {
        do {
            var workspace = store.coachWorkspace
            try workspace.renameConversation(id, title: title)
            if store.saveCoach(reportFailure: false, { $0 = workspace }) { renaming = nil }
            else { renameIssue = "The title couldn’t be saved. Try again." }
        } catch { renameIssue = error.localizedDescription }
        if let renameIssue { WorkoutAccessibility.announce(renameIssue) }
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
            .workoutFormSurface()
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
