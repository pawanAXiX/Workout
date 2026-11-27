import Testing
@testable import WorkoutCore

@Test func addingAnExistingPlannedExerciseCopiesItsPrescriptionWithANewIdentity() throws {
    let source = Program.builtIn.steps[0].exercises[0]
    var program = Program.builtIn
    let count = program.steps[1].exercises.count
    try program.steps[1].addPlannedExercise(source)
    let added = try #require(program.steps[1].exercises.last)
    #expect(added.id != source.id)
    #expect(added.name == source.name)
    #expect(added.sets == source.sets)
    #expect(added.low == source.low && added.high == source.high)
    #expect(added.restSeconds == source.restSeconds)
    #expect(added.muscles == source.muscles)
    #expect(program.steps[1].exercises.count == count + 1)
    #expect(program.isValid)
    #expect(throws: FileFormatError.self) { try program.steps[1].addPlannedExercise(source) }
    #expect(program.steps[1].exercises.count == count + 1)
}

@Test func addingCustomExerciseToProgramRequiresMusclesAndLeavesRestStepsAlone() throws {
    var program = Program.builtIn
    var custom = Exercise("  Custom cable press  ", 2, 10, 15, muscles: [.chest])
    custom.isExtra = true
    custom.isOptional = true
    try program.steps[0].addPlannedExercise(custom)
    let added = try #require(program.steps[0].exercises.last)
    #expect(added.name == "Custom cable press")
    #expect(added.isExtra != true && added.isOptional != true)
    #expect(added.id != custom.id)
    let restIndex = program.steps.firstIndex { $0.isRest }
    let rest = try #require(restIndex)
    #expect(throws: FileFormatError.self) { try program.steps[rest].addPlannedExercise(custom) }
    #expect(program.steps[rest].exercises.isEmpty)
    #expect(throws: FileFormatError.self) {
        try program.steps[0].addPlannedExercise(Exercise("Unnamed muscles", 3, 8, 12))
    }
    #expect(program.isValid)
}
