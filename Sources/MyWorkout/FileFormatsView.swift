#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import WorkoutCore
import UIKit

struct FileFormatsView: View {
    @State private var format = ExportFormat.program
    @State private var data = Data()
    @State private var fields: [FormatDoc] = []
    @State private var failure: String?
    @State private var copied = false

    var body: some View {
        List {
            Section {
                Picker("File type", selection: $format) {
                    ForEach(ExportFormat.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Text(format.restores).font(.subheadline)
            }
            Section("Rules") { Text(format.rules).font(.subheadline) }
            if let failure { Text(failure).foregroundStyle(.red) }
            Section("Fields") {
                ForEach(fields) { field in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(field.fieldPath).font(.subheadline.monospaced()).textSelection(.enabled)
                        Text("\(field.type) · \(field.required ? "Required" : "Optional")").font(.caption)
                        Text(field.notes).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("Generated example") {
                Button(copied ? "Copied" : "Copy") {
                    UIPasteboard.general.string = String(data: data, encoding: .utf8)
                    copied = true
                }
                ShareLink(item: SharedFormat(data: data, name: format == .csv ? "History.csv" : "Example.json",
                                             type: format == .csv ? .commaSeparatedText : .json),
                          preview: SharePreview(format.rawValue)) { Text("Share example file") }
                Text(String(data: data, encoding: .utf8) ?? "")
                    .font(.caption.monospaced()).textSelection(.enabled)
            }
        }
        .navigationTitle("File formats")
        .task(id: format) {
            copied = false
            do {
                let selected = format
                let result = try await Task.detached {
                    let data = try FormatExamples.data(selected)
                    return (data, FormatExamples.fields(selected, data: data))
                }.value
                data = result.0
                fields = result.1
                failure = nil
            } catch { failure = error.localizedDescription }
        }
    }
}

struct SharedFormat: Transferable {
    let data: Data
    let name: String
    let type: UTType
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { item in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let path = folder.appendingPathComponent(item.name)
            try item.data.write(to: path, options: .atomic)
            return SentTransferredFile(path)
        }
    }
}
#endif
