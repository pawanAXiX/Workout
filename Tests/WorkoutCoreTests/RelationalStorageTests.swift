import Foundation
import Testing
import WorkoutStorage
import CSQLite
@testable import WorkoutCore

private func rows(_ log: TrainingLog, coach: CoachWorkspace? = nil) throws -> [String:WorkoutRow] {
    var result:[String:WorkoutRow] = [:]
    func add<T:Encodable>(_ key:String,_ value:T) throws {
        result[key] = WorkoutRow(updatedAt:log.record.updatedAt,softDeleted:false,payload:try WorkoutFiles.json(value))
    }
    for definition in log.exerciseDefinitions ?? [] { try add("exercise:\(definition.id)",definition) }
    for program in log.programs { try add("program:\(program.id)",program) }
    for (id,state) in log.states { try add("state:\(id)",state) }
    for entry in log.history { try add("workout:\(entry.id)",entry) }
    for entry in log.unfinishedWorkouts { try add("workout:\(entry.id)",entry) }
    for metric in log.metrics { try add("metric:\(metric.id)",metric) }
    var index:[String:Any] = ["exerciseIDs":(log.exerciseDefinitions ?? []).map { $0.id.uuidString },
                            "selected":log.selectedProgramID.uuidString]
    if let active = log.active { index["active"] = active.id.uuidString }
    if let suspended = log.suspendedWorkouts { index["suspended"] = suspended.map { $0.id.uuidString } }
    let encoder = JSONEncoder()
    if let settings = log.settings { index["settings"] = try JSONSerialization.jsonObject(with:encoder.encode(settings)) }
    if let videos = log.workoutVideos { index["workoutVideos"] = try JSONSerialization.jsonObject(with:encoder.encode(videos)) }
    if let definitions = log.nutrientDefinitions { index["nutrientDefinitions"] = try JSONSerialization.jsonObject(with:encoder.encode(definitions)) }
    if let entries = log.nutritionEntries { index["nutritionEntries"] = try JSONSerialization.jsonObject(with:encoder.encode(entries)) }
    if let overrides = log.dayPlanOverrides { index["dayPlanOverrides"] = try JSONSerialization.jsonObject(with:encoder.encode(overrides)) }
    result["index"] = WorkoutRow(updatedAt:.now,softDeleted:false,payload:try JSONSerialization.data(withJSONObject:index))
    if let coach { try add("coach-local",coach) }
    return result
}

