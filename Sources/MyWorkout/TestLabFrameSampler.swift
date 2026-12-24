#if WORKOUT_TEST && DEBUG && os(iOS)
import UIKit

@MainActor
final class TestLabFrameSampler: NSObject {
    private var link: CADisplayLink?
    private var previous: CFTimeInterval?
    private var gaps: [Double] = []

    func start() {
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        self.link = link
        link.add(to: .main, forMode: .common)
    }

    @objc private func frame(_ link: CADisplayLink) {
        if let previous { gaps.append((link.timestamp - previous) * 1000) }
        previous = link.timestamp
    }

    func stop() -> Double? {
        link?.invalidate()
        link = nil
        guard !gaps.isEmpty else { return nil }
        return gaps.sorted()[max(0, Int(ceil(Double(gaps.count) * 0.95)) - 1)]
    }
}
#endif
