#if os(iOS)
import SwiftUI
import UIKit
import WorkoutCore

struct GoogleBackupView: View {
    let store: WorkoutStore
    @State private var showCredentials = false

    var body: some View {
        let google = store.google
        Section("Google") {
            Button(google.configuration.isConfigured ? "Edit Google credentials" : "Add Google credentials", systemImage: "key") {
                showCredentials = true
            }.disabled(google.busy)
            if !google.configuration.isConfigured {
                Text("Add your Google OAuth client ID and client secret to enable account backup.")
                    .font(.subheadline).foregroundStyle(.secondary)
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
        .sheet(isPresented: $showCredentials) { GoogleCredentialsView(google: google) }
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

private struct GoogleCredentialsView: View {
    let google: GoogleBackupController
    @Environment(\.dismiss) private var dismiss
    @State private var configuration: GoogleConfig
    @State private var showSecret = false
    @State private var saving = false
    @State private var failure: String?

    init(google: GoogleBackupController) {
        self.google = google
        _configuration = State(initialValue: google.configuration)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Client ID", text: $configuration.clientID, axis: .vertical)
                        .accessibilityLabel("Google OAuth client ID")
                    Group {
                        if showSecret { TextField("Client secret", text: $configuration.clientSecret) }
                        else { SecureField("Client secret", text: $configuration.clientSecret) }
                    }.accessibilityLabel("Google OAuth client secret")
                    Toggle("Show client secret", isOn: $showSecret)
                } header: { Text("Google OAuth credentials") } footer: {
                    Text("Use an OAuth client of type TVs and Limited Input devices from your Google Cloud project, with the Google Drive API enabled. These are app credentials, separate from your Google account password.")
                }
                Section {
                    Text(ProtectedSecrets.shared.storageText)
                    Text("Client credentials and account tokens stay on this device and are excluded from exports and backups. Your saved values survive app restarts.")
                    if google.signedIn {
                        Text("Saving different credentials signs out your current Google account. Sign in again afterward. Automatic backup will be turned off.")
                    }
                }.font(.footnote).foregroundStyle(.secondary)
                if saving { ProgressView("Saving credentials…") }
                if let failure { Text(failure).font(.footnote).foregroundStyle(.red) }
            }
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Google credentials")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saving = true
                        failure = nil
                        Task {
                            defer { saving = false }
                            do { try await google.saveConfiguration(configuration); dismiss() }
                            catch { failure = (error as? FileFormatError)?.localizedDescription ?? "Credentials couldn’t be saved. Try again." }
                        }
                    }.disabled(saving || !configuration.trimmed.isConfigured || google.busy)
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }
}
#endif
