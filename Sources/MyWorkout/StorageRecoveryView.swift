#if os(iOS)
import SwiftUI
import UIKit
import WorkoutStorage

struct StorageRecoveryView: View {
    let store: WorkoutStore
    let failure: String
    @State private var exporting = false
    @State private var showShare = false
    @State private var exportURL: URL?
    @State private var exportFailure: String?
    @State private var exportTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Page {
                Label("Your data needs attention", systemImage: "externaldrive.badge.exclamationmark")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(failure)
                Text("Logging and automatic backups are stopped until your saved data can open. You can keep a recovery copy before trying again.")
                    .foregroundStyle(Palette.muted)
                Button("Try Opening Again", systemImage: "arrow.clockwise") { store.retryStorage() }
                    .buttonStyle(PrimaryButton()).disabled(exporting)
                Button("Export Recovery Files", systemImage: "square.and.arrow.up") { prepareExport() }
                    .buttonStyle(OutlineAction()).disabled(exporting)
                if exporting { ProgressView("Preparing recovery files…") }
                if let exportFailure { Text(exportFailure).foregroundStyle(Palette.danger) }
                Text("Recovery files contain personal workout, nutrition and chat data. Choose a destination you trust. Exporting leaves your original files in place.")
                    .font(.footnote).foregroundStyle(Palette.muted)
            }
            .navigationTitle("Data Recovery")
        }
        .sheet(isPresented: $showShare, onDismiss: cleanExport) {
            if let exportURL { RecoveryFileShare(url: exportURL) }
        }
        .onDisappear { exportTask?.cancel(); cleanExport() }
    }

    private func prepareExport() {
        guard !exporting else { return }
        exporting = true; exportFailure = nil
        exportTask = Task {
            do {
                let dataFolder = WorkoutPreferences.dataFolder
                let url = try await Task.detached(priority: .utility) {
                    let root = try FileManager.default.url(for: .applicationSupportDirectory,
                        in: .userDomainMask, appropriateFor: nil, create: false)
                    return try WorkoutRecoveryArchive.create(from: root.appendingPathComponent(dataFolder, isDirectory: true))
                }.value
                guard !Task.isCancelled else { try? FileManager.default.removeItem(at: url); return }
                exportURL = url; showShare = true
            } catch {
                if !Task.isCancelled { exportFailure = "Recovery files couldn’t be exported. Free some device storage and try again. Your originals have been kept." }
            }
            exporting = false
        }
    }

    private func cleanExport() {
        if let exportURL { try? FileManager.default.removeItem(at: exportURL) }
        exportURL = nil
    }
}

private struct RecoveryFileShare: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif
