#if os(iOS)
import WorkoutCore
import SwiftUI

struct CycleRing: View {
    let step: Int
    let count: Int

    var body: some View {
        VStack(spacing: 2) {
            Text("\(step)").font(.title2.bold().monospacedDigit())
            Text("of \(count)").font(.caption2.weight(.semibold))
        }
        .foregroundStyle(Palette.heroText)
        .frame(width: 72, height: 72)
        .background(.ultraThinMaterial, in: .circle)
        .overlay {
            Circle().strokeBorder(Palette.glow.opacity(0.26), lineWidth: 3)
            Circle().trim(from: 0, to: CGFloat(step) / CGFloat(max(1, count)))
                .stroke(Palette.glow, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step) of \(count)")
    }
}

struct ProjectionView: View {
    let log: TrainingLog
    @State private var start = Date.now
    @State private var fromFirst = false

    var body: some View {
        let source = fromFirst ? TrainingLog(program: log.program) : log
        let days = source.project(from: start)
        Page {
            SheetHeader(title: "Next four weeks")
            Text("The projection assumes you complete each session on the listed day. Miss a workout and it stays up next.")
                .font(.subheadline).foregroundStyle(Palette.muted)
            DatePicker("Starting date", selection: $start, displayedComponents: .date)
            Toggle("Project from step 1", isOn: $fromFirst).font(.subheadline)
            ForEach(0..<4, id: \.self) { week in
                VStack(alignment: .leading, spacing: 9) {
                    Text("Week \(week + 1)").font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(days.dropFirst(week * 7).prefix(7)) { day in
                        HStack(alignment: .firstTextBaseline) {
                            Text(day.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                                .font(.subheadline.monospacedDigit())
                            Spacer(minLength: 12)
                            Text(label(day.kind)).font(.subheadline.weight(.semibold)).multilineTextAlignment(.trailing)
                        }
                        .foregroundStyle(day.kind == .closed ? Palette.muted : Palette.ink)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(15)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.surface, in: .rect(cornerRadius: 16))
            }
        }
    }

    private func label(_ kind: ProjectedDay) -> String {
        switch kind {
        case .closed: "Gym closed"
        case .extraRest: "Extra rest"
        case let .step(index): log.program.steps[index].name
        }
    }
}
#endif
