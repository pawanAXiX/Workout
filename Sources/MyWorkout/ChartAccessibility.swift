#if os(iOS)
import Accessibility
import SwiftUI

struct WorkoutChartDescriptor: AXChartDescriptorRepresentable {
    struct Point {
        let label: String
        let value: Double
    }
    let title: String
    let summary: String
    let unit: String
    let points: [Point]

    func makeChartDescriptor() -> AXChartDescriptor {
        let values = points.map(\.value)
        let low = min(0, values.min() ?? 0)
        let high = max(low + 1, values.max() ?? 1)
        let x = AXCategoricalDataAxisDescriptor(title: "Date or category", categoryOrder: points.map(\.label))
        let y = AXNumericDataAxisDescriptor(title: unit, range: low...high, gridlinePositions: []) {
            "\($0.formatted()) \(unit)"
        }
        let series = AXDataSeriesDescriptor(name: title, isContinuous: false,
                                            dataPoints: points.map { AXDataPoint(x: $0.label, y: $0.value) })
        return AXChartDescriptor(title: title, summary: summary, xAxis: x, yAxis: y, additionalAxes: [], series: [series])
    }
}
#endif
