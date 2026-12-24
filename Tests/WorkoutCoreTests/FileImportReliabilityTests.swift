import Foundation
import Testing
@testable import WorkoutCore

@Test func importedProgramReconcilesCatalogAndPreservesExistingState() throws {
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    let original = log.program
    let existing = original.steps[0].exercises[0]
    var custom = Exercise("Unique imported test movement", 3, 8, 12, muscles: [.back])
    custom.definitionID = UUID()
    let group = UUID()
    custom.supersetID = group
    var reused = existing
    reused.supersetID = group
    reused.aiSuggestion = AISetSuggestion(placementID: existing.id, programID: original.id,
        stepID: original.steps[0].id, exerciseID: existing.exerciseID, reps: 8, weightKg: 20,
        reason: "Previous plan", generatedAt: .now, basisWorkoutID: UUID())
    let source = Program(name: "Imported", steps: [
        TrainingSession(name: "Upper", focus: "Back", exercises: [custom, reused])
    ])
    let decoded = try WorkoutFiles.decodeProgram(WorkoutFiles.json(source))
    let id = try log.importProgram(decoded, activate: true)
    #expect(log.isValid)
    #expect(log.selectedProgramID == id)
    #expect(id != source.id)
    #expect(log.program.steps[0].id != source.steps[0].id)
    let imported = log.program.steps[0].exercises
    #expect(imported[0].id != custom.id)
    #expect(imported[0].definitionID == custom.definitionID)
    #expect(imported[1].exerciseID == existing.exerciseID)
    #expect(imported[1].aiSuggestion == nil)
    #expect(imported[0].supersetID != group)
    #expect(imported[0].supersetID == imported[1].supersetID)
    #expect(log.programs.first?.id == original.id)
    #expect(log.programs.first?.steps[0].exercises[0].id == existing.id)
}

@Test func importedProgramRejectsConflictingExerciseIDWithoutChangingLog() throws {
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    var lift = log.program.steps[0].exercises[0]
    lift.name = "Unrelated movement"
    let source = Program(name: "Conflicting", steps: [
        TrainingSession(name: "Test", focus: "Test", exercises: [lift])
    ])
    let before = try WorkoutFiles.json(log)
    var rejected = false
    do { try log.importProgram(source) } catch { rejected = true }
    #expect(rejected)
    let after = try WorkoutFiles.json(log)
    #expect(before == after)
}

@Test func nativeJSONImportRejectsWrongFormatAndInvalidPrescription() throws {
    let log = TrainingLog()
    var invalid = log.program
    invalid.steps[0].exercises[0].sets = 0
    var wrongFormatRejected = false
    var invalidRejected = false
    do { _ = try WorkoutFiles.decodeProgram(WorkoutFiles.json(log)) } catch { wrongFormatRejected = true }
    do { _ = try WorkoutFiles.decodeProgram(WorkoutFiles.json(invalid)) } catch { invalidRejected = true }
    #expect(wrongFormatRejected)
    #expect(invalidRejected)
    let backup = try WorkoutFiles.decodeBackup(WorkoutFiles.json(log))
    #expect(backup.isValid)
}

@Test func exportedHistoryCSVParsesCRLFAndReimportsWithoutDuplicates() throws {
    let source = FormatExamples.exampleLog()
    let data = WorkoutFiles.historyCSV(source)
    var destination = TrainingLog(program: source.program)
    try destination.reconcileExerciseCatalog()
    let rows = try WorkoutFiles.parseCSV(String(decoding: data, as: UTF8.self))
    #expect(rows.count > 1)
    let result = destination.importHistoryCSV(data)
    #expect(result.errors.isEmpty)
    #expect(result.workouts == 1)
    #expect(result.sets == 3)
    #expect(destination.isValid)
    let repeated = destination.importHistoryCSV(data)
    #expect(repeated.errors.isEmpty)
    #expect(repeated.duplicates == 3)
    #expect(repeated.sets == 0)
    #expect(destination.history.count == 1)
    let quoted = try WorkoutFiles.parseCSV("\"a\r\nb\",\"c\"\r\n\"d\",\"e\"")
    #expect(quoted == [["a\r\nb", "c"], ["d", "e"]])
}

