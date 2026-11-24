#if os(iOS)
import SwiftUI
import UIKit
import WorkoutCore

struct GoogleBackupView: View {
    let store: WorkoutStore

    var body: some View {
        let google = store.google
        Section("Google") {
            if !GoogleConfig.isConfigured {
                Text("Google backup isn't set up in this build").font(.subheadline).foregroundStyle(.secondary)
            } else {
                if let code = google.code {
                    Text(code.user_code).font(.largeTitle.monospaced().bold()).textSelection(.enabled)
                    Button("Copy code") { UIPasteboard.general.string = code.user_code }
                    if let url = URL(string: code.verification_url) { Link("Open google.com/device", destination: url) }
                    Text("Waiting for approval…").font(.subheadline)
                    Button("Cancel") { google.cancelSignIn() }
                } else if google.signedIn {
                    if let email = google.email { Text(email) }
                    if let date = google.lastBackup {
                        Text("Last backup \(date.formatted(date: .abbreviated, time: .shortened))").font(.caption)
                    }
                    Button("Back up now") { Task { await google.backUp(store.log) } }.disabled(google.busy)
                    Button("Restore from Google") { Task { await google.prepareRestore() } }.disabled(google.busy)
                    Toggle("Back up automatically", isOn: Binding(
                        get: { google.automatic },
                        set: { google.automatic = $0; if $0 { google.schedule(store.log) } }
                    ))
                    Button("Sign out") { Task { await google.signOut() } }.disabled(google.busy)
                } else {
                    Button("Sign in with Google") { google.signIn() }.disabled(google.busy)
                }
                if google.busy { ProgressView().accessibilityLabel("Google backup in progress") }
                if let status = google.status {
                    Text(status).font(.subheadline).foregroundStyle(.secondary)
                    if status.hasPrefix("Last backup failed") {
                        Button("Retry") { Task { await google.backUp(store.log) } }
                    }
                }
                Text(ProtectedSecrets.shared.storageText).font(.caption).foregroundStyle(.secondary)
            }
        }
        .confirmationDialog("Backup from \(google.restoreDate ?? "unknown date"). Replace data on this device?",
                            isPresented: Binding(get: { google.restoreCandidate != nil },
                                                 set: { if !$0 { google.restoreCandidate = nil } }),
                            titleVisibility: .visible) {
            Button("Replace", role: .destructive) {
                if let backup = google.restoreCandidate { store.restore(backup) }
                google.restoreCandidate = nil
            }
            Button("Cancel", role: .cancel) { google.restoreCandidate = nil }
        }
    }
}
#endif
