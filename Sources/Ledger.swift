import Foundation
import SQLite3

/// One connection per session. The caller serializes all access.
final class Ledger {
    static let filename = "练习数据.keytrace"
    private static let applicationID = 0x4B545243 // KTRC
    private static let version = 1
    private let db: OpaquePointer
    private var lastNote: Date?

    convenience init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(Self.filename)
        try self.init(file: file, create: !FileManager.default.fileExists(atPath: file.path))
    }

    convenience init(file: URL, create: Bool) throws {
        if create {
            try self.init(new: file) { try $0.createTables() }
        } else {
            try Ledger(opening: file, readOnly: true).validate(legacy: false)
            try self.init(opening: file, readOnly: false)
            try run("PRAGMA journal_mode = DELETE")
        }
    }

    static func snapshot(from source: URL, to destination: URL, legacy: Bool = false) throws {
        var input = try Ledger(opening: source, readOnly: true)
        // Pin the same read snapshot for validation and backup, including committed WAL pages.
        do {
            try input.run("BEGIN")
            try input.validate(legacy: legacy)
        } catch {
            // macOS may require WAL sidecars even for a fully checkpointed old database.
            // Never bypass SQLite locking when a journal could contain newer data.
            guard legacy, sqlite3_errcode(input.db) == SQLITE_CANTOPEN,
                  !FileManager.default.fileExists(atPath: source.path + "-wal"),
                  !FileManager.default.fileExists(atPath: source.path + "-journal") else { throw error }
            input = try Ledger(opening: source, readOnly: true, immutable: true)
            try input.validate(legacy: true)
        }
        _ = try Ledger(new: destination) { output in
            guard let backup = sqlite3_backup_init(output.db, "main", input.db, "main") else {
                throw Failure(tr("无法开始复制练琴存档", "Could not start copying the practice archive"), output.db)
            }
            let result = sqlite3_backup_step(backup, -1)
            let finish = sqlite3_backup_finish(backup)
            guard result == SQLITE_DONE, finish == SQLITE_OK else {
                throw Failure(tr("无法复制练琴存档", "Could not copy the practice archive"), output.db)
            }
        }
    }

    private convenience init(new file: URL, populate: (Ledger) throws -> Void) throws {
        // SQLite's OPEN_EXCLUSIVE does not guarantee exclusive creation at sqlite3_open_v2.
        try Data().write(to: file, options: .withoutOverwriting)
        do {
            try self.init(opening: file, readOnly: false)
            try populate(self)
            // A WAL backup inherits the old journal mode. Keep committed data in the main file.
            try run("PRAGMA journal_mode = DELETE")
            try transaction {
                try run("PRAGMA application_id = \(Self.applicationID)")
                try run("PRAGMA user_version = \(Self.version)")
            }
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    private init(opening file: URL, readOnly: Bool, immutable: Bool = false) throws {
        guard file.isFileURL, try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw Failure(tr("请选择练琴存档数据文件", "Select a practice archive file"))
        }
        let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE
        let path = immutable ? URL(fileURLWithPath: file.path).absoluteString + "?immutable=1" : file.path
        var handle: OpaquePointer?
        guard sqlite3_open_v2(path, &handle, flags | SQLITE_OPEN_URI, nil) == SQLITE_OK, let handle else {
            defer { sqlite3_close(handle) }
            throw Failure(tr("无法打开练琴数据库", "Could not open the practice database"), handle)
        }
        db = handle
        sqlite3_busy_timeout(db, 250)
        try run("PRAGMA trusted_schema = OFF")
        if !readOnly {
            guard sqlite3_db_readonly(db, "main") == 0 else { throw Failure(tr("练琴存档不可写", "Cannot write to this practice archive")) }
            // Apple's persistent WAL setting can otherwise leave a stale -shm after a backup.
            var persist: Int32 = 0
            sqlite3_file_control(db, "main", SQLITE_FCNTL_PERSIST_WAL, &persist)
            try run("PRAGMA synchronous = NORMAL")
            try run("PRAGMA foreign_keys = ON")
        }
    }

    private func createTables() throws {
        try run("CREATE TABLE days (day INTEGER PRIMARY KEY, stats BLOB NOT NULL)")
        try run("""
            CREATE TABLE takes (
                id TEXT PRIMARY KEY NOT NULL, title TEXT NOT NULL, created REAL NOT NULL,
                duration REAL NOT NULL DEFAULT 0, notes INTEGER NOT NULL DEFAULT 0,
                audio INTEGER NOT NULL DEFAULT 0
            )
            """)
        try run("""
            CREATE TABLE events (
                seq INTEGER PRIMARY KEY, take TEXT NOT NULL REFERENCES takes(id) ON DELETE CASCADE,
                time REAL NOT NULL, status INTEGER NOT NULL, data1 INTEGER NOT NULL, data2 INTEGER NOT NULL
            )
            """)
        try run("CREATE INDEX take_events ON events(take, time)")
    }

    deinit { sqlite3_close(db) }

    private func validate(legacy: Bool) throws {
        func scalar(_ sql: String) throws -> String {
            var value = ""
            try run(sql) { value = string($0, 0) }
            return value
        }
        let app = try scalar("PRAGMA application_id")
        let version = try scalar("PRAGMA user_version")
        guard (app == String(Self.applicationID) && version == String(Self.version))
                || (legacy && app == "0" && version == "0") else {
            throw Failure(tr("不是琴迹存档，或存档版本不受支持", "Invalid or unsupported KeyTrace archive"))
        }
        guard try scalar("PRAGMA quick_check(1)") == "ok",
              try scalar("SELECT count(*) FROM sqlite_schema WHERE type='table' AND name IN ('days','takes','events')") == "3",
              try scalar("SELECT count(*) FROM sqlite_schema WHERE type IN ('trigger','view')") == "0",
              try scalar("""
                SELECT count(*) FROM pragma_foreign_key_list('events')
                WHERE "table"='takes' AND "from"='take' AND "to"='id' AND on_delete='CASCADE'
                """) == "1" else {
            throw Failure(tr("练琴存档结构损坏", "The archive structure is damaged"))
        }
        for (table, key) in ["days": "day", "takes": "id", "events": "seq"] {
            guard try scalar("SELECT group_concat(name) FROM pragma_table_info('\(table)') WHERE pk>0") == key else {
                throw Failure(tr("练琴存档缺少主键", "The archive is missing a primary key"))
            }
        }
        try run("PRAGMA foreign_key_check") { _ in throw Failure(tr("录音与事件不匹配", "Recording events do not match the recordings")) }
        _ = try allDays()
        _ = try takes()
        try run("SELECT time, status, data1, data2, seq, take FROM events") { _ = try event($0) }
    }

    // MARK: Practice

    // Civil dates travel with the player. A Dec 17 practice day stays Dec 17
    // even when the Mac changes time zone.
    private func dayNumber(_ date: Date) -> Int {
        let parts = Calendar(identifier:.gregorian).dateComponents([.year,.month,.day], from:date)
        return parts.year! * 10000 + parts.month! * 100 + parts.day!
    }
    private func localMidnight(_ number: Int) throws -> Date {
        guard (10101...99991231).contains(number) else { throw Failure(tr("无效的练习日期", "Invalid practice date")) }
        let cal = Calendar(identifier:.gregorian)
        let parts = DateComponents(year:number / 10000,month:number / 100 % 100,day:number % 100)
        guard let date = cal.date(from:parts), dayNumber(date) == number else { throw Failure(tr("无效的练习日期", "Invalid practice date")) }
        return cal.startOfDay(for:date)
    }
    func allDays() throws -> [Date: DayStats] {
        try readDays()
    }

    private func readDays(_ day: Date? = nil) throws -> [Date: DayStats] {
        var result: [Date: DayStats] = [:]
        let sql = "SELECT day, stats FROM days" + (day == nil ? "" : " WHERE day = ?")
        let decoder = JSONDecoder()
        try run(sql, day.map { [.int(dayNumber($0))] } ?? []) { statement in
            let start = try localMidnight(Int(sqlite3_column_int64(statement, 0)))
            let size = Int(sqlite3_column_bytes(statement, 1))
            guard size <= 65536, let bytes = sqlite3_column_blob(statement, 1) else {
                throw Failure(tr("练琴统计数据为空或过大", "Practice statistics are empty or too large"))
            }
            let data = Data(bytes: bytes, count: size)
            guard let stats = try? decoder.decode(DayStats.self, from: data) else {
                throw Failure(tr("练琴统计数据格式错误", "Invalid format for practice statistics"))
            }
            try validate(stats)
            result[start] = stats
        }
        return result
    }

    private func validate(_ stats: DayStats) throws {
        // Bound every bucket before adding. Even a full calendar must fit in Int.
        let range = 0...Int(Int32.max)
        guard (0...Double(Int32.max)).contains(stats.seconds),
              [stats.counts, stats.sums, stats.histogram].allSatisfy({
                  $0.count == 128 && $0.allSatisfy(range.contains)
              }),
              stats.histogram[0] == 0, stats.histogram.reduce(0, +) == stats.total,
              stats.histogram.enumerated().reduce(0, { $0 + $1.offset * $1.element }) == stats.sums.reduce(0, +),
              zip(stats.counts, stats.sums).allSatisfy({ ($0...($0 * 127)).contains($1) }) else {
            throw Failure(tr("练琴统计数据异常", "Invalid practice statistics"))
        }
    }

    /// Count note attacks once, and measure the union of adjacent note intervals.
    /// A pedal or stray release cannot start a practice session.
    func ingest(_ event: PianoEvent, at date: Date, idle: Double) throws -> [Date: DayStats] {
        guard (0x80...0x9F).contains(event.status),
              (0...127).contains(event.data1), (0...127).contains(event.data2) else { return [:] }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: date)
        var seconds: [Date: Double] = [:]
        if event.isOn { seconds[today] = 0 }
        if var cursor = lastNote, date >= cursor, date.timeIntervalSince(cursor) <= idle {
            while cursor < date {
                guard let day = calendar.dateInterval(of: .day, for: cursor), day.end > cursor else {
                    throw Failure(tr("无法确定练习日期", "Could not determine the practice date"))
                }
                let end = min(date, day.end)
                seconds[day.start, default: 0] += end.timeIntervalSince(cursor)
                cursor = end
            }
        } else if !event.isOn {
            lastNote = nil
            return [:]
        }

        var changed: [Date: DayStats] = [:]
        if !seconds.isEmpty {
            try transaction {
                for (day, elapsed) in seconds {
                    var stats = try readDays(day)[day] ?? DayStats()
                    stats.seconds += elapsed
                    if event.isOn && day == today {
                        stats.counts[event.data1] += 1
                        stats.sums[event.data1] += event.data2
                        stats.histogram[event.data2] += 1
                    }
                    try validate(stats)
                    try run("""
                        INSERT INTO days(day, stats) VALUES (?, ?)
                        ON CONFLICT(day) DO UPDATE SET stats = excluded.stats
                        """, [.int(dayNumber(day)), .blob(try JSONEncoder().encode(stats))])
                    changed[day] = stats
                }
            }
        }
        lastNote = date
        return changed
    }

    func finishSession() { lastNote = nil }

    // MARK: Recordings

    func begin(id: String, title: String, created: Date) throws {
        guard (Date.distantPast...Date.distantFuture).contains(created) else { throw Failure(tr("录音日期无效", "Invalid recording date")) }
        try run("INSERT INTO takes(id, title, created) VALUES (?, ?, ?)",
                [.text(id), .text(title), .real(created.timeIntervalSinceReferenceDate)])
    }

    func append(_ events: [PianoEvent], to id: String) throws {
        guard !events.isEmpty else { return }
        try transaction {
            var notes = 0
            var duration = 0.0
            try prepare("INSERT INTO events(take, time, status, data1, data2) VALUES (?, ?, ?, ?, ?)") { statement in
                for e in events {
                    try validate(e)
                    try execute(statement, [.text(id), .real(e.time), .int(e.status), .int(e.data1), .int(e.data2)])
                    sqlite3_reset(statement)
                    if e.isOn { notes += 1 }
                    duration = max(duration, e.time)
                }
            }
            // Keep unfinished takes playable even if the app quits before finish().
            try run("UPDATE takes SET notes = notes + ?, duration = max(duration, ?) WHERE id = ?",
                    [.int(notes), .real(duration), .text(id)])
        }
    }

    func finish(id: String, duration: Double, hasAudio: Bool) throws {
        guard (0..<1e8).contains(duration) else { throw Failure(tr("录音时长无效", "Invalid recording duration")) }
        try run("UPDATE takes SET duration = max(duration, ?), audio = ? WHERE id = ?",
                [.real(duration), .int(hasAudio ? 1 : 0), .text(id)])
    }

    func takes() throws -> [Take] {
        var result: [Take] = []
        try run("SELECT id, title, created, duration, notes, audio FROM takes ORDER BY created DESC, rowid DESC") { s in
            guard sqlite3_column_type(s, 0) == SQLITE_TEXT, sqlite3_column_type(s, 1) == SQLITE_TEXT,
                  sqlite3_column_type(s, 2) == SQLITE_FLOAT, sqlite3_column_type(s, 3) == SQLITE_FLOAT,
                  sqlite3_column_type(s, 4) == SQLITE_INTEGER, sqlite3_column_type(s, 5) == SQLITE_INTEGER else {
                throw Failure(tr("录音信息格式错误", "Invalid recording metadata format"))
            }
            let created = Date(timeIntervalSinceReferenceDate: sqlite3_column_double(s, 2))
            let duration = sqlite3_column_double(s, 3)
            let notes = Int(sqlite3_column_int64(s, 4))
            let audio = sqlite3_column_int64(s, 5)
            guard (Date.distantPast...Date.distantFuture).contains(created), (0..<1e8).contains(duration),
                  (0...Int(Int32.max)).contains(notes), (0...1).contains(audio) else {
                throw Failure(tr("录音信息无效", "Invalid recording metadata"))
            }
            result.append(Take(id: string(s, 0), title: string(s, 1), created: created,
                               duration: duration, noteCount: notes, hasAudio: audio != 0))
        }
        return result
    }

    private func validate(_ e: PianoEvent) throws {
        guard (0..<1e8).contains(e.time), (128...239).contains(e.status),
              (0...127).contains(e.data1), (0...127).contains(e.data2) else {
            throw Failure(tr("录音事件无效", "Invalid recording event"))
        }
    }

    private func event(_ s: OpaquePointer) throws -> PianoEvent {
        guard sqlite3_column_type(s, 0) == SQLITE_FLOAT, sqlite3_column_type(s, 1) == SQLITE_INTEGER,
              sqlite3_column_type(s, 2) == SQLITE_INTEGER, sqlite3_column_type(s, 3) == SQLITE_INTEGER else {
            throw Failure(tr("录音事件格式错误", "Invalid recording event format"))
        }
        let e = PianoEvent(time: sqlite3_column_double(s, 0), status: Int(sqlite3_column_int64(s, 1)),
                           data1: Int(sqlite3_column_int64(s, 2)), data2: Int(sqlite3_column_int64(s, 3)))
        try validate(e)
        return e
    }

    func events(for id: String) throws -> [PianoEvent] {
        var result: [PianoEvent] = []
        try run("SELECT time, status, data1, data2 FROM events WHERE take = ? ORDER BY time, seq", [.text(id)]) { s in
            result.append(try event(s))
        }
        return result
    }

    func rename(id: String, title: String) throws {
        try run("UPDATE takes SET title = ? WHERE id = ?", [.text(title), .text(id)])
    }

    func delete(id: String) throws {
        try run("DELETE FROM takes WHERE id = ?", [.text(id)])
    }

    // Created lazily so opening a legacy album never requires a schema conversion.
    func saveTempo(id:String,record:TempoRecord) throws {
        guard record.valid else { throw Failure(tr("录音速度数据无效", "Invalid tempo data for this recording")) }
        let data=try JSONEncoder().encode(record)
        try transaction {
            try run("""
                CREATE TABLE IF NOT EXISTS take_tempos (
                    take TEXT NOT NULL PRIMARY KEY REFERENCES takes(id) ON DELETE CASCADE,
                    track BLOB NOT NULL
                )
                """)
            try run("INSERT INTO take_tempos(take,track) VALUES (?,?) ON CONFLICT(take) DO UPDATE SET track=excluded.track",
                    [.text(id),.blob(data)])
        }
    }
    func tempo(for id:String) throws -> TempoRecord? {
        var hasTable=false
        try run("SELECT 1 FROM sqlite_schema WHERE type='table' AND name='take_tempos'") { _ in hasTable=true }
        guard hasTable else { return nil }
        var record:TempoRecord?
        try run("SELECT track FROM take_tempos WHERE take=?",[.text(id)]) { stmt in
            guard let bytes=sqlite3_column_blob(stmt,0) else { throw Failure(tr("录音速度数据为空", "No tempo data for this recording")) }
            let data=Data(bytes:bytes,count:Int(sqlite3_column_bytes(stmt,0)))
            let decoded=try JSONDecoder().decode(TempoRecord.self,from:data)
            guard decoded.valid else { throw Failure(tr("录音速度数据无效", "Invalid tempo data for this recording")) }
            record=decoded
        }
        return record
    }

    // MARK: SQLite

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String, _ db: OpaquePointer? = nil) {
            errorDescription = message + (db.map {
                let detail = String(cString: sqlite3_errmsg($0))
                return tr("（\(detail)）", " (\(detail))")
            } ?? "")
        }
    }

    private func transaction(_ changes: () throws -> Void) throws {
        try run("BEGIN IMMEDIATE")
        do {
            try changes()
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    private func string(_ s: OpaquePointer, _ index: Int32) -> String {
        let bytes = sqlite3_column_text(s, index)
        return String(decoding: UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(s, index))), as: UTF8.self)
    }

    private func prepare(_ sql: String, _ body: (OpaquePointer) throws -> Void) throws {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else {
            throw Failure(tr("无法准备数据库操作", "Could not prepare the database operation"), db)
        }
        defer { sqlite3_finalize(s) }
        try body(s)
    }

    private enum Value {
        case int(Int), real(Double), text(String), blob(Data)
    }

    private func run(_ sql: String, _ values: [Value] = [], row: (OpaquePointer) throws -> Void = { _ in }) throws {
        try prepare(sql) { try execute($0, values, row: row) }
    }

    private func execute(_ s: OpaquePointer, _ values: [Value], row: (OpaquePointer) throws -> Void = { _ in }) throws {
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (offset, value) in values.enumerated() {
            let i = Int32(offset + 1)
            let code: Int32
            switch value {
            case let .int(x): code = sqlite3_bind_int64(s, i, Int64(x))
            case let .real(x): code = sqlite3_bind_double(s, i, x)
            case let .text(x): code = sqlite3_bind_text(s, i, x, Int32(x.utf8.count), transient)
            case let .blob(x):
                code = x.withUnsafeBytes { sqlite3_bind_blob(s, i, $0.baseAddress, Int32($0.count), transient) }
            }
            guard code == SQLITE_OK else { throw Failure(tr("无法绑定数据库参数", "Could not bind database parameters"), db) }
        }
        while true {
            switch sqlite3_step(s) {
            case SQLITE_ROW: try row(s)
            case SQLITE_DONE: return
            default: throw Failure(tr("练琴数据库操作失败", "Practice database operation failed"), db)
            }
        }
    }
}
