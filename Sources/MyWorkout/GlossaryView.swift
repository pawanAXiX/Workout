#if os(iOS)
import SwiftUI
import WorkoutCore

struct GlossaryView: View {
    var initialSearch = ""
    @State private var search = ""
    @State private var selected: GlossaryEntry?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Glossary").font(Palette.title(.title2))
            TextField("Search terms", text: $search).textFieldStyle(.roundedBorder)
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
            Button { show = true } label: { Image(systemName: "info.circle").font(.subheadline).frame(minWidth: 32, minHeight: 32) }
                .buttonStyle(.plain)
                .accessibilityLabel("Explain \(entry.term)")
                .sheet(isPresented: $show) { GlossaryDetail(entry: entry) }
        }
    }
}

struct GlossaryDetail: View {
    let entry: GlossaryEntry
    var body: some View {
        Page {
            SheetHeader(title: entry.term)
            Text(entry.detail).font(.body)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
#endif