@Test @MainActor func relationalStoreReopensGraphAndPreservesSnapshots() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".sqlite")
    defer {
        for suffix in ["","-wal","-shm",".migration-backups"] { try? FileManager.default.removeItem(atPath:url.path+suffix) }
    }
    var log = TrainingLog()
    let date = try #require(DayKey.date(from:"2026-11-23"))
    try log.reconcileExerciseCatalog()
    log.advance(on:date)
    let lift = try #require(log.active?.session.exercises.first)
    log.record(.init(reps:8,weight:40),for:lift.id,at:date)
    log.logMetric(70,kind:.weight,on:date)
    log.logMetric(178,kind:.height,on:date)
    log.nutritionEntries = [.init(date:date,label:"Lunch",mode:.calories,directKcal:500)]
    log.setVideo(.init(videoID:"AbCd0123_-Z"),for:lift.name)
    var coach = CoachWorkspace()
    coach.newConversation()
    let chatID = try #require(coach.selectedID)
    coach.add(.init(role:.user,text:"Hello"),to:chatID)
    coach.add(.init(role:.assistant,text:"Hi"),to:chatID)
    let saved = try rows(log,coach:coach)
    do {
        let database = try SQLiteWorkoutDatabase(path:url.path)
        try database.write(saved,removing:[])
        #expect(try database.foreignKeyViolations() == 0)
    }
    let database = try SQLiteWorkoutDatabase(path:url.path)
    let restored = try database.read()
    let program = try JSONDecoder().decode(Program.self,from: #require(restored["program:\(log.program.id)"]?.payload))
    #expect(program.steps.count == log.program.steps.count)
    #expect(program.steps[0].exercises[0].definitionID == lift.definitionID)
    #expect(program.steps[0].exercises[0].name == lift.name)
    let workout = try JSONDecoder().decode(WorkoutEntry.self,from: #require(restored["workout:\(log.active!.id)"]?.payload))
    #expect(workout.sets[lift.id]?.first?.weight == 40)
    #expect(workout.session.exercises[0].name == lift.name)
    let height = try #require(log.latestMeasurement(.height))
    let restoredHeight = try JSONDecoder().decode(BodyMetric.self,from:#require(restored["metric:\(height.id)"]?.payload))
    #expect(restoredHeight.kind == .height && restoredHeight.value == 178 && restoredHeight.id == height.id)
    let chats = try JSONDecoder().decode(CoachWorkspace.self,from: #require(restored["coach-local"]?.payload))
    #expect(chats.current?.messages.count == 2)
    let indexData = try #require(restored["index"]?.payload)
    let indexObject = try JSONSerialization.jsonObject(with:indexData)
    let index = try #require(indexObject as? [String:Any])
    #expect((index["nutritionEntries"] as? [[String:Any]])?.count == 1)
    #expect((index["workoutVideos"] as? [String:Any])?[lift.exerciseID.uuidString] != nil)
    #expect(try database.foreignKeyViolations() == 0)

    var pointer:OpaquePointer?
    #expect(sqlite3_open_v2(url.path,&pointer,SQLITE_OPEN_READONLY,nil) == SQLITE_OK)
    defer { sqlite3_close(pointer) }
    var statement:OpaquePointer?
    #expect(sqlite3_prepare_v2(pointer,"SELECT payload FROM planned_exercises LIMIT 1",-1,&statement,nil) == SQLITE_OK)
    defer { sqlite3_finalize(statement) }
    #expect(sqlite3_step(statement) == SQLITE_ROW)
    let bytes = Data(bytes:try #require(sqlite3_column_blob(statement,0)),count:Int(sqlite3_column_bytes(statement,0)))
    let prescription = try #require(JSONSerialization.jsonObject(with:bytes) as? [String:Any])
    #expect(prescription["name"] == nil && prescription["muscles"] == nil && prescription["category"] == nil)
}

@Test @MainActor func relationalStoreRejectsOrphansAndDuplicateSlugsAtomically() throws {
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    let database = try SQLiteWorkoutDatabase(path:":memory:")
    let saved = try rows(log)
    try database.write(saved,removing:[])
    let baseline = try database.read()
    let definition = try #require(log.exerciseDefinitions?.first)
    #expect(throws:(any Error).self) {
        try database.write([:],removing:["exercise:\(log.program.steps[0].exercises[0].exerciseID)"])
    }
    #expect(try database.read() == baseline)
    var duplicate = definition
    duplicate.record = Record()
    let entry = WorkoutRow(updatedAt:.now,softDeleted:false,payload:try WorkoutFiles.json(duplicate))
    #expect(throws:(any Error).self) {
        try database.write(["exercise:\(duplicate.id)":entry],removing:[])
    }
    #expect(try database.read() == baseline)
    duplicate.name = "Distinct New Exercise"
    duplicate.slug = Exercise.slug(duplicate.name)
    duplicate.previousSlugs = [definition.slug]
    let aliasConflict = WorkoutRow(updatedAt:.now,softDeleted:false,payload:try WorkoutFiles.json(duplicate))
    #expect(throws:(any Error).self) {
        try database.write(["exercise:\(duplicate.id)":aliasConflict],removing:[])
    }
    #expect(try database.read() == baseline)
    #expect(try database.foreignKeyViolations() == 0)
}

private func sqlite(_ path:String, _ sql:String, payload:Data? = nil) throws -> Int {
    var handle:OpaquePointer?
    guard sqlite3_open(path,&handle) == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
    defer { sqlite3_close(handle) }
    var statement:OpaquePointer?
    guard sqlite3_prepare_v2(handle,sql,-1,&statement,nil) == SQLITE_OK else { throw CocoaError(.fileReadCorruptFile) }
    defer { sqlite3_finalize(statement) }
    if let payload {
        let result = payload.withUnsafeBytes { sqlite3_bind_blob(statement,1,$0.baseAddress,Int32($0.count),unsafeBitCast(-1,to:sqlite3_destructor_type.self)) }
        guard result == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
    }
    let status = sqlite3_step(statement)
    guard status == SQLITE_DONE || status == SQLITE_ROW else { throw CocoaError(.fileWriteUnknown) }
    return Int(sqlite3_column_int64(statement,0))
}

@Test @MainActor func legacySQLiteMigratesUnchangedRowsAlongsideTheExerciseGraph() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".sqlite")
    defer { for suffix in ["","-wal","-shm",".migration-backups"] { try? FileManager.default.removeItem(atPath:url.path+suffix) } }
    var legacy = TrainingLog()
    legacy.logMetric(72,kind:.weight)
    var legacyRows = try rows(legacy)
    // The former index did not contain an exercise catalog.
    var index = try #require(JSONSerialization.jsonObject(with:legacyRows["index"]!.payload) as? [String:Any])
    index.removeValue(forKey:"exerciseIDs")
    legacyRows["index"] = WorkoutRow(updatedAt:.now,softDeleted:false,payload:try JSONSerialization.data(withJSONObject:index))
    _ = try sqlite(url.path,"CREATE TABLE records (key TEXT PRIMARY KEY,updated REAL NOT NULL,deleted INTEGER NOT NULL,payload BLOB NOT NULL)")
    for (key,row) in legacyRows {
        _ = try sqlite(url.path,"INSERT INTO records VALUES ('\(key)',0,0,?)",payload:row.payload)
    }
    let database = try SQLiteWorkoutDatabase(path:url.path)
    let readLegacy = try database.read()
    #expect(readLegacy["program:\(legacy.program.id)"] != nil)
    try legacy.reconcileExerciseCatalog()
    let migrated = try rows(legacy)
    // The app's incremental diff excludes unchanged measurements and program state.
    let changes = migrated.filter { !$0.key.hasPrefix("metric:") && !$0.key.hasPrefix("state:") }
    try database.write(changes,removing:[])
    #expect(try sqlite(url.path,"SELECT count(*) FROM body_metrics") == 1)
    #expect(try sqlite(url.path,"SELECT count(*) FROM program_states") == legacy.states.count)
    #expect(try sqlite(url.path,"PRAGMA user_version") == 3)
    #expect(try database.foreignKeyViolations() == 0)
    let reopened = try SQLiteWorkoutDatabase(path:url.path).read()
    let metricData = try #require(reopened["metric:\(legacy.metrics[0].id)"]?.payload)
    let metric = try JSONDecoder().decode(BodyMetric.self,from:metricData)
    #expect(metric.value == 72 && metric.kind == .weight)
}

@Test @MainActor func catalogUpdatesHydrateEveryPlanWithoutRewritingHistory() throws {
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    let date = try #require(DayKey.date(from:"2026-11-23"))
    log.advance(on:date)
    let lift = try #require(log.active?.session.exercises.first)
    let database = try SQLiteWorkoutDatabase(path:":memory:")
    try database.write(rows(log),removing:[])
    var definition = try #require(log.definition(matching:lift.name))
    definition.previousSlugs.insert(definition.slug)
    definition.name = "Renamed Shared Bench"
    definition.slug = Exercise.slug(definition.name)
    definition.muscles = [.chest]
    let update = WorkoutRow(updatedAt:.now,softDeleted:false,payload:try WorkoutFiles.json(definition))
    try database.write(["exercise:\(definition.id)":update],removing:[])
    let restored = try database.read()
    let programData = try #require(restored["program:\(log.program.id)"]?.payload)
    let program = try JSONDecoder().decode(Program.self,from:programData)
    #expect(program.steps[0].exercises[0].name == definition.name)
    #expect(program.steps[0].exercises[0].muscles == [.chest])
    let workoutData = try #require(restored["workout:\(log.active!.id)"]?.payload)
    let workout = try JSONDecoder().decode(WorkoutEntry.self,from:workoutData)
    #expect(workout.session.exercises[0].name == lift.name)
    #expect(workout.session.exercises[0].exerciseID == definition.id)
}

@Test @MainActor func fullRestoreReplacesRelationshipsAndClearsLocalChatRows() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".sqlite")
    defer { for suffix in ["","-wal","-shm",".migration-backups"] { try? FileManager.default.removeItem(atPath:url.path+suffix) } }
    let database = try SQLiteWorkoutDatabase(path:url.path)
    var old = TrainingLog()
    try old.reconcileExerciseCatalog()
    let date = try #require(DayKey.date(from:"2026-11-23"))
    old.advance(on:date)
    let oldLift = try #require(old.active?.session.exercises.first)
    old.record(.init(reps:8,weight:40),for:oldLift.id,at:date)
    old.finish(on:date)
    var chat = CoachWorkspace()
    chat.newConversation()
    let first = try rows(old,coach:chat)
    try database.write(first,removing:[])
    var replacement = TrainingLog(program:Program(name:"Replacement",steps:[
        .init(name:"New workout",focus:"",exercises:[Exercise("Custom New Lift",3,8,12,muscles:[.back])])
    ]))
    try replacement.reconcileExerciseCatalog()
    let next = try rows(replacement)
    try database.write(next,removing:Set(first.keys).subtracting(next.keys))
    #expect(try database.foreignKeyViolations() == 0)
    #expect(try sqlite(url.path,"SELECT count(*) FROM programs") == 1)
    #expect(try sqlite(url.path,"SELECT count(*) FROM workouts") == 0)
    #expect(try sqlite(url.path,"SELECT count(*) FROM working_sets") == 0)
    #expect(try sqlite(url.path,"SELECT count(*) FROM coach_conversations") == 0)
    let restored = try database.read()
    #expect(restored["program:\(old.program.id)"] == nil)
    #expect(restored["program:\(replacement.program.id)"] != nil)
}


