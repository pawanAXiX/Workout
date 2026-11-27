import Foundation
import CSQLite

@MainActor
package final class SQLiteWorkoutDatabase: WorkoutDatabase {
    private let handle: Handle
    private var db: OpaquePointer { handle.db }
    private var needsMigration = false
    package private(set) var recoveryCopyURL: URL?
    private var committedIndexSections: [String: Data]?
    private var cachedDataVersion: Double?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    package init(path: String) throws {
        var pointer: OpaquePointer?
        let code = sqlite3_open_v2(path, &pointer, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard code == SQLITE_OK, let pointer else {
            if let pointer { sqlite3_close(pointer) }
            throw CocoaError(.fileReadNoPermission)
        }
        handle = Handle(db: pointer)
        sqlite3_busy_timeout(db, 3000)
        try execute("PRAGMA foreign_keys = ON")
        let version = try query("PRAGMA user_version").first?[0].number ?? 0
        guard version <= 3 else {
            throw NSError(domain: "MyWorkoutStorage", code: 1, userInfo: [NSLocalizedDescriptionKey: "This database needs a newer version of My Workout."])
        }
        needsMigration = version < 3
        let tableNames = try Set(query("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'").compactMap { $0[0].text })
        let hasTables = !tableNames.isEmpty
        if version == 3 {
            let required: Set<String> = ["records", "exercises", "exercise_slugs", "exercise_muscles",
                "programs", "program_steps", "planned_exercises", "workouts", "workout_drafts",
                "workout_exercises", "working_sets", "program_states", "body_metrics",
                "nutrition_entries", "nutrient_definitions", "nutrition_amounts", "exercise_guides",
                "day_overrides", "coach_conversations", "coach_messages"]
            guard required.isSubset(of: tableNames) else { throw corrupt() }
        }
        let nutritionColumns = try query("PRAGMA table_info(nutrition_entries)")
        let needsEnergyColumn = !nutritionColumns.isEmpty && !nutritionColumns.contains { $0[1].text == "energy_kcal" }
        if hasTables && (needsMigration || needsEnergyColumn), path != ":memory:" {
            recoveryCopyURL = try SQLiteRecoveryCopy.create(source: db, path: path, version: Int(version))
        }
        // Reject future versions and preserve a recovery copy before changing journal
        // mode or schema. Schema preparation must either finish completely or roll back.
        try execute("PRAGMA journal_mode = WAL")
        try execute("BEGIN IMMEDIATE")
        do {
        try execute("CREATE TABLE IF NOT EXISTS records (key TEXT PRIMARY KEY, updated REAL NOT NULL, deleted INTEGER NOT NULL, payload BLOB NOT NULL)")
        try execute("""
        CREATE TABLE IF NOT EXISTS exercises (
          id TEXT PRIMARY KEY, slug TEXT NOT NULL UNIQUE CHECK(length(slug) > 0), name TEXT NOT NULL,
          category TEXT NOT NULL, payload BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS exercise_slugs (
          slug TEXT PRIMARY KEY CHECK(length(slug) > 0), exercise_id TEXT NOT NULL REFERENCES exercises(id) ON DELETE CASCADE);
        CREATE TABLE IF NOT EXISTS exercise_muscles (
          exercise_id TEXT NOT NULL REFERENCES exercises(id) ON DELETE CASCADE, muscle TEXT NOT NULL,
          position INTEGER NOT NULL, PRIMARY KEY(exercise_id,muscle), UNIQUE(exercise_id,position));
        CREATE TABLE IF NOT EXISTS programs (
          id TEXT PRIMARY KEY, record_key TEXT NOT NULL UNIQUE REFERENCES records(key) ON DELETE CASCADE);
        CREATE TABLE IF NOT EXISTS program_steps (
          id TEXT PRIMARY KEY, program_id TEXT NOT NULL REFERENCES programs(id) ON DELETE CASCADE,
          position INTEGER NOT NULL CHECK(position >= 0), payload BLOB NOT NULL, UNIQUE(program_id, position));
        CREATE TABLE IF NOT EXISTS planned_exercises (
          id TEXT PRIMARY KEY, step_id TEXT NOT NULL REFERENCES program_steps(id) ON DELETE CASCADE,
          exercise_id TEXT NOT NULL REFERENCES exercises(id), position INTEGER NOT NULL CHECK(position >= 0),
          payload BLOB NOT NULL, UNIQUE(step_id, position));
        CREATE TABLE IF NOT EXISTS workouts (
          id TEXT PRIMARY KEY, program_id TEXT NOT NULL REFERENCES programs(id),
          record_key TEXT NOT NULL UNIQUE REFERENCES records(key) ON DELETE CASCADE);
        CREATE TABLE IF NOT EXISTS workout_drafts (
          program_id TEXT PRIMARY KEY REFERENCES programs(id),
          workout_id TEXT NOT NULL UNIQUE REFERENCES workouts(id) ON DELETE CASCADE,
          is_active INTEGER NOT NULL CHECK(is_active IN (0,1)));
        CREATE UNIQUE INDEX IF NOT EXISTS one_active_workout ON workout_drafts(is_active) WHERE is_active=1;
        CREATE TABLE IF NOT EXISTS workout_exercises (
          workout_id TEXT NOT NULL REFERENCES workouts(id) ON DELETE CASCADE, id TEXT NOT NULL,
          exercise_id TEXT NOT NULL REFERENCES exercises(id), position INTEGER NOT NULL CHECK(position >= 0),
          payload BLOB NOT NULL, PRIMARY KEY(workout_id, id), UNIQUE(workout_id, position));
        CREATE TABLE IF NOT EXISTS working_sets (
          id TEXT PRIMARY KEY, workout_id TEXT NOT NULL, placement_id TEXT NOT NULL,
          position INTEGER NOT NULL CHECK(position >= 0), payload BLOB NOT NULL,
          FOREIGN KEY(workout_id, placement_id) REFERENCES workout_exercises(workout_id, id) ON DELETE CASCADE,
          UNIQUE(workout_id, placement_id, position));
        CREATE TABLE IF NOT EXISTS program_states (
          program_id TEXT PRIMARY KEY REFERENCES programs(id) ON DELETE CASCADE,
          record_key TEXT NOT NULL UNIQUE REFERENCES records(key) ON DELETE CASCADE);
        CREATE TABLE IF NOT EXISTS body_metrics (
          id TEXT PRIMARY KEY, record_key TEXT NOT NULL UNIQUE REFERENCES records(key) ON DELETE CASCADE,
          kind TEXT NOT NULL, measured_at REAL NOT NULL, value REAL NOT NULL CHECK(value >= 0));
        CREATE TABLE IF NOT EXISTS nutrition_entries (
          id TEXT PRIMARY KEY, day TEXT NOT NULL, payload BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS nutrient_definitions (
          id TEXT PRIMARY KEY, name TEXT NOT NULL, unit TEXT NOT NULL CHECK(unit IN ('g','mg','mcg')),
          is_builtin INTEGER NOT NULL CHECK(is_builtin IN (0,1)));
        INSERT OR IGNORE INTO nutrient_definitions VALUES ('protein','Protein','g',1),('carbs','Carbs','g',1),('fat','Fat','g',1);
        CREATE TABLE IF NOT EXISTS nutrition_amounts (
          entry_id TEXT NOT NULL REFERENCES nutrition_entries(id) ON DELETE CASCADE,
          nutrient_id TEXT NOT NULL REFERENCES nutrient_definitions(id),
          amount REAL NOT NULL CHECK(amount >= 0 AND amount <= 1000000),
          PRIMARY KEY(entry_id,nutrient_id));
        CREATE TABLE IF NOT EXISTS exercise_guides (
          exercise_id TEXT PRIMARY KEY REFERENCES exercises(id), payload BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS day_overrides (
          day TEXT PRIMARY KEY, program_id TEXT NOT NULL REFERENCES programs(id), payload BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS coach_conversations (
          id TEXT PRIMARY KEY, position INTEGER NOT NULL UNIQUE, payload BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS coach_messages (
          id TEXT PRIMARY KEY, conversation_id TEXT NOT NULL REFERENCES coach_conversations(id) ON DELETE CASCADE,
          position INTEGER NOT NULL, payload BLOB NOT NULL, UNIQUE(conversation_id, position));
        CREATE INDEX IF NOT EXISTS planned_exercises_exercise ON planned_exercises(exercise_id);
        CREATE INDEX IF NOT EXISTS workout_exercises_exercise ON workout_exercises(exercise_id);
        CREATE INDEX IF NOT EXISTS workouts_program ON workouts(program_id);
        CREATE INDEX IF NOT EXISTS nutrition_day ON nutrition_entries(day);
        CREATE INDEX IF NOT EXISTS metrics_kind_date ON body_metrics(kind,measured_at);
        """)
        if !(try query("PRAGMA table_info(nutrition_entries)")).contains(where: { $0[1].text == "energy_kcal" }) {
            // Nullable only until the legacy payload migration commits its typed values.
            try execute("ALTER TABLE nutrition_entries ADD COLUMN energy_kcal REAL CHECK(energy_kcal > 0 AND energy_kcal <= 10000)")
        }
        try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    package func read() throws -> [String: WorkoutRow] {
        try execute("BEGIN DEFERRED")
        do {
            guard try query("PRAGMA foreign_key_check").isEmpty else { throw corrupt() }
            let rows = try readRows()
            try execute("COMMIT")
            return rows
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private func readRows() throws -> [String: WorkoutRow] {
        let rows = try query("SELECT key, updated, deleted, payload FROM records")
        var output: [String: WorkoutRow] = [:]
        for row in rows {
            guard let key = row[0].text, let bytes = row[3].data else { throw corrupt() }
            var payload = try object(bytes)
            if let relationalVersion = payload.removeValue(forKey:"_relationalVersion") as? Int {
                if key.hasPrefix("exercise:") {
                    // Catalog rows live only in exercises.
                    throw corrupt()
                } else if key.hasPrefix("program:") {
                    let id = String(key.dropFirst(8))
                    payload["steps"] = try readSteps(id)
                } else if key.hasPrefix("workout:") {
                    let id = String(key.dropFirst(8))
                    var session = try dictionary(payload["session"])
                    session["exercises"] = try query("SELECT payload FROM workout_exercises WHERE workout_id=? ORDER BY position", [.text(id)])
                        .map { try object(requiredData($0[0])) }
                    payload["session"] = session
                    var sets: [String: [[String: Any]]] = [:]
                    for set in try query("SELECT placement_id, payload FROM working_sets WHERE workout_id=? ORDER BY position", [.text(id)]) {
                        guard let placement = set[0].text else { throw corrupt() }
                        sets[placement, default: []].append(try object(requiredData(set[1])))
                    }
                    payload["sets"] = sets
                } else if key == "index" {
                    if relationalVersion >= 2 {
                        let drafts = try query("SELECT workout_id,is_active FROM workout_drafts ORDER BY program_id")
                        payload["active"] = drafts.first(where:{$0[1].number == 1})?[0].text
                        let paused = drafts.filter { $0[1].number == 0 }.compactMap { $0[0].text }
                        payload["suspended"] = paused.isEmpty ? nil : paused
                    }
                    if relationalVersion >= 3 {
                        payload["nutrientDefinitions"] = try query("SELECT id,name,unit FROM nutrient_definitions WHERE is_builtin=0 ORDER BY id").map {
                            guard let id = $0[0].text, let name = $0[1].text, let unit = $0[2].text else { throw corrupt() }
                            return ["id": id, "name": name, "unit": unit]
                        }
                    }
                    payload["nutritionEntries"] = try query("SELECT id,day,energy_kcal,payload FROM nutrition_entries ORDER BY day, id").map { row in
                        var entry = try object(requiredData(row[3]))
                        guard let entryID = row[0].text, let day = row[1].text else { throw corrupt() }
                        if relationalVersion >= 3 {
                            guard row[2].number > 0 else { throw corrupt() }
                            entry["id"] = entryID
                            entry["dayKey"] = day
                            entry["kcal"] = row[2].number
                            var amounts: [String: Double] = [:]
                            for amount in try query("SELECT nutrient_id,amount FROM nutrition_amounts WHERE entry_id=?", [.text(entryID)]) {
                                guard let id = amount[0].text else { throw corrupt() }
                                if let field = ["protein":"proteinG", "carbs":"carbsG", "fat":"fatG"][id] { entry[field] = amount[1].number }
                                else { amounts[id] = amount[1].number }
                            }
                            entry["nutrientAmounts"] = amounts
                        }
                        return entry
                    }
                    var guides: [String: Any] = [:]
                    for guide in try query("SELECT exercise_id, payload FROM exercise_guides") {
                        guard let id = guide[0].text else { throw corrupt() }
                        guides[id] = try object(requiredData(guide[1]))
                    }
                    payload["workoutVideos"] = guides.isEmpty ? nil : guides
                    payload["dayPlanOverrides"] = try query("SELECT payload FROM day_overrides ORDER BY day").map { try object(requiredData($0[0])) }
                } else if key == "coach-local" {
                    payload["conversations"] = try query("SELECT id, payload FROM coach_conversations ORDER BY position").map { chat in
                        guard let id = chat[0].text else { throw corrupt() }
                        var conversation = try object(requiredData(chat[1]))
                        conversation["messages"] = try query("SELECT payload FROM coach_messages WHERE conversation_id=? ORDER BY position", [.text(id)])
                            .map { try object(requiredData($0[0])) }
                        return conversation
                    }
                } else if key.hasPrefix("metric:") {
                    guard let metric = try query("SELECT kind,measured_at,value FROM body_metrics WHERE record_key=?", [.text(key)]).first else { throw corrupt() }
                    payload["kind"] = metric[0].text
                    payload["date"] = metric[1].number
                    payload["value"] = metric[2].number
                }
            }
            output[key] = WorkoutRow(updatedAt: Date(timeIntervalSinceReferenceDate: row[1].number),
                                     softDeleted: row[2].number != 0, payload: try data(payload))
        }
        for row in try query("SELECT id, name, slug, category, payload FROM exercises") {
            guard let id = row[0].text, let name = row[1].text, let slug = row[2].text else { throw corrupt() }
            var definition = try object(requiredData(row[4]))
            definition["name"] = name
            definition["slug"] = slug
            definition["category"] = row[3].text
            definition["muscles"] = try readMuscles(id)
            definition["previousSlugs"] = try query("SELECT slug FROM exercise_slugs WHERE exercise_id=? AND slug<>? ORDER BY slug", [.text(id), .text(slug)]).compactMap { $0[0].text }
            let record = try dictionary(definition["record"])
            let updated = record["updatedAt"] as? Double ?? 0
            output["exercise:" + id] = WorkoutRow(updatedAt: Date(timeIntervalSinceReferenceDate: updated),
                                                  softDeleted: record["isDeleted"] as? Bool ?? false, payload: try data(definition))
        }
        return output
    }

    package func write(_ changes: [String: WorkoutRow], removing: Set<String>) throws {
        var changes = changes
        if needsMigration {
            // Include unchanged legacy records, so state and tracking rows migrate
            // together with the catalog and program graph in the first save.
            var complete = try read()
            for key in removing { complete.removeValue(forKey: key) }
            complete.merge(changes) { _, new in new }
            changes = complete
        }
        try execute("BEGIN IMMEDIATE")
        do {
            let dataVersion = try query("PRAGMA data_version").first?[0].number
            var nextSections = dataVersion == cachedDataVersion ? committedIndexSections : nil
            // Foreign keys can cross records changed in one save, including full restores.
            try execute("PRAGMA defer_foreign_keys = ON")
            // Full restore/sample replacement can assign an existing slug to a
            // different catalog UUID. Remove only explicitly removed definitions
            // before inserts; deferred FKs and rollback protect retained history.
            for key in removing.filter({ $0.hasPrefix("exercise:") }).sorted() {
                try execute("DELETE FROM exercises WHERE id=?", [.text(String(key.dropFirst(9)))])
            }
            for key in changes.keys.filter({ $0.hasPrefix("exercise:") }) {
                let id = String(key.dropFirst(9))
                try execute("DELETE FROM exercise_slugs WHERE exercise_id=?", [.text(id)])
                try execute("DELETE FROM exercise_muscles WHERE exercise_id=?", [.text(id)])
            }
            for key in changes.keys.filter({ $0.hasPrefix("exercise:") }).sorted() {
                let value = try object(changes[key]!.payload)
                let id = String(key.dropFirst(9))
                guard let name = value["name"] as? String, let slug = value["slug"] as? String,
                      let category = value["category"] as? String, try recordID(value) == id else { throw corrupt() }
                var metadata = value
                for field in ["name", "slug", "category", "muscles", "previousSlugs"] { metadata.removeValue(forKey: field) }
                try execute("INSERT INTO exercises VALUES (?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET slug=excluded.slug,name=excluded.name,category=excluded.category,payload=excluded.payload",
                            [.text(id), .text(slug), .text(name), .text(category), .blob(try data(metadata))])
                for alias in Set(value["previousSlugs"] as? [String] ?? []).union([slug]) {
                    try execute("INSERT INTO exercise_slugs VALUES (?,?)", [.text(alias), .text(id)])
                }
                for (position,muscle) in (value["muscles"] as? [String] ?? []).enumerated() {
                    try execute("INSERT INTO exercise_muscles VALUES (?,?,?)", [.text(id), .text(muscle), .integer(position)])
                }
            }
            for key in changes.keys.filter({ !$0.hasPrefix("exercise:") }).sorted(by: writeOrder) {
                let row = changes[key]!
                let index = key == "index" ? try object(row.payload) : nil
                let sections: [String: Data]?
                if let index, index["exerciseIDs"] != nil { sections = try indexSections(index) }
                else { sections = nil }
                try writeRecord(key, row: row, decoded: index, unchangedNutrition: sections?["nutrition"] != nil && sections?["nutrition"] == nextSections?["nutrition"],
                                unchangedGuides: sections?["guides"] != nil && sections?["guides"] == nextSections?["guides"],
                                unchangedOverrides: sections?["overrides"] != nil && sections?["overrides"] == nextSections?["overrides"])
                if key == "index" { nextSections = sections }
            }
            for key in removing.sorted() {
                if key.hasPrefix("exercise:") {
                    try execute("DELETE FROM exercises WHERE id=?", [.text(String(key.dropFirst(9)))])
                } else {
                    if key == "coach-local" { try execute("DELETE FROM coach_conversations") }
                    if key == "index" {
                        try execute("DELETE FROM workout_drafts")
                        try execute("DELETE FROM nutrition_entries")
                        try execute("DELETE FROM exercise_guides")
                        try execute("DELETE FROM day_overrides")
                    }
                    try execute("DELETE FROM records WHERE key=?", [.text(key)])
                }
            }
            guard try query("PRAGMA foreign_key_check").isEmpty else { throw corrupt() }
            try execute("PRAGMA user_version = 3")
            try execute("COMMIT")
            needsMigration = false
            committedIndexSections = removing.contains("index") ? nil : nextSections
            cachedDataVersion = dataVersion
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private func writeOrder(_ lhs: String, _ rhs: String) -> Bool {
        func priority(_ key: String) -> Int { key.hasPrefix("program:") ? 0 : (key.hasPrefix("workout:") ? 1 : 2) }
        return (priority(lhs), lhs) < (priority(rhs), rhs)
    }

    private func indexSections(_ value: [String: Any]) throws -> [String: Data] {
        ["nutrition": try data(["definitions": value["nutrientDefinitions"] ?? [], "entries": value["nutritionEntries"] ?? []]),
         "guides": try data(["guides": value["workoutVideos"] ?? [:]]),
         "overrides": try data(["overrides": value["dayPlanOverrides"] ?? [], "selected": value["selected"] ?? NSNull()])]
    }

    private func writeRecord(_ key: String, row: WorkoutRow, decoded: [String: Any]? = nil, unchangedNutrition: Bool = false,
                             unchangedGuides: Bool = false, unchangedOverrides: Bool = false) throws {
        var value = try decoded ?? object(row.payload)
        if key.hasPrefix("program:") || key.hasPrefix("workout:") || key.hasPrefix("metric:") {
            guard let id = key.split(separator: ":").last, try recordID(value) == String(id) else { throw corrupt() }
        }
        let children = value
        let normalized = key.hasPrefix("program:") || key.hasPrefix("workout:") || key == "coach-local"
            || key.hasPrefix("metric:") || (key == "index" && value["exerciseIDs"] != nil)
        if key.hasPrefix("program:") { value.removeValue(forKey: "steps") }
        if key.hasPrefix("workout:") {
            value.removeValue(forKey: "sets")
            var session = try dictionary(value["session"])
            session.removeValue(forKey: "exercises")
            value["session"] = session
        }
        if key == "index", normalized {
            value.removeValue(forKey: "nutritionEntries")
            value.removeValue(forKey: "nutrientDefinitions")
            value.removeValue(forKey: "workoutVideos")
            value.removeValue(forKey: "dayPlanOverrides")
            value.removeValue(forKey:"active")
            value.removeValue(forKey:"suspended")
        }
        if key == "coach-local" { value.removeValue(forKey: "conversations") }
        if key.hasPrefix("metric:") {
            for field in ["kind","date","value"] { value.removeValue(forKey: field) }
        }
        if normalized { value["_relationalVersion"] = 3 }
        try execute("""
        INSERT INTO records VALUES (?,?,?,?) ON CONFLICT(key) DO UPDATE SET
          updated=excluded.updated,deleted=excluded.deleted,payload=excluded.payload
        """, [.text(key), .real(row.updatedAt.timeIntervalSinceReferenceDate),
               .integer(row.softDeleted ? 1 : 0), .blob(try data(value))])

        if key.hasPrefix("program:") {
            let id = String(key.dropFirst(8))
            try execute("INSERT INTO programs VALUES (?,?) ON CONFLICT(id) DO NOTHING", [.text(id), .text(key)])
            try execute("DELETE FROM program_steps WHERE program_id=?", [.text(id)])
            for (position, source) in (children["steps"] as? [[String: Any]] ?? []).enumerated() {
                var step = source
                let stepID = try recordID(step)
                step.removeValue(forKey: "exercises")
                try execute("INSERT INTO program_steps VALUES (?,?,?,?)", [.text(stepID), .text(id), .integer(position), .blob(try data(step))])
                for (order, source) in (source["exercises"] as? [[String: Any]] ?? []).enumerated() {
                    var lift = source
                    let placement = try recordID(lift)
                    guard let definition = lift["definitionID"] as? String else { throw corrupt() }
                    for field in ["name", "category", "muscles", "definitionID"] { lift.removeValue(forKey: field) }
                    try execute("INSERT INTO planned_exercises VALUES (?,?,?,?,?)",
                                [.text(placement), .text(stepID), .text(definition), .integer(order), .blob(try data(lift))])
                }
            }
        } else if key.hasPrefix("workout:") {
            let id = String(key.dropFirst(8))
            guard let program = children["programID"] as? String else { throw corrupt() }
            try execute("INSERT INTO workouts VALUES (?,?,?) ON CONFLICT(id) DO UPDATE SET program_id=excluded.program_id",
                        [.text(id), .text(program), .text(key)])
            try execute("DELETE FROM workout_exercises WHERE workout_id=?", [.text(id)])
            let session = try dictionary(children["session"])
            let sets = children["sets"] as? [String: [[String: Any]]] ?? [:]
            let exercises = session["exercises"] as? [[String: Any]] ?? []
            let placements = try Set(exercises.map(recordID))
            guard Set(sets.keys).isSubset(of: placements) else { throw corrupt() }
            for (position, lift) in exercises.enumerated() {
                let placement = try recordID(lift)
                guard let definition = lift["definitionID"] as? String else { throw corrupt() }
                try execute("INSERT INTO workout_exercises VALUES (?,?,?,?,?)",
                            [.text(id), .text(placement), .text(definition), .integer(position), .blob(try data(lift))])
                for (order, set) in (sets[placement] ?? []).enumerated() {
                    try execute("INSERT INTO working_sets VALUES (?,?,?,?,?)",
                                [.text(try recordID(set)), .text(id), .text(placement), .integer(order), .blob(try data(set))])
                }
            }
        } else if key.hasPrefix("state:") {
            try execute("INSERT INTO program_states VALUES (?,?) ON CONFLICT(program_id) DO NOTHING",
                        [.text(String(key.dropFirst(6))), .text(key)])
        } else if key.hasPrefix("metric:") {
            guard let kind = children["kind"] as? String, let date = children["date"] as? Double,
                  let value = children["value"] as? Double else { throw corrupt() }
            try execute("INSERT INTO body_metrics VALUES (?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET kind=excluded.kind,measured_at=excluded.measured_at,value=excluded.value",
                        [.text(String(key.dropFirst(7))), .text(key), .text(kind), .real(date), .real(value)])
        } else if key == "index", normalized {
            try execute("DELETE FROM workout_drafts")
            let current = children["active"] as? String
            let parked = children["suspended"] as? [String] ?? []
            for id in parked + (current.map { [$0] } ?? []) {
                guard let row = try query("SELECT program_id FROM workouts WHERE id=?",[.text(id)]).first,
                      let program = row[0].text else { throw corrupt() }
                if id == current { guard program == children["selected"] as? String else { throw corrupt() } }
                try execute("INSERT INTO workout_drafts VALUES (?,?,?)",[.text(program),.text(id),.integer(id == current ? 1 : 0)])
            }
            if !unchangedNutrition {
                try execute("DELETE FROM nutrition_entries")
                try execute("DELETE FROM nutrient_definitions WHERE is_builtin=0")
                for definition in children["nutrientDefinitions"] as? [[String: Any]] ?? [] {
                    guard let id = definition["id"] as? String, let name = definition["name"] as? String,
                          let unit = definition["unit"] as? String else { throw corrupt() }
                    try execute("INSERT INTO nutrient_definitions VALUES (?,?,?,0)", [.text(id),.text(name),.text(unit)])
                }
                for source in children["nutritionEntries"] as? [[String: Any]] ?? [] {
                    guard let id = source["id"] as? String, let day = source["dayKey"] as? String,
                          let kcal = source["kcal"] as? Double else { throw corrupt() }
                    var entry = source
                    for field in ["id", "dayKey", "kcal"] { entry.removeValue(forKey: field) }
                    var amounts = source["nutrientAmounts"] as? [String: Double] ?? [:]
                    for (nutrient,field) in ["protein":"proteinG", "carbs":"carbsG", "fat":"fatG"] {
                        if let value = source[field] as? Double { amounts[nutrient] = value }
                        entry.removeValue(forKey:field)
                    }
                    entry.removeValue(forKey:"nutrientAmounts")
                    try execute("INSERT INTO nutrition_entries (id,day,payload,energy_kcal) VALUES (?,?,?,?)", [.text(id), .text(day), .blob(try data(entry)), .real(kcal)])
                    for (nutrient,amount) in amounts {
                        try execute("INSERT INTO nutrition_amounts VALUES (?,?,?)", [.text(id),.text(nutrient),.real(amount)])
                    }
                }
            }
            if !unchangedGuides {
                try execute("DELETE FROM exercise_guides")
                for (id, guide) in children["workoutVideos"] as? [String: Any] ?? [:] {
                    try execute("INSERT INTO exercise_guides VALUES (?,?)", [.text(id), .blob(try data(try dictionary(guide)))])
                }
            }
            if !unchangedOverrides {
                try execute("DELETE FROM day_overrides")
                for override in children["dayPlanOverrides"] as? [[String: Any]] ?? [] {
                    guard let day = override["dayKey"] as? String, let program = children["selected"] as? String else { throw corrupt() }
                    try execute("INSERT INTO day_overrides VALUES (?,?,?)", [.text(day), .text(program), .blob(try data(override))])
                }
            }
        } else if key == "coach-local" {
            try execute("DELETE FROM coach_conversations")
            for (position, source) in (children["conversations"] as? [[String: Any]] ?? []).enumerated() {
                var chat = source
                guard let id = chat["id"] as? String else { throw corrupt() }
                chat.removeValue(forKey: "messages")
                try execute("INSERT INTO coach_conversations VALUES (?,?,?)", [.text(id), .integer(position), .blob(try data(chat))])
                for (order, message) in (source["messages"] as? [[String: Any]] ?? []).enumerated() {
                    guard let messageID = message["id"] as? String else { throw corrupt() }
                    try execute("INSERT INTO coach_messages VALUES (?,?,?,?)",
                                [.text(messageID), .text(id), .integer(order), .blob(try data(message))])
                }
            }
        }
    }

    private func readSteps(_ programID: String) throws -> [[String: Any]] {
        try query("SELECT id,payload FROM program_steps WHERE program_id=? ORDER BY position", [.text(programID)]).map { row in
            guard let id = row[0].text else { throw corrupt() }
            var step = try object(requiredData(row[1]))
            step["exercises"] = try query("""
            SELECT p.payload,e.name,e.category,e.id FROM planned_exercises p JOIN exercises e ON e.id=p.exercise_id
            WHERE p.step_id=? ORDER BY p.position
            """, [.text(id)]).map { row in
                var lift = try object(requiredData(row[0]))
                lift["name"] = row[1].text
                lift["category"] = row[2].text
                guard let exerciseID = row[3].text else { throw corrupt() }
                lift["definitionID"] = exerciseID
                lift["muscles"] = try readMuscles(exerciseID)
                return lift
            }
            return step
        }
    }

    private func readMuscles(_ exerciseID: String) throws -> [String] {
        try query("SELECT muscle FROM exercise_muscles WHERE exercise_id=? ORDER BY position", [.text(exerciseID)]).compactMap { $0[0].text }
    }

    package func foreignKeyViolations() throws -> Int { try query("PRAGMA foreign_key_check").count }

    private enum Value {
        case text(String), integer(Int), real(Double), blob(Data), null
        var text: String? { if case let .text(value) = self { value } else { nil } }
        var data: Data? { if case let .blob(value) = self { value } else { nil } }
        var number: Double {
            switch self { case let .real(value): value; case let .integer(value): Double(value); default: 0 }
        }
    }

    private func query(_ sql: String, _ values: [Value] = []) throws -> [[Value]] {
        var result: [[Value]] = []
        try statement(sql, values) { statement in
            var status = sqlite3_step(statement)
            while status == SQLITE_ROW {
                var row: [Value] = []
                for column in 0..<sqlite3_column_count(statement) {
                    switch sqlite3_column_type(statement, column) {
                    case SQLITE_TEXT: row.append(.text(String(cString: sqlite3_column_text(statement, column))))
                    case SQLITE_BLOB:
                        let count = Int(sqlite3_column_bytes(statement, column))
                        row.append(.blob(sqlite3_column_blob(statement, column).map { Data(bytes: $0, count: count) } ?? Data()))
                    case SQLITE_FLOAT: row.append(.real(sqlite3_column_double(statement, column)))
                    case SQLITE_INTEGER: row.append(.integer(Int(sqlite3_column_int64(statement, column))))
                    default: row.append(.null)
                    }
                }
                result.append(row)
                status = sqlite3_step(statement)
            }
            try check(status, expected: SQLITE_DONE)
        }
        return result
    }

    private func execute(_ sql: String, _ values: [Value] = []) throws {
        if values.isEmpty {
            try check(sqlite3_exec(db, sql, nil, nil, nil))
        } else {
            try statement(sql, values) { try check(sqlite3_step($0), expected: SQLITE_DONE) }
        }
    }

    private func statement(_ sql: String, _ values: [Value], body: (OpaquePointer) throws -> Void) throws {
        var prepared: OpaquePointer?
        try check(sqlite3_prepare_v2(db, sql, -1, &prepared, nil))
        guard let prepared else { throw corrupt() }
        defer { sqlite3_finalize(prepared) }
        for (offset, value) in values.enumerated() {
            let column = Int32(offset + 1)
            switch value {
            case let .text(text): try check(sqlite3_bind_text(prepared, column, text, -1, transient))
            case let .integer(number): try check(sqlite3_bind_int64(prepared, column, sqlite3_int64(number)))
            case let .real(number): try check(sqlite3_bind_double(prepared, column, number))
            case let .blob(data):
                try check(data.withUnsafeBytes { sqlite3_bind_blob(prepared, column, $0.baseAddress, Int32($0.count), transient) })
            case .null: try check(sqlite3_bind_null(prepared, column))
            }
        }
        try body(prepared)
    }

    private func object(_ data: Data) throws -> [String: Any] { try dictionary(JSONSerialization.jsonObject(with: data)) }
    private func dictionary(_ value: Any?) throws -> [String: Any] {
        guard let value = value as? [String: Any] else { throw corrupt() }
        return value
    }
    private func data(_ value: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: value, options: .sortedKeys) }
    private func recordID(_ value: [String: Any]) throws -> String {
        guard let id = try dictionary(value["record"])["id"] as? String else { throw corrupt() }
        return id
    }
    private func requiredData(_ value: Value) throws -> Data { guard let data = value.data else { throw corrupt() }; return data }
    private func corrupt() -> CocoaError { CocoaError(.fileReadCorruptFile) }
    private func check(_ code: Int32, expected: Int32 = SQLITE_OK) throws {
        guard code == expected else {
            throw NSError(domain: "SQLite", code: Int(code), userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
        }
    }
    private final class Handle {
        let db: OpaquePointer
        init(db: OpaquePointer) { self.db = db }
        deinit { sqlite3_close(db) }
    }
}
