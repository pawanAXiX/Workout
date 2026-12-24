#if WORKOUT_TEST && DEBUG && os(iOS)
import SwiftUI
import WorkoutCore

struct TestLabHost: ViewModifier {
    let store: WorkoutStore
    @State private var lab = TestLabState.shared
    @Environment(\.dynamicTypeSize) private var systemTextSize
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        Group {
            if lab.statePreview == .actual { content }
            else { statePreview }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Text("TEST DATA").font(.caption.bold())
                if lab.historySampling { Text("Sampling history").font(.caption).accessibilityAddTraits(.updatesFrequently) }
                Spacer(minLength: 8)
                Button("Test Lab", systemImage: "wrench.and.screwdriver") { lab.showLab = true }
                    .buttonStyle(OutlineAction())
            }
            .padding(.horizontal, 12).padding(.vertical, 4).background(Palette.surface)
        }
        .sheet(isPresented: $lab.showLab, onDismiss: { lab.finishDismiss(store: store) }) {
            NavigationStack { TestLabView(store: store, lab: lab) }
        }
        .preferredColorScheme(lab.appearance == .system ? nil : (lab.appearance == .dark ? .dark : .light))
        .onChange(of: scenePhase) { _, phase in if phase != .active { lab.stopHistorySampling() } }
        .onChange(of: lab.showLab) { _, shown in if shown { lab.stopHistorySampling() } }
        .onChange(of: lab.screen) { _, screen in if screen != .history { lab.stopHistorySampling() } }
        .environment(\.dynamicTypeSize, lab.textSize == .standard ? systemTextSize : (lab.textSize == .largest ? .accessibility5 : .accessibility2))
        .environment(\.layoutDirection, lab.textPreview == .rightToLeft ? .rightToLeft : .leftToRight)
        .environment(\.locale, Locale(identifier: lab.textPreview == .rightToLeft ? "ar" : Locale.current.identifier))
        .safeAreaInset(edge: .bottom) {
            if lab.textPreview != .normal {
                Text(lab.textPreview == .rightToLeft
                    ? "هذه معاينة نص طويل لاختبار القراءة واتجاه العرض. بيانات التدريب هنا مخصصة للاختبار فقط."
                    : "［Long translation preview: your saved workout, nutrition, measurements and program preferences stay available while this deliberately expanded text wraps across several lines.］")
                    .font(.body).padding().background(Palette.surface).accessibilityLabel("Language preview sample")
            }
        }
    }
    private var statePreview: some View {
        NavigationStack {
            Page {
                Text("Test Lab state component preview").font(.headline).accessibilityAddTraits(.isHeader)
                Text("Preview only · \(lab.screen.title)").foregroundStyle(.secondary)
                switch lab.statePreview {
                case .loading: ProgressView("Loading sample content…")
                case .empty: ContentUnavailableView("No sample entries", systemImage: "tray", description: Text("Load the fresh sample to check actual empty product screens."))
                case .error: ContentUnavailableView("Sample content unavailable", systemImage: "wifi.slash", description: Text("This is a local error-state preview. Your test records have not changed."))
                case .actual: EmptyView()
                }
                Button("Return to Test App", systemImage: "arrow.uturn.backward") { lab.statePreview = .actual }
                    .buttonStyle(PrimaryButton())
            }
            .navigationTitle("State Preview")
        }
    }
}
#endif
