import Foundation
import Testing
@testable import WorkoutCore

@Test func exerciseCatalogMigrationUnifiesDefinitionsWithoutChangingSetKeys() throws {
    var log = TrainingLog()
    let date = try #require(DayKey.date(from: "2026-11-23"))
    log.advance(on: date)
    let lift = try #require(log.active?.session.exercises.first)
    log.record(.init(reps:8,weight:40),for:lift.id,at:date)
    let setID = try #require(log.active?.sets[lift.id]?.first?.id)
    let guide = WorkoutVideo(videoID:"AbCd0123_-Z")
    log.workoutVideos = [Exercise.key(lift.name):guide]
    let copy = log.program.copy(named:"Second program")
    log.saveProgram(copy)
    try log.reconcileExerciseCatalog()
    let first = log.program.steps[0].exercises[0]
    let second = try #require(log.programs.last?.steps[0].exercises[0])
    #expect(first.id != second.id)
    #expect(first.exerciseID == second.exerciseID)
    #expect(first.slug == "flat-barbell-bench-press")
    #expect(log.exerciseDefinitions?.filter { $0.slug == first.slug }.count == 1)
    #expect(log.active?.sets[lift.id]?.first?.id == setID)
    #expect(log.video(for:first.name)?.videoID == guide.videoID)
    #expect(log.workoutVideos?[first.exerciseID.uuidString]?.videoID == guide.videoID)
    #expect(log.isValid)
    let encoded = try WorkoutFiles.json(log)
    try log.reconcileExerciseCatalog()
    #expect(try WorkoutFiles.json(log) == encoded)
    #expect(Exercise.slug("  CAFÉ—Curl  ") == Exercise.slug("cafe curl"))
    #expect(Exercise("Café Curl",3,8,12).exerciseID == Exercise("cafe-curl",3,8,12).exerciseID)
}

@Test func sharedExerciseRenameUpdatesPlansAndPreservesHistoryAndGuides() throws {
    var log = TrainingLog()
    let date = try #require(DayKey.date(from: "2026-11-23"))
    try log.reconcileExerciseCatalog()
    log.advance(on:date)
    let lift = try #require(log.active?.session.exercises.first)
    log.record(.init(reps:8,weight:40),for:lift.id,at:date)
    log.finish(on:date)
    log.setVideo(.init(videoID:"AbCd0123_-Z"), for:lift.name)
    let copy = log.program.copy(named:"Copied")
    log.saveProgram(copy)
    let previous = log
    log.programs[0].steps[0].exercises[0].name = "Flat Bench Press"
    log.programs[0].steps[0].exercises[0].muscles = [.chest]
    try log.reconcileExerciseCatalog(previous:previous)
    #expect(log.programs[1].steps[0].exercises[0].name == "Flat Bench Press")
    #expect(log.programs[1].steps[0].exercises[0].muscles == [.chest])
    #expect(log.visibleHistory.first?.session.exercises.first?.name == lift.name)
    #expect(log.video(for:"Flat Bench Press")?.videoID == "AbCd0123_-Z")
    #expect(log.definition(matching:lift.name)?.id == lift.exerciseID)
    #expect(log.progression(for:log.program.steps[0].exercises[0],deload:false).previous.count == 1)
    #expect(InsightsCalculator.exerciseProgress(log.visibleHistory,exerciseName:"Flat Bench Press",exerciseID:lift.exerciseID).count == 1)
    #expect(try CoachInsights.selectedLift(lift.exerciseID.uuidString,log:log) == "Flat Bench Press")

    let before = log
    log.programs[0].steps[0].exercises[0].name = "Incline Dumbbell Press"
    #expect(throws:FileFormatError.self) { try log.reconcileExerciseCatalog(previous:before) }
}