@Test @MainActor func realV30BackupPersistsIntoTheRelationalSchema() throws {
    let fixture = try testFixtureURL("backup-v3.0.json")
    var log = try JSONDecoder().decode(TrainingLog.self,from:Data(contentsOf:fixture))
    let oldSetIDs = Set(log.history.flatMap { $0.sets.values.flatMap { $0.map(\.id) } })
    _ = log.updateBuiltInPlan()
    try log.reconcileExerciseCatalog()
    let database = try SQLiteWorkoutDatabase(path:":memory:")
    try database.write(rows(log),removing:[])
    let restored = try database.read()
    var foundIDs = Set<UUID>()
    for entry in log.history {
        let data = try #require(restored["workout:\(entry.id)"]?.payload)
        let saved = try JSONDecoder().decode(WorkoutEntry.self,from:data)
        foundIDs.formUnion(saved.sets.values.flatMap { $0.map(\.id) })
    }
    #expect(foundIDs == oldSetIDs)
    #expect(restored.keys.filter { $0.hasPrefix("program:") }.count == 2)
    #expect(restored.keys.filter { $0.hasPrefix("workout:") }.count == 5)
    #expect(restored.keys.filter { $0.hasPrefix("metric:") }.count == 3)
    #expect(try database.foreignKeyViolations() == 0)
}


@Test @MainActor func trainingToolsSurviveRelationalStorageAndLegacyBackups() throws {
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    let date = try #require(DayKey.date(from:"2026-11-23"))
    log.advance(on:date)
    let lift = try #require(log.active?.session.exercises.first)
    log = try CoachAction(kind:.setExerciseNote,exercise:lift.id,permanent:true,note:"Feet planted").applying(to:log).0
    log = try CoachAction(kind:.setWorkoutNote,note:"Session cue").applying(to:log).0
    log = try CoachAction(kind:.setPlatePreferences,barKg:15,platesKg:[20,10,5,2.5]).applying(to:log).0
    log = try CoachAction(kind:.setTrainingPreferences,trainingGoal:.strength,durationMinutes:45).applying(to:log).0
    let database = try SQLiteWorkoutDatabase(path:":memory:")
    try database.write(rows(log),removing:[])
    let restored = try database.read()
    let programData = try #require(restored["program:\(log.program.id)"]?.payload)
    let program = try JSONDecoder().decode(Program.self,from:programData)
    #expect(program.steps[0].exercises[0].note == "Feet planted")
    let workoutData = try #require(restored["workout:\(log.active!.id)"]?.payload)
    let workout = try JSONDecoder().decode(WorkoutEntry.self,from:workoutData)
    #expect(workout.note == "Session cue" && workout.session.exercises[0].note == "Feet planted")
    let indexData = try #require(restored["index"]?.payload)
    let indexObject = try JSONSerialization.jsonObject(with:indexData)
    let index = try #require(indexObject as? [String:Any])
    let settingsData = try JSONSerialization.data(withJSONObject:try #require(index["settings"]))
    let settings = try JSONDecoder().decode(ProjectionSettings.self,from:settingsData)
    #expect(settings.platePreferences?.barKg == 15 && settings.trainingPreferences?.durationMinutes == 45)
    #expect(try database.foreignKeyViolations() == 0)
}

@Test @MainActor func programWorkspacesPersistAsRelatedWorkoutsAcrossReopen() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".sqlite")
    defer { for suffix in ["","-wal","-shm",".migration-backups"] { try? FileManager.default.removeItem(atPath:url.path+suffix) } }
    let now = try #require(DayKey.date(from:"2026-11-23"))
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    let a = log.program.id
    let b = log.program.copy(named:"Second workspace")
    log.saveProgram(b,on:now)
    log.advance(on:now)
    let first = try #require(log.active)
    log.record(.init(reps:8,weight:40),for:first.session.exercises[0].id,at:now)
    log.switchProgram(to:b.id,now:now)
    log.advance(on:now)
    let second = try #require(log.active)
    log.record(.init(reps:10,weight:20),for:second.session.exercises[0].id,at:now)
    log.switchProgram(to:a,now:now)
    do {
        let database = try SQLiteWorkoutDatabase(path:url.path)
        try database.write(rows(log),removing:[])
    }
    let database = try SQLiteWorkoutDatabase(path:url.path)
    let saved = try database.read()
    #expect(try sqlite(url.path,"SELECT count(*) FROM workout_drafts") == 2)
    #expect(try sqlite(url.path,"SELECT count(*) FROM workout_drafts WHERE is_active=1") == 1)
    let indexData = try #require(saved["index"]?.payload)
    let object = try JSONSerialization.jsonObject(with:indexData)
    let index = try #require(object as? [String:Any])
    #expect(index["active"] as? String == first.id.uuidString)
    #expect(index["suspended"] as? [String] == [second.id.uuidString])
    let firstData = try #require(saved["workout:\(first.id)"]?.payload)
    let secondData = try #require(saved["workout:\(second.id)"]?.payload)
    var restored = log
    restored.active = try JSONDecoder().decode(WorkoutEntry.self,from:firstData)
    restored.suspendedWorkouts = [try JSONDecoder().decode(WorkoutEntry.self,from:secondData)]
    restored.switchProgram(to:b.id,now:now)
    #expect(restored.active?.id == second.id && restored.active?.setCount == 1)
    #expect(restored.suspendedWorkouts?.first?.setCount == 1 && restored.isValid)
    #expect(try database.foreignKeyViolations() == 0)
}

