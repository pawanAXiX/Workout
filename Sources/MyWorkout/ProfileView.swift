#if os(iOS)
  import SwiftUI
  import WorkoutCore

  /// A profile section over the existing measurement history and personal settings.
  /// No second store for body values or new authentication layer is introduced.
  struct ProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    let store: WorkoutStore
    @State private var measuring = false

    var body: some View {
      Form {
        Section {
          Label("Your profile", systemImage: "person.crop.circle").font(Palette.title(.title2))
            .accessibilityAddTraits(.isHeader)
          Text("Your measurements, personal preferences and connected accounts.")
            .font(.subheadline).foregroundStyle(Palette.muted)
        }
        Section("Measurements") {
          ForEach(BodyMetricKind.allCases, id: \.self) { kind in
            if textSize.isAccessibilitySize {
              VStack(alignment: .leading, spacing: 8) {
                Text(kind.rawValue).font(.headline)
                measurementValue(kind)
              }.accessibilityElement(children: .combine)
            } else {
              LabeledContent(kind.rawValue) { measurementValue(kind) }
                .accessibilityElement(children: .combine)
            }
          }
          Button("Update measurements", systemImage: "scalemass") { measuring = true }.frame(
            minHeight: 44)
          NavigationLink("Measurement trends") {
            Page { BodyMetricsView(store: store) }.navigationTitle("Measurement trends")
          }
        }
        Section("Saved data") { NavigationLink("Manage Saved Data") { SavedDataView(store: store) } }
        Section("Personal preferences") {
          NavigationLink { EquipmentProfilesView(store: store) } label: {
            Label("Equipment profiles", systemImage: "dumbbell")
          }
          NavigationLink {
            TrainingPreferencesView(store: store)
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              Label("Training preferences", systemImage: "figure.strengthtraining.traditional")
              if let preferences = store.log.settings?.trainingPreferences {
                Text("\(preferences.goal.rawValue) · \(preferences.durationMinutes) minutes")
                  .font(.caption).foregroundStyle(Palette.muted)
              }
            }
          }
          NavigationLink {
            NutritionSettings(store: store)
          } label: {
            Label("Nutrition preferences", systemImage: "fork.knife")
          }
        }
        Section("Connected accounts") {
          NavigationLink {
            SettingsView(store: store, page: .connections)
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              Label("Accounts & sync", systemImage: "arrow.triangle.2.circlepath")
              Text("Google backup, iCloud and Apple Health").font(.caption).foregroundStyle(
                Palette.muted)
            }
          }
        }
        Section("App") {
          NavigationLink { SettingsView(store: store) } label: { Label("App settings", systemImage: "gearshape") }
          NavigationLink { SettingsView(store: store, page: .files) } label: { Label("Data & files", systemImage: "folder") }
        }
      }
      .workoutFormSurface()
      .navigationTitle("Profile")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
      .sheet(isPresented: $measuring) { MeasureSheet(store: store) }
    }
    @ViewBuilder private func measurementValue(_ kind: BodyMetricKind) -> some View {
      if let value = store.log.latestMeasurement(kind) {
        VStack(alignment: textSize.isAccessibilitySize ? .leading : .trailing, spacing: 3) {
          Text("\(value.value.formatted(.number.precision(.fractionLength(0...2)))) \(kind.unit)")
            .monospacedDigit()
          Text(value.date.formatted(date: .abbreviated, time: .omitted))
            .font(.caption).foregroundStyle(Palette.muted)
        }
      } else {
        Text("Not recorded").foregroundStyle(Palette.muted)
      }
    }

  }

  struct ProfileMeasurementsLink: View {
    let store: WorkoutStore
    @State private var presented = false
    var body: some View {
      Button("Body measurements in Profile", systemImage: "person.crop.circle") { presented = true }
        .buttonStyle(OutlineAction())
        .sheet(isPresented: $presented) { NavigationStack { ProfileView(store: store) } }
    }
  }
#endif
