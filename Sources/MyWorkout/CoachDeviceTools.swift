#if os(iOS)
import WorkoutCore
import UIKit

extension WorkoutStore {
    func performCoachDeviceAction(_ action: CoachAction) async throws -> String? {
        func enabled() throws -> Bool {
            guard let enabled = action.enabled else { throw FileFormatError.message("Choose On or Off.") }
            return enabled
        }
        func requireGoogle() throws {
            guard google.signedIn else { throw FileFormatError.message("Connect Google in Profile → Accounts & sync before backing up.") }
            guard !google.busy else { throw FileFormatError.message("Wait for the current Google operation to finish.") }
        }
        func requireICloud() throws {
            guard CloudBackup.containerID != nil else { throw FileFormatError.message("iCloud backup requires the natively signed build.") }
            guard !cloudBusy else { throw FileFormatError.message("Wait for the current iCloud operation to finish.") }
        }
        switch action.kind {
        case .refreshCoachModels, .testCoachConnection:
            let provider = try action.existingCoachProvider(in: log)
            let keyID = "ai.key.\(provider.id)"
            guard let key = try? ProtectedSecrets.shared.get(keyID), !key.isEmpty else {
                throw FileFormatError.message("Add the provider’s API key in Settings first.")
            }
            let client = AIClient(provider: provider, key: key)
            if action.kind == .testCoachConnection {
                try await client.testConnection()
                return "Connected to \(provider.name) using \(provider.model)."
            }
            let all = action.showAllModels ?? false
            let models = try await client.models(showAll: all)
            try Task.checkCancellation()
            guard (try? ProtectedSecrets.shared.get(keyID)) == key else {
                throw FileFormatError.message("The provider’s key changed. Refresh the model list again.")
            }
            var draft = log
            guard draft.saveFetchedModels(models, for: provider, showAll: all), commit(draft) else {
                throw FileFormatError.message("The provider changed or the model list couldn’t be saved. Refresh it again.")
            }
            return "Saved \(models.count) models for \(provider.name)."
        case .copyFileExample:
            guard let requested = action.format else { throw FileFormatError.message("Choose a file format.") }
            let format = try ExportFormat(coachFormat: requested)
            let data = try FormatExamples.data(format)
            guard let example = String(data: data, encoding: .utf8) else {
                throw FileFormatError.message("This file example couldn’t be opened as text.")
            }
            UIPasteboard.general.string = example
            return "Copied the \(format.rawValue) example."
        case .backUpToGoogle:
            try requireGoogle()
            guard await google.backUp(log) else {
                throw FileFormatError.message(google.status ?? "The Google backup could not be saved.")
            }
            return "Saved your backup to Google."
        case .setGoogleAutoBackup:
            try requireGoogle()
            let value = try enabled()
            google.setAutomatic(value, log: log)
            return value ? "Automatic Google backup is on." : "Automatic Google backup is off."
        case .setRestNotifications:
            let value = try enabled()
            guard await setRestNotifications(value) else {
                throw FileFormatError.message(error ?? "The rest notification setting could not be saved.")
            }
            return value ? "Rest timer notifications are on." : "Rest timer notifications are off."
        case .setAppleHealth:
            guard NativeConfiguration.enabled else {
                throw FileFormatError.message("Apple Health requires the natively signed build.")
            }
            let value = try enabled()
            guard await setHealthEnabled(value) else {
                throw FileFormatError.message(error ?? "The Apple Health setting could not be saved.")
            }
            return value ? "Completed workouts will be shared with Apple Health." : "Workout sharing with Apple Health is off."
        case .setICloudSync:
            try requireICloud()
            let value = try enabled()
            guard await setCloudEnabled(value) else {
                throw FileFormatError.message(error ?? "The iCloud setting could not be saved.")
            }
            return value ? "iCloud sync is on." : "iCloud sync is off."
        case .syncICloud:
            try requireICloud()
            guard cloudEnabled else { throw FileFormatError.message("Turn on iCloud sync first.") }
            guard await syncNow() else { throw FileFormatError.message(error ?? "Your iCloud sync did not finish.") }
            return "Synced your data with iCloud."
        case .deleteICloudBackup:
            try requireICloud()
            guard let clearDevice = action.clearDevice else {
                throw FileFormatError.message("Choose whether to clear the local log too.")
            }
            guard await deleteCloudBackup(clearDevice: clearDevice) else {
                throw FileFormatError.message(error ?? "The iCloud backup could not be removed.")
            }
            return clearDevice ? "Deleted the iCloud backup and cleared the local workout log." : "Deleted the iCloud backup."
        default: return nil
        }
    }
}
#endif
