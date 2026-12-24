#if os(iOS)
import SwiftUI
import WorkoutCore

struct ProfileView: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore

    var body: some View {
        Form {
            Section("My training") {
                LabeledContent("Program", value: store.log.program.name)
                LabeledContent("Equipment", value: store.log.selectedEquipmentProfile?.name ?? "All equipment")
                NavigationLink { EquipmentProfilesView(store: store) } label: {
                    Label("Manage equipment", systemImage: "dumbbell")
                }
            }
            Section("Measurements and nutrition") {
                LabeledContent("Latest weight", value: store.log.latestMeasurement(.weight).map {
                    "\($0.value.formatted(.number.precision(.fractionLength(0...2)))) kg"
                } ?? "Not recorded")
                LabeledContent("Daily target", value: store.log.dailyCalorieTarget.map { "\($0.formatted()) kcal" } ?? "Not set")
                NavigationLink { Page { BodyMetricsView(store: store) }.navigationTitle("Measurements") } label: {
                    Label("Body measurements", systemImage: "scalemass")
                }
            }
            Section {
                NavigationLink { SettingsView(store: store, showsDone: false) } label: {
                    Label("Settings", systemImage: "gearshape")
                }
            }
        }
        .workoutFormSurface()
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }

}
#endif