@Test @MainActor func schemaV1MigrationRetainsItsActiveWorkoutAndCreatesDraftRelations() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".sqlite")
    defer { for suffix in ["","-wal","-shm",".migration-backups"] { try? FileManager.default.removeItem(atPath:url.path+suffix) } }
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    let now = try #require(DayKey.date(from:"2026-11-23"))
    log.advance(on:now)
    let active = try #require(log.active)
    let saved = try rows(log)
    do {
        let database = try SQLiteWorkoutDatabase(path:url.path)
        try database.write(saved,removing:[])
    }
    // Match the old index envelope, which stored active directly and had no draft table.
    let indexData = try #require(saved["index"]?.payload)
    let object = try JSONSerialization.jsonObject(with:indexData)
    var index = try #require(object as? [String:Any])
    index["_relationalVersion"] = 1
    for key in ["nutritionEntries","workoutVideos","dayPlanOverrides"] { index.removeValue(forKey:key) }
    _ = try sqlite(url.path,"UPDATE records SET payload=? WHERE key='index'",payload:JSONSerialization.data(withJSONObject:index))
    _ = try sqlite(url.path,"DROP TABLE workout_drafts")
    _ = try sqlite(url.path,"PRAGMA user_version=1")
    let upgraded = try SQLiteWorkoutDatabase(path:url.path)
    let before = try upgraded.read()
    #expect(before["workout:\(active.id)"] != nil)
    try upgraded.write([:],removing:[])
    #expect(try sqlite(url.path,"PRAGMA user_version") == 3)
    #expect(try sqlite(url.path,"SELECT count(*) FROM workout_drafts WHERE is_active=1") == 1)
    let reopened = try SQLiteWorkoutDatabase(path:url.path).read()
    let newIndexData = try #require(reopened["index"]?.payload)
    let newObject = try JSONSerialization.jsonObject(with:newIndexData)
    let newIndex = try #require(newObject as? [String:Any])
    #expect(newIndex["active"] as? String == active.id.uuidString)
    #expect(try upgraded.foreignKeyViolations() == 0)
}

