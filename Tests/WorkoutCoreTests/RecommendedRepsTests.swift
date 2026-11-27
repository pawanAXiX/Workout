import Foundation
import Testing
@testable import WorkoutCore

@Test func automaticRIRIsSharedByLoggerCoachAndSavedSets() throws {
    var log = TrainingLog()
    let date = try #require(DayKey.date(from: "2026-11-23"))
    log.advance(on: date)
    let exercise = try #require(log.active?.session.exercises.first)
    #expect(exercise.repRecommendation == exercise.high)
    let target = try #require(LocalCoachTools.decode(["kind":"setRecommendedReps", "exercise":exercise.name, "reps":12]))
    log = try target.applying(to: log, now: date).0
    let updated = try #require(log.active?.session.exercises.first)
    #expect(updated.repRecommendation == 12)
    #expect(log.program.steps[0].exercises[0].repRecommendation == 12)
    log.record(.init(reps:10, weight:40, rir:0), for:exercise.id, at:date)
    let saved = try #require(log.active?.workingSets(for: updated).first)
    #expect(saved.rir == 2 && saved.recommendedReps == 12)
    let coach = try #require(LocalCoachTools.decode(["kind":"logSet", "exercise":exercise.name, "reps":14, "weightKg":40]))
    #expect(try coach.logSetInput(in:log).rir == 0)
    #expect(updated.estimatedRIR(completedReps:6) == 3)
    log.record(.init(reps:5, weight:20, isWarmup:true), for:exercise.id, at:date)
    #expect(log.active?.visibleSets(for:updated).last?.rir == nil)
    #expect(log.active?.visibleSets(for:updated).last?.recommendedReps == nil)
    log = try CoachAction(kind:.setRecommendedReps, exercise:exercise.id, reps:15).applying(to:log, now:date).0
    #expect(log.active?.workingSets(for:updated).first?.recommendedReps == 12)
    let roundtrip = try JSONDecoder().decode(TrainingLog.self, from:WorkoutFiles.json(log))
    #expect(roundtrip.active?.session.exercises.first?.repRecommendation == 15)
    #expect(roundtrip.active?.workingSets(for:updated).first?.rir == 2)
    #expect(roundtrip.isValid)
}

@Test func recommendedRepsRejectInvalidValuesAndManualRIRTools() throws {
    let log = TrainingLog()
    let before = try WorkoutFiles.json(log)
    #expect(throws: FileFormatError.self) {
        try CoachAction(kind:.setRecommendedReps, exercise:"Flat Barbell Bench Press", reps:0).applying(to:log)
    }
    #expect(throws: FileFormatError.self) {
        try CoachAction(kind:.setRecommendedReps, exercise:"Unknown lift", reps:12).applying(to:log)
    }
    #expect(try WorkoutFiles.json(log) == before)
    #expect(LocalCoachTools.decode(["kind":"logSet","exercise":"Squat","reps":8,"rir":2]) == nil)
    #expect(LocalCoachTools.decode(["kind":"setWorkoutDefaults","rir":2]) == nil)
    let legacy = try JSONDecoder().decode(WorkingSet.self, from:Data(#"{"record":{"id":"532F067F-948B-4FE1-8A04-41478DAE4C74","updatedAt":0,"isDeleted":false},"reps":8,"weight":40,"rir":2,"isWarmup":false,"goodForm":true}"#.utf8))
    #expect(legacy.rir == 2 && legacy.recommendedReps == nil)
    #expect(legacy.isValid)
}

@Test func readingNextSetKeepsRecommendedTargetsBehindProgramSharing() throws {
    var log = TrainingLog()
    let date = try #require(DayKey.date(from: "2026-11-23"))
    log.advance(on:date)
    let exercise = try #require(log.active?.session.exercises.first)
    try log.setRecommendedReps(12, exerciseID:exercise.id, programID:log.program.id, stepID:log.program.steps[0].id)
    log.record(.init(reps:10, weight:40), for:exercise.id, at:date)
    var privacy = CoachPrivacy()
    privacy.program = false
    log.coachPrivacy = privacy
    let action = try #require(LocalCoachTools.decode(["kind":"getWorkoutSetPlan","exercise":exercise.name]))
    let json = try JSONSerialization.jsonObject(with:Data(LocalCoachTools.read(action,from:log).utf8)) as? [String:Any]
    let values = try #require(json?["nextSetValues"] as? [String:Any])
    #expect(values["recommendedReps"] is NSNull)
    #expect(values["estimatedRIR"] is NSNull)
    #expect(log.active?.workingSets(for:exercise).first?.rir == 2)
}
