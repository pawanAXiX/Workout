#if os(iOS)
import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers
import UIKit
import WorkoutCore

struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText, .pdf] }
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct SharedJSON: Transferable {
    let data: Data
    let filename: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { item in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = directory.appendingPathComponent(item.filename)
            try item.data.write(to: file, options: .atomic)
            return SentTransferredFile(file)
        }
    }
}

enum WorkoutExport {
    static func json<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(value)
    }

    static func csv(_ log: TrainingLog) -> Data {
        let headers = ["Date", "Session", "Exercise", "Set", "Reps", "Weight kg", "RIR", "Warm-up", "Good form", "Deload", "Prescribed sets", "Rep min", "Rep max"]
        var rows = [headers]
        for entry in log.visibleHistory {
            for lift in entry.session.exercises {
                let sets = entry.visibleSets(for: lift)
                for (index, set) in sets.enumerated() {
                    rows.append([entry.started.ISO8601Format(), entry.session.name, lift.name, String(index + 1),
                                 String(set.reps), set.weight.map { String($0) } ?? "",
                                 set.rir.map { $0 == 3 ? "3+" : String($0) } ?? "",
                                 String(set.isWarmup), String(set.goodForm), String(entry.isDeload),
                                 String(lift.sets), String(lift.low), String(lift.high)])
                }
            }
        }
        return Data(rows.map { $0.map(csvField).joined(separator: ",") }.joined(separator: "\r\n").utf8)
    }

    private static func csvField(_ value: String) -> String {
        let safe = value.first.map { "=+-@\t\r".contains($0) } == true ? "'" + value : value
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    @MainActor static func pdf(_ log: TrainingLog) -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        return renderer.pdfData { context in
            let title: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 28), .foregroundColor: UIColor.black]
            let heading: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 13), .foregroundColor: UIColor.black]
            let text: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor.darkGray]
            var y = 78.0
            var page = 0
            func newPage() {
                context.beginPage()
                page += 1
                ("My Workout" as NSString).draw(at: CGPoint(x: 42, y: 28), withAttributes: title)
                ("Workout history  /  \(page)" as NSString).draw(at: CGPoint(x: 42, y: 58), withAttributes: text)
                y = 88
            }
            func write(_ content: String, attributes: [NSAttributedString.Key: Any]) {
                let line = String(content.prefix(280)) as NSString
                let height = ceil(line.boundingRect(with: CGSize(width: 528, height: 150),
                                                    options: .usesLineFragmentOrigin, attributes: attributes, context: nil).height) + 5
                if y + height > 750 { newPage() }
                line.draw(in: CGRect(x: 42, y: y, width: 528, height: height), withAttributes: attributes)
                y += height
            }
            newPage()
            let entries = log.visibleHistory.reversed()
            if entries.isEmpty { write("No workouts logged yet.", attributes: text) }
            for entry in entries {
                if y > 680 { newPage() }
                write("\(entry.started.formatted(date: .abbreviated, time: .omitted))  /  \(entry.session.name)\(entry.isDeload ? "  /  Deload" : "")",
                      attributes: heading)
                for lift in entry.session.exercises {
                    let sets = entry.visibleSets(for: lift)
                    if !sets.isEmpty {
                        write(lift.name + "  /  " + lift.target + " prescribed", attributes: heading)
                        for set in sets {
                            write((set.isWarmup ? "Warm-up  " : "Working set  ") + setSummary(set, perLeg: lift.perLeg), attributes: text)
                        }
                    }
                }
                y += 10
            }
        }
    }
}
#endif