@Test @MainActor func customNutrientRelationsSurviveReopenAndRejectOrphans() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite")
    defer { for suffix in ["", "-wal", "-shm", ".migration-backups"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    try log.addNutrient(.init(id: "calcium", name: "Calcium", unit: "mg"))
    var meal = NutritionEntry(date: .now, label: "Lunch", mode: .calories, directKcal: 620)
    meal.proteinG = 35; meal.nutrientAmounts = ["calcium": 120]
    log.saveNutrition(meal)
    do {
        let database = try SQLiteWorkoutDatabase(path: url.path)
        try database.write(rows(log), removing: [])
    }
    let database = try SQLiteWorkoutDatabase(path: url.path)
    let saved = try database.read()
    let index = try #require(saved["index"])
    let value = try #require(JSONSerialization.jsonObject(with: index.payload) as? [String: Any])
    let definitions = try #require(value["nutrientDefinitions"] as? [[String: Any]])
    #expect(definitions.first?["id"] as? String == "calcium")
    let entries = try #require(value["nutritionEntries"] as? [[String: Any]])
    #expect((entries.first?["nutrientAmounts"] as? [String: Double])?["calcium"] == 120)
    #expect(entries.first?["proteinG"] as? Double == 35)
    #expect(entries.first?["fatG"] == nil)
    #expect(try database.foreignKeyViolations() == 0)
    #expect(try sqlite(url.path, "SELECT count(*) FROM nutrition_amounts") == 2)
    var bad = log; bad.nutritionEntries?[0].nutrientAmounts = ["orphan": 5]
    #expect(throws: (any Error).self) { try database.write(rows(bad), removing: []) }
    #expect(try database.read()["index"]?.payload == saved["index"]?.payload)
    log.deleteNutrition(meal.id)
    try database.write(rows(log), removing: [])
    #expect(try sqlite(url.path, "SELECT count(*) FROM nutrition_amounts") == 0)
}

@Test @MainActor func schemaV2NutritionMigratesOnChatOnlySave() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite")
    defer { for suffix in ["", "-wal", "-shm", ".migration-backups"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    let meal = NutritionEntry(date: .now, label: "Old meal", mode: .macros, directKcal: 450, protein: 30, carbs: 50, fat: 10)
    log.saveNutrition(meal)
    do { try SQLiteWorkoutDatabase(path: url.path).write(rows(log), removing: []) }
    // Version 2 stored macro values in each entry payload and had no amount/catalog tables.
    let bytes = try WorkoutFiles.json(meal)
    _ = try sqlite(url.path, "UPDATE nutrition_entries SET payload=?", payload: bytes)
    _ = try sqlite(url.path, "UPDATE records SET payload=CAST(json_set(payload,'$._relationalVersion',2) AS BLOB) WHERE key='index'")
    _ = try sqlite(url.path, "DROP TABLE nutrition_amounts")
    _ = try sqlite(url.path, "DROP TABLE nutrient_definitions")
    _ = try sqlite(url.path, "PRAGMA user_version=2")
    let database = try SQLiteWorkoutDatabase(path: url.path)
    var coach = CoachWorkspace(); coach.newConversation()
    let chatRow = WorkoutRow(updatedAt: .now, softDeleted: false, payload: try WorkoutFiles.json(coach))
    try database.write(["coach-local": chatRow], removing: [])
    #expect(try sqlite(url.path, "SELECT count(*) FROM nutrition_amounts") == 3)
    #expect(try sqlite(url.path, "PRAGMA user_version") == 3)
    let restored = try database.read()
    let index = try #require(restored["index"])
    let value = try #require(JSONSerialization.jsonObject(with: index.payload) as? [String: Any])
    let entries = try #require(value["nutritionEntries"] as? [[String: Any]])
    #expect(entries.first?["proteinG"] as? Double == 30)
    #expect(entries.first?["fatG"] as? Double == 10)
    #expect(try database.foreignKeyViolations() == 0)
}

@Test @MainActor func historicalCorrectionsAndNutrientCRUDPersistWithoutOrphanRows() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite")
    defer { for suffix in ["", "-wal", "-shm", ".migration-backups"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    let day = DayKey.date(from: "2026-11-23")!
    log.advance(on: day)
    let lift = try #require(log.active?.session.exercises.first)
    log.record(.init(reps: 10, weight: 40), for: lift.id, at: day)
    log.finish(on: day.addingTimeInterval(3600))
    var workout = try #require(log.visibleHistory.last)
    let first = try #require(workout.visibleSets(for: lift).first)
    try log.addNutrient(.init(id: "calcium", name: "Calcium", unit: "mg"))
    var meal = NutritionEntry(date: day, label: "Meal", mode: .calories, directKcal: 400)
    meal.nutrientAmounts = ["calcium": 120]; log.saveNutrition(meal)
    do { try SQLiteWorkoutDatabase(path: url.path).write(rows(log), removing: []) }
    try workout.replaceSet(.init(reps: 12, weight: 80, id: first.id), exerciseID: lift.id, replacing: first.id)
    try log.saveHistoricalWorkout(workout, expectedRevision: workout.record.updatedAt)
    try log.editNutrient("calcium", name: "Calcium Intake", unit: "g")
    do { try SQLiteWorkoutDatabase(path: url.path).write(rows(log), removing: []) }
    let database = try SQLiteWorkoutDatabase(path: url.path)
    let saved = try database.read()
    let bytes = try #require(saved["workout:\(workout.id)"]?.payload)
    let restored = try JSONDecoder().decode(WorkoutEntry.self, from: bytes)
    #expect(restored.volume == 960 && restored.visibleSets(for: lift).first?.id == first.id)
    #expect(try sqlite(url.path, "SELECT count(*) FROM working_sets") == 1)
    let indexBytes = try #require(saved["index"]?.payload)
    let index = try #require(JSONSerialization.jsonObject(with: indexBytes) as? [String: Any])
    let meals = try #require(index["nutritionEntries"] as? [[String: Any]])
    #expect(abs(((meals[0]["nutrientAmounts"] as? [String: Double])?["calcium"] ?? 0) - 0.12) < 0.000001)
    try log.deleteNutrient("calcium"); try log.deleteHistoricalWorkout(workout.id)
    try database.write(rows(log), removing: [])
    #expect(try sqlite(url.path, "SELECT count(*) FROM working_sets") == 0)
    #expect(try sqlite(url.path, "SELECT count(*) FROM nutrition_amounts") == 0)
    #expect(try sqlite(url.path, "SELECT count(*) FROM nutrient_definitions WHERE is_builtin=0") == 0)
    #expect(try database.foreignKeyViolations() == 0)
}

@Test @MainActor func unrelatedIndexSavesDoNotDeleteUnchangedNutritionRelations() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let path = root.appendingPathComponent("Workout.sqlite").path
    let database = try SQLiteWorkoutDatabase(path: path)
    // Install before the first write so the cache sees the same data-version.
    // Empty-table initialization is harmless; later unrelated rewrites must fail.
    _ = try sqlite(path, "CREATE TRIGGER protect_meals BEFORE DELETE ON nutrition_entries BEGIN SELECT RAISE(ABORT,'unrelated meal rewrite'); END")
    var log = TrainingLog(); try log.reconcileExerciseCatalog()
    log.saveNutrition(.init(date: .now, label: "Keep meal", mode: .calories, directKcal: 500))
    try database.write(rows(log), removing: [])
    let old = try database.read()
    log.dailyCalorieTarget = 2200
    try database.write(rows(log), removing: [])
    #expect(try database.read()["index"] != old["index"])
    #expect(try sqlite(path, "SELECT count(*) FROM nutrition_entries") == 1)
    #expect(try database.foreignKeyViolations() == 0)
    // A real nutrition edit still takes the authoritative write path. A trigger
    // failure rolls back, and must not advance the committed section cache.
    var changed = log; changed.nutritionEntries?[0].label = "Changed meal"
    #expect(throws: (any Error).self) { try database.write(rows(changed), removing: []) }
    try database.write(rows(log), removing: [])
    _ = try sqlite(path, "DROP TRIGGER protect_meals")
    try database.write(rows(changed), removing: [])
    let index = try #require(database.read()["index"])
    let decoded = try #require(JSONSerialization.jsonObject(with: index.payload) as? [String: Any])
    #expect((decoded["nutritionEntries"] as? [[String: Any]])?.first?["label"] as? String == "Changed meal")
    // A different SQLite connection invalidates the section cache even if the
    // incoming domain metadata is identical to our last successful write.
    _ = try sqlite(path, "UPDATE nutrition_entries SET payload=CAST(json_set(payload,'$.label','External') AS BLOB)")
    try database.write(rows(changed), removing: [])
    let refreshed = try #require(database.read()["index"])
    let refreshedObject = try #require(JSONSerialization.jsonObject(with: refreshed.payload) as? [String: Any])
    #expect((refreshedObject["nutritionEntries"] as? [[String: Any]])?.first?["label"] as? String == "Changed meal")
}

#if DEBUG
@Test @MainActor func replacingFixtureCatalogCanReuseSlugsWithDifferentIDsAtomically() throws {
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let now = Date(timeIntervalSince1970: 1_795_435_200)
    let old = try QualityFixture.fresh.make(now: now, calendar: calendar)
    let next = try QualityFixture.typical.make(now: now, calendar: calendar)
    func graph(_ log: TrainingLog) throws -> [String: WorkoutRow] {
        try TrainingLogArchive.encode(log).mapValues { WorkoutRow(updatedAt: $0.record.updatedAt, softDeleted: $0.record.isDeleted, payload: $0.payload) }
    }
    let database = try SQLiteWorkoutDatabase(path: ":memory:")
    let previous = try graph(old.log), incoming = try graph(next.log)
    try database.write(previous, removing: [])
    try database.write(incoming, removing: Set(previous.keys).subtracting(incoming.keys))
    let restored = try TrainingLogArchive.decode(database.read().mapValues(\.payload))
    #expect(restored.program.id == next.log.program.id)
    #expect(restored.history.count == next.log.history.count)
    let restoredIDs = (restored.exerciseDefinitions ?? []).map(\.id).sorted { $0.uuidString < $1.uuidString }
    let expectedIDs = (next.log.exerciseDefinitions ?? []).map(\.id).sorted { $0.uuidString < $1.uuidString }
    #expect(restoredIDs == expectedIDs)
    #expect(try database.foreignKeyViolations() == 0)
}
#endif

#if DEBUG
@Test @MainActor func everyTestSampleCanReplaceThePreviousRelatedGraph() throws {
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let now = Date(timeIntervalSince1970: 1_795_435_200)
    let database = try SQLiteWorkoutDatabase(path: ":memory:")
    var previous: [String: WorkoutRow] = [:]
    for fixture in QualityFixture.allCases + [.fresh] {
        let snapshot = try fixture.make(now: now, calendar: calendar)
        var incoming = try TrainingLogArchive.encode(snapshot.log).mapValues {
            WorkoutRow(updatedAt: $0.record.updatedAt, softDeleted: $0.record.isDeleted, payload: $0.payload)
        }
        incoming["coach-local"] = WorkoutRow(updatedAt: now, softDeleted: false, payload: try WorkoutFiles.json(snapshot.coach))
        try database.write(incoming, removing: Set(previous.keys).subtracting(incoming.keys))
        let stored = try database.read()
        let restored = try TrainingLogArchive.decode(stored.mapValues(\.payload))
        let coach = try JSONDecoder().decode(CoachWorkspace.self, from: #require(stored["coach-local"]?.payload))
        #expect(restored.isValid)
        #expect(restored.history.count == snapshot.log.history.count)
        // SQLite normalizes an absent optional collection to an empty array.
        // Compare every entry's identity and payload, not the container spelling.
        let savedMeals = try Dictionary(uniqueKeysWithValues: (restored.nutritionEntries ?? []).map { ($0.id, try WorkoutFiles.json($0)) })
        let expectedMeals = try Dictionary(uniqueKeysWithValues: (snapshot.log.nutritionEntries ?? []).map { ($0.id, try WorkoutFiles.json($0)) })
        #expect(savedMeals == expectedMeals)
        let savedWorkouts = try Dictionary(uniqueKeysWithValues: restored.history.map { ($0.id, try WorkoutFiles.json($0)) })
        let expectedWorkouts = try Dictionary(uniqueKeysWithValues: snapshot.log.history.map { ($0.id, try WorkoutFiles.json($0)) })
        #expect(savedWorkouts == expectedWorkouts)
        #expect(coach.conversations.count == snapshot.coach.conversations.count)
        #expect(try database.foreignKeyViolations() == 0)
        previous = incoming
    }
}
#endif

@Test @MainActor func minimalProgramImportPersistsExerciseRelationships() throws {
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    let original = log.program
    let source = try WorkoutFiles.decodeProgram(Data("""
    {"name":"Imported plan","closedDays":[4,7],"steps":[
      {"name":"Upper","exercises":[
        {"name":"Flat Barbell Bench Press","sets":3,"low":6,"high":8,"category":"Compound","muscles":["Chest"]},
        {"name":"Unique imported cable movement","sets":2,"low":10,"high":15,"category":"Isolation","muscles":["Back"]}
      ]}
    ]}
    """.utf8))
    let id = try log.importProgram(source, activate: true)
    let database = try SQLiteWorkoutDatabase(path: ":memory:")
    try database.write(rows(log), removing: [])
    #expect(try database.foreignKeyViolations() == 0)
    let restored = try database.read()
    let imported = try JSONDecoder().decode(Program.self, from: #require(restored["program:\(id)"]?.payload))
    #expect(imported.isValid)
    #expect(imported.steps[0].exercises[0].exerciseID == original.steps[0].exercises[0].exerciseID)
    #expect(imported.steps[0].exercises[1].exerciseID == log.program.steps[0].exercises[1].exerciseID)
    #expect(imported.steps[0].exercises[0].id != original.steps[0].exercises[0].id)
}
