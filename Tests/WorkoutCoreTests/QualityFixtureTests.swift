#if DEBUG
import Foundation
import Testing
@testable import WorkoutCore

@Test func qualityFixturesAreValidDeterministicAndUseOnlySyntheticData() throws {
    let now = Date(timeIntervalSince1970: 1_795_507_200)
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
    for fixture in QualityFixture.allCases {
        let first = try fixture.make(now: now, calendar: calendar)
        let second = try fixture.make(now: now, calendar: calendar)
        #expect(first.log.isValid)
        #expect(try encoder.encode(first.log) == encoder.encode(second.log))
        #expect(try encoder.encode(first.coach) == encoder.encode(second.coach))
        #expect(first.log.aiProviders?.allSatisfy { $0.name == "Offline QA provider" } ?? true)
    }
}

@Test func qualityFixtureStatesCoverFreshActiveLargeAndFailedNetwork() throws {
    let now = Date(timeIntervalSince1970: 1_795_507_200)
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let fresh = try QualityFixture.fresh.make(now: now, calendar: calendar)
    #expect(fresh.log.history.isEmpty && fresh.log.metrics.isEmpty && fresh.coach.conversations.isEmpty)
    #expect(fresh.log.program.name == Program.builtIn.name && fresh.log.program.isBuiltIn)
    #expect(fresh.log.program.steps.map(\.name) == Program.builtIn.steps.map(\.name))
    let active = try QualityFixture.activeWorkout.make(now: now, calendar: calendar)
    #expect(active.log.active?.setCount == 1 && active.log.active?.completed == nil)
    let large = try QualityFixture.threeYears.make(now: now, calendar: calendar)
    #expect(large.log.history.count >= 500 && large.log.nutritionEntries?.count == 1095)
    #expect(large.log.history.first!.started <= now.addingTimeInterval(-1094 * 86400))
    let failed = try QualityFixture.failingNetwork.make(now: now, calendar: calendar)
    #expect(failed.coach.current?.messages.last?.isError == true)
}
#endif
