import Foundation

package struct PlatePreferences: Codable, Sendable, Equatable {
  package var barKg: Double = 20
  package var platesKg: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]
  package init() {}
  package var isValid: Bool {
    barKg.isFinite && (0...100).contains(barKg) && !platesKg.isEmpty && platesKg.count <= 20
      && Set(platesKg).count == platesKg.count
      && platesKg.allSatisfy {
        $0.isFinite && (0.05...100).contains($0) && abs($0 * 100 - ($0 * 100).rounded()) < 0.00001
      }
  }
}

package struct PlateLoad: Sendable, Equatable {
  package let requestedKg: Double
  package let loadedKg: Double
  package let perSide: [Double]
  package var differenceKg: Double { max(0, requestedKg - loadedKg) }
  package var isExact: Bool { differenceKg < 0.00001 }
}

package enum PlateCalculator {
  /// Finds the fewest plates per side for the closest load that does not exceed
  /// the request. Available sizes are unbounded pairs, not a counted inventory.
  package static func calculate(totalKg: Double, preferences: PlatePreferences, above minimum: Double? = nil) throws -> PlateLoad
  {
    guard preferences.isValid, totalKg.isFinite, (preferences.barKg...1000).contains(totalKg) else {
      throw FileFormatError.message(
        "Choose valid plates and a total weight between the bar weight and 1,000 kg.")
    }
    let target = Int(((totalKg - preferences.barKg) * 50 + 0.000001).rounded(.down))
    let coins = preferences.platesKg.sorted(by: >).map { Int(($0 * 100).rounded()) }
    var counts = Array(repeating: Int.max, count: target + 1)
    var previous = Array(repeating: 0, count: target + 1)
    counts[0] = 0
    if target > 0 {
      for amount in 1...target {
        for coin in coins where coin <= amount && counts[amount - coin] != Int.max {
          if counts[amount - coin] + 1 < counts[amount] {
            counts[amount] = counts[amount - coin] + 1
            previous[amount] = coin
          }
        }
      }
    }
    let reachable: Int
    if let minimum {
      guard let next = (0...target).first(where: {
        counts[$0] != Int.max && preferences.barKg + Double($0) / 50 > minimum + 0.000001
      }) else { throw FileFormatError.message("No available plate combination within the increase limit.") }
      reachable = next
    } else {
      reachable = stride(from: target, through: 0, by: -1).first { counts[$0] != Int.max } ?? 0
    }
    var cursor = reachable
    var plates: [Double] = []
    while cursor > 0 {
      let coin = previous[cursor]
      guard coin > 0 else {
        throw FileFormatError.message("Couldn’t calculate this plate combination.")
      }
      plates.append(Double(coin) / 100)
      cursor -= coin
    }
    return .init(
      requestedKg: totalKg, loadedKg: preferences.barKg + Double(reachable) / 50,
      perSide: plates.sorted(by: >))
  }
}

package enum TrainingGoal: String, Codable, CaseIterable, Sendable {
  case strength = "Build strength"
  case muscle = "Build muscle"
  case fitness = "General fitness"
}
package enum TrainingExperience: String, Codable, CaseIterable, Sendable {
  case beginner = "Beginner"
  case intermediate = "Intermediate"
  case advanced = "Advanced"
}
package enum TrainingEquipment: String, Codable, CaseIterable, Sendable {
  case barbell = "Barbell"
  case dumbbells = "Dumbbells"
  case machines = "Machines"
  case cables = "Cables"
  case bodyweight = "Bodyweight"
  case bands = "Resistance bands"
  case kettlebells = "Kettlebells"
}
package struct TrainingPreferences: Codable, Sendable, Equatable {
  package var goal: TrainingGoal = .muscle
  package var experience: TrainingExperience = .intermediate
  package var equipment: [TrainingEquipment] = [
    .barbell, .dumbbells, .machines, .cables, .bodyweight,
  ]
  package var durationMinutes: Int = 60
  package init() {}
  package var isValid: Bool {
    (15...180).contains(durationMinutes) && !equipment.isEmpty
      && Set(equipment).count == equipment.count
  }
}

package struct WorkoutRecap: Sendable {
  package let sets: Int
  package let volumeKg: Double
  package let durationMinutes: Int
  package let bestExerciseNames: [String]

  package init(entry: WorkoutEntry, log: TrainingLog, now: Date = .now) {
    sets = entry.setCount
    volumeKg = entry.volume
    durationMinutes = max(0, Int(((entry.completed ?? now).timeIntervalSince(entry.started)) / 60))
    let previous = log.visibleHistory.filter {
      $0.id != entry.id && $0.started < entry.started && !$0.isDeload
    }
    var previousBest: [UUID: Double] = [:]
    for workout in previous {
      for lift in workout.session.exercises {
        let value = workout.workingSets(for: lift).compactMap(\.estimatedMax).max() ?? 0
        previousBest[lift.exerciseID] = max(previousBest[lift.exerciseID] ?? 0, value)
      }
    }
    var seen = Set<UUID>()
    bestExerciseNames =
      entry.isDeload
      ? []
      : entry.session.exercises.compactMap { lift in
        guard seen.insert(lift.exerciseID).inserted,
          let baseline = previousBest[lift.exerciseID], baseline > 0,
          let current = entry.workingSets(for: lift).compactMap(\.estimatedMax).max(),
          current > baseline
        else { return nil }
        return log.definition(matching: lift.exerciseID.uuidString)?.name ?? lift.name
      }
  }
}


extension WorkoutRecap {
    package static func shareText(entry: WorkoutEntry, log: TrainingLog, now: Date = .now) -> String {
        let recap = WorkoutRecap(entry: entry, log: log, now: now)
        return "\(entry.session.name)\n\(entry.started.formatted(date: .abbreviated, time: .omitted))\n\(recap.sets) working sets · \(recap.volumeKg.formatted(.number.precision(.fractionLength(0...1)))) kg · \(recap.durationMinutes) minutes"
            + (recap.bestExerciseNames.isEmpty ? "" : "\nEstimated 1RM bests: " + recap.bestExerciseNames.joined(separator: ", "))
    }
}

extension CoachAction {
    package func summaryEntry(in log: TrainingLog) throws -> WorkoutEntry {
        guard (log.coachPrivacy ?? CoachPrivacy()).workouts else { throw FileFormatError.message("Workout sharing is off in Coach settings.") }
        let result = entryID.flatMap { id in log.visibleHistory.first { $0.id == id } ?? (log.active?.id == id ? log.active : nil) }
            ?? (entryID == nil ? log.active ?? log.visibleHistory.last : nil)
        guard let result else { throw FileFormatError.message("Choose a saved or active workout.") }
        return result
    }
}
