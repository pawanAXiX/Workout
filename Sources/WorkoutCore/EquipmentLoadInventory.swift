import Foundation

/// Values are expressed in the logger's kilograms; empty lists mean unknown.
package struct EquipmentLoadInventory: Codable, Hashable, Sendable {
    package var barKg: Double = 20
    package var platesKg: [Double] = []
    package var dumbbellsKg: [Double] = []
    package var machinesKg: [Double] = []
    package var cablesKg: [Double] = []
    package var kettlebellsKg: [Double] = []
    package init() {}
    private var platePreferences: PlatePreferences {
        var p = PlatePreferences()
        p.barKg = barKg
        p.platesKg = platesKg
        return p
    }
    package var isValid: Bool {
        barKg.isFinite && (0...100).contains(barKg) &&
        [platesKg, dumbbellsKg, machinesKg, cablesKg, kettlebellsKg].allSatisfy {
            $0.count <= 100 && Set($0).count == $0.count &&
            $0.allSatisfy { $0.isFinite && (0.05...1000).contains($0) }
        } && (platesKg.isEmpty || platePreferences.isValid)
    }
    func nextLoad(after weight: Double, for exercise: Exercise) -> Double? {
        guard isValid, weight.isFinite, weight > 0 else { return nil }
        let ceiling = min(1000, weight * 1.10)
        let options: [Double]
        switch ExerciseEquipment.required(for: exercise) {
        case .barbell where !platesKg.isEmpty:
            return try? PlateCalculator.calculate(totalKg: ceiling, preferences: platePreferences, above: weight).loadedKg
        case .dumbbells: options = dumbbellsKg
        case .machines: options = machinesKg
        case .cables: options = cablesKg
        case .kettlebells: options = kettlebellsKg
        case .bodyweight, .bands: return nil
        default: options = []
        }
        let loads = options.isEmpty ? [weight + exercise.weightIncrementKg] : options
        return loads.filter { $0 > weight + 0.000001 && $0 <= ceiling + 0.000001 }.min()
    }

    /// Returns nil if no listed load is at or below the target.
    package func achievable(_ requested: Double, equipment: TrainingEquipment) -> Double? {
        guard isValid, requested.isFinite, requested >= 0 else { return nil }
        if requested == 0 { return 0 }
        let values: [Double]
        switch equipment {
        case .barbell:
            guard !platesKg.isEmpty else { return requested }
            return (try? PlateCalculator.calculate(totalKg: requested, preferences: platePreferences))?.loadedKg
        case .dumbbells: values = dumbbellsKg
        case .machines: values = machinesKg
        case .cables: values = cablesKg
        case .kettlebells: values = kettlebellsKg
        default: return requested
        }
        return values.isEmpty ? requested : values.filter { $0 <= requested }.max()
    }
}