@Test func swappingAPlacementDoesNotRenameTheSharedExercise() throws {
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    let date = try #require(DayKey.date(from:"2026-11-23"))
    log.advance(on:date)
    let old = try #require(log.active?.session.exercises.first)
    let occupied = Set(log.active!.session.exercises.map(\.exerciseID))
    let replacement = try #require(log.availableExercises.first { !occupied.contains($0.exerciseID) })
    let previous = log
    let swapped = log.swap(old.id,with:replacement,permanently:true)
    #expect(swapped)
    try log.reconcileExerciseCatalog(previous:previous)
    #expect(log.definition(matching:old.exerciseID.uuidString)?.name == old.name)
    #expect(log.active?.session.exercises.first?.exerciseID == replacement.exerciseID)
    #expect(log.program.steps[0].exercises.first?.exerciseID == replacement.exerciseID)
    #expect(log.program.steps[0].exercises.first?.id == old.id)
    #expect(log.isValid)
}

@Test func cloudCatalogRenameWinsOverStalePlacementsAndRemainsAddressable() throws {
    var local = TrainingLog()
    try local.reconcileExerciseCatalog()
    let original = local
    var remote = local
    remote.programs[0].steps[0].exercises[0].name = "Shared Bench Press"
    try remote.reconcileExerciseCatalog(previous:local)
    // The exercise catalog can change without every program being edited remotely.
    let changed = try #require(remote.exerciseDefinitions?.first { $0.name == "Shared Bench Press" })
    local.exerciseDefinitions = remote.exerciseDefinitions
    try local.reconcileExerciseCatalog(previous:original)
    #expect(local.program.steps[0].exercises[0].name == changed.name)
    #expect(local.definition(matching:original.program.steps[0].exercises[0].name)?.id == changed.id)
    #expect(local.availableExercises.filter { $0.exerciseID == changed.id }.count == 1)
    #expect(!local.availableExercises.contains { $0.name == original.program.steps[0].exercises[0].name })
    let action = CoachAction(kind:.setRecommendedReps,exercise:changed.id.uuidString,reps:11)
    let updated = try action.applying(to:local).0
    #expect(updated.program.steps[0].exercises[0].repRecommendation == 11)
    let selection = try WorkoutSelection.resolve(in:updated,workouts:[],lifts:[changed.id.uuidString])
    #expect(selection.liftKeys.contains(Exercise.key(changed.name)))
    let names = try WorkoutVideoScope.all.exercises(in:updated,workouts:[],lifts:[changed.id.uuidString])
    #expect(names == [changed.name])
    let guide = CoachAction(kind:.setWorkoutGuide,exercise:changed.id.uuidString,guideURL:"https://www.youtube.com/watch?v=AbCd0123_-Z")
    let withGuide = try guide.applying(to:updated).0
    #expect(withGuide.video(for:changed.id.uuidString)?.videoID == "AbCd0123_-Z")
    let roundTrip = try JSONDecoder().decode(TrainingLog.self,from:WorkoutFiles.json(withGuide))
    #expect(roundTrip.definition(matching:changed.name)?.id == changed.id)
    #expect(roundTrip.isValid)
}

@Test func duplicateCustomExerciseAndAmbiguousCatalogAreRejected() throws {
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    let name = log.program.steps[0].exercises[0].name
    let action = CoachAction(kind:.addCustomExercise,name:name.uppercased())
    #expect(throws:FileFormatError.self) { try action.exerciseDraft(in:log) }
    let first = try #require(log.exerciseDefinitions?.first)
    log.exerciseDefinitions?[1].previousSlugs.insert(first.slug)
    #expect(throws:FileFormatError.self) { try log.reconcileExerciseCatalog() }
}

@Test func activeSnapshotCannotUndoASharedRenameOnTheNextSave() throws {
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    log.advance(on:try #require(DayKey.date(from:"2026-11-23")))
    let snapshot = try #require(log.active?.session.exercises.first)
    let previous = log
    log.programs[0].steps[0].exercises[0].name = "New Shared Name"
    try log.reconcileExerciseCatalog(previous:previous)
    #expect(log.active?.session.exercises.first?.name == snapshot.name)
    let beforeAnotherSave = log
    try log.reconcileExerciseCatalog(previous:beforeAnotherSave)
    #expect(log.definition(matching:snapshot.exerciseID.uuidString)?.name == "New Shared Name")
    #expect(log.program.steps[0].exercises[0].name == "New Shared Name")
    #expect(log.isValid)
}