@Test func historyImportRegistersNewExerciseAndRejectsConflictingSetFlags() throws {
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    let header = WorkoutFiles.columns + ["isExtra"]
    var row = ["2026-11-01", "Imported", "Unique CSV test movement", "1", "250", "1500", "2",
               "false", "true", "false", "3", "8", "12", "false"]
    let data = WorkoutFiles.encodeCSV([header, row])
    let first = log.importHistoryCSV(data)
    #expect(first.errors.isEmpty)
    #expect(log.isValid)
    #expect(log.definition(matching: row[2]) != nil)
    let old = try WorkoutFiles.json(log)
    row[8] = "false"
    let changed = log.importHistoryCSV(WorkoutFiles.encodeCSV([header, row]))
    #expect(!changed.errors.isEmpty)
    let new = try WorkoutFiles.json(log)
    #expect(old == new)
}

@Test func fileImportReadsGenericExtensionAndRejectsOversizedFile() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("program.txt")
    let data = try WorkoutFiles.json(TrainingLog().program)
    try data.write(to: url)
    let actual = try WorkoutFiles.readImportFile(url)
    #expect(data == actual)
    let program = try WorkoutFiles.decodeProgram(actual)
    #expect(program.isValid)
    let huge = dir.appendingPathComponent("oversized.dat")
    _ = FileManager.default.createFile(atPath: huge.path, contents: nil)
    let handle = try FileHandle(forWritingTo: huge)
    try handle.truncate(atOffset: UInt64(WorkoutFiles.maximumImportBytes + 1))
    try handle.close()
    var rejected = false
    do { _ = try WorkoutFiles.readImportFile(huge) } catch { rejected = true }
    #expect(rejected)
}

@Test func programFileMayOmitGeneratedRecordsAndPresentationDefaults() throws {
    let data = Data("""
    {"name":"Simple plan","closedDays":[4,7],"steps":[
      {"name":"Upper","exercises":[
        {"name":"Flat Barbell Bench Press","sets":3,"low":6,"high":8,"category":"Compound","muscles":["Chest"]}
      ]}
    ]}
    """.utf8)
    let plan = try WorkoutFiles.decodeProgram(data)
    #expect(plan.isValid)
    #expect(plan.closedDays == [4, 7])
    let lift = plan.steps[0].exercises[0]
    #expect(lift.restSeconds == 150)
    #expect(!lift.perLeg)
    #expect(plan.steps[0].variant == .standard)
    let wrapped = try JSONEncoder().encode(String(decoding: data, as: UTF8.self))
    let recovered = try WorkoutFiles.decodeProgram(wrapped)
    #expect(recovered.steps[0].exercises[0].name == lift.name)
    #expect(recovered.id != plan.id)
    var log = TrainingLog()
    try log.reconcileExerciseCatalog()
    let existingID = log.program.steps[0].exercises[0].exerciseID
    try log.importProgram(plan, activate: true)
    #expect(log.program.steps[0].exercises[0].exerciseID == existingID)
    #expect(log.isValid)
}

@Test func programFileErrorsIdentifyRootAndExactField() throws {
    let invalid = Data("""
    {"name":"Test","steps":[{"name":"Upper","exercises":[
      {"name":"Bench","sets":"three","low":6,"high":8,"category":"Compound","muscles":["Chest"]}
    ]}]}
    """.utf8)
    var fieldError = ""
    do { _ = try WorkoutFiles.decodeProgram(invalid) } catch { fieldError = error.localizedDescription }
    #expect(fieldError.contains("steps[0].exercises[0].sets"))
    var arrayError = ""
    do { _ = try WorkoutFiles.decodeProgram(Data("[]".utf8)) } catch { arrayError = error.localizedDescription }
    #expect(arrayError.contains("contains an array"))
    var backupError = ""
    do { _ = try WorkoutFiles.decodeProgram(WorkoutFiles.json(TrainingLog())) } catch { backupError = error.localizedDescription }
    #expect(backupError.contains("full backup"))
    let incompleteBackup = Data("{\"name\":\"Test\"}".utf8)
    var backupRejected = false
    do { _ = try WorkoutFiles.decodeBackup(incompleteBackup) } catch { backupRejected = true }
    #expect(backupRejected)
}
