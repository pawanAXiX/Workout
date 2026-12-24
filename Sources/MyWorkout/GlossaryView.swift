#if os(iOS)
import SwiftUI
import WorkoutCore

struct GlossaryView: View {
    var initialSearch = ""
    @State private var search = ""
    @State private var selected: GlossaryEntry?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Glossary").font(Palette.title(.title2)).accessibilityAddTraits(.isHeader)
            WorkoutTextField(title: "Search Terms", text: $search, literal: true, submitLabel: .search)
                .accessibilityLabel("Search glossary")
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(Glossary.entries.filter {
                    search.isEmpty || $0.term.localizedCaseInsensitiveContains(search) || $0.detail.localizedCaseInsensitiveContains(search)
                }) { entry in
                    Button { selected = entry } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.term).font(.headline)
                            Text(entry.short).font(.subheadline).foregroundStyle(Palette.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain)
                }
            }
        }
        .onAppear { if search.isEmpty { search = initialSearch } }
        .sheet(item: $selected) { GlossaryDetail(entry: $0) }
    }
}

struct GlossaryInfo: View {
    let id: String
    @State private var show = false

    var body: some View {
        if let entry = Glossary.entry(id) {
            Button { show = true } label: { Image(systemName: "info.circle").font(.subheadline).frame(minWidth: 44, minHeight: 44) }
                .buttonStyle(.plain)
                .accessibilityLabel("Explain \(entry.term)")
                .sheet(isPresented: $show) { GlossaryDetail(entry: entry) }
        }
    }
}

struct GlossaryDetail: View {
    @Environment(\.dismiss) private var dismiss
    let entry: GlossaryEntry
    var body: some View {
        NavigationStack {
            Page {
                Text(entry.detail).font(.body)
            }
            .navigationTitle(entry.term)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
#endif
