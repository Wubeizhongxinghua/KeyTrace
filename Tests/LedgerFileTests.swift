import Foundation
import SQLite3

@main
struct LedgerFileTests {
    static func main() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("Ledger-\(UUID())", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }
        let legacy = folder.appendingPathComponent("KeyTrace.sqlite3")
        let file = folder.appendingPathComponent("练习数据.keytrace")
        let copy = folder.appendingPathComponent("副本.keytrace")
        let missing = folder.appendingPathComponent("未创建.keytrace")
        let foreign = folder.appendingPathComponent("其他文件.keytrace")
        let bytes = Data("other content".utf8)
        try bytes.write(to: foreign)
        reject { _ = try Ledger(file: missing, create: false) }
        reject { _ = try Ledger(file: foreign, create: false) }
        reject { _ = try Ledger(file: foreign, create: true) }
        reject { try Ledger.snapshot(from: foreign, to: missing, legacy: true) }
        try check(!fm.fileExists(atPath: missing.path) && Data(contentsOf: foreign) == bytes)

        let date = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let note = PianoEvent(time: 0, status: 144, data1: 64, data2: 77)
        let release = PianoEvent(time: 1.25, status: 128, data1: 64, data2: 0)
        let days: [Date: DayStats]
        do {
            let db = try Ledger(file: legacy, create: true)
            _ = try db.ingest(note, at: date, idle: 5)
            days = try db.ingest(release, at: date.addingTimeInterval(1.25), idle: 5)
            try db.begin(id: "a", title: "初稿", created: date)
            try db.append([note], to: "a")
            reject { try db.append([release, .init(time: 2, status: 144, data1: 128, data2: 1)], to: "a") }
            try check(db.events(for: "a") == [note])
        }

        try withSQLite(legacy) { sql in
            sql("PRAGMA application_id=0; PRAGMA user_version=0; PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0")
            let original = try Data(contentsOf: legacy)
            sql("""
                BEGIN;
                INSERT INTO events(take,time,status,data1,data2) VALUES('a',1.25,128,64,0);
                UPDATE takes SET title='已提交', duration=1.25, audio=1;
                COMMIT;
                """)
            try check(fm.fileExists(atPath: legacy.path + "-wal") && Data(contentsOf: legacy) == original)
            reject { _ = try Ledger(file: legacy, create: false) }
            reject { try Ledger.snapshot(from: legacy, to: file) }
            try check(!fm.fileExists(atPath: file.path))
            sql("BEGIN IMMEDIATE; UPDATE takes SET title='未提交'")
            try Ledger.snapshot(from: legacy, to: file, legacy: true)
            sql("ROLLBACK")
            try check(Data(contentsOf: legacy) == original)
            sql("PRAGMA wal_checkpoint(TRUNCATE)")
        }

        let take = Take(id: "a", title: "已提交", created: date, duration: 1.25, noteCount: 1, hasAudio: true)
        let standalone = folder.appendingPathComponent("旧备份 #1.sqlite3")
        let restored = folder.appendingPathComponent("已恢复.keytrace")
        try fm.copyItem(at: legacy, to: standalone)
        try Ledger.snapshot(from: standalone, to: restored, legacy: true)
        try check(Ledger(file: restored, create: false).takes() == [take])
        for db in [file, standalone, restored] {
            try check(!fm.fileExists(atPath: db.path + "-wal") && !fm.fileExists(atPath: db.path + "-shm"))
        }
        do {
            let db = try Ledger(directory: folder)
            try check(Ledger.filename == file.lastPathComponent)
            try check(db.allDays() == days)
            try check(db.takes() == [take])
            try check(db.events(for: "a") == [note, release])
            try Ledger.snapshot(from: file, to: copy)
            try db.rename(id: "a", title: "新名字")
            try check(!fm.fileExists(atPath: file.path + "-wal"))
            // A live archive can also be copied by Finder between commits.
            let moved = folder.appendingPathComponent("换位置.keytrace")
            try fm.copyItem(at: file, to: moved)
            try check(Ledger(file: moved, create: false).takes().first?.title == "新名字")
            reject { try Ledger.snapshot(from: file, to: copy) }
            reject { _ = try Ledger(file: copy, create: true) }
            reject { try Ledger.snapshot(from: file, to: file) }
            try check(Ledger(file: copy, create: false).takes() == [take])
        }

        var corrupt = DayStats()
        corrupt.counts[0] = Int.max
        corrupt.counts[1] = 1
        let json = String(decoding: try JSONEncoder().encode(corrupt), as: UTF8.self)
        var wrong = days.values.first!
        wrong.sums[64] = 78
        let mismatched = String(decoding: try JSONEncoder().encode(wrong), as: UTF8.self)
        let invalid = [
            "PRAGMA application_id=123", "PRAGMA user_version=999",
            "DROP TABLE days", "ALTER TABLE events RENAME COLUMN seq TO other",
            "DROP TABLE days; CREATE TABLE days(day INTEGER, stats BLOB NOT NULL)",
            "ALTER TABLE takes RENAME COLUMN title TO other",
            "UPDATE days SET day=9223372036854775807",
            "UPDATE days SET stats=CAST('\(json)' AS BLOB)",
            "UPDATE days SET stats=CAST('\(mismatched)' AS BLOB)",
            "UPDATE events SET data1=4294967360", "UPDATE events SET data2=-1",
            "UPDATE events SET status=255", "UPDATE events SET time=1e999",
            "UPDATE takes SET duration=1e99", "UPDATE takes SET notes=-1",
            "UPDATE takes SET created='abc'"
        ]
        for (i, mutation) in invalid.enumerated() {
            let bad = folder.appendingPathComponent("损坏-\(i).keytrace")
            try fm.copyItem(at: copy, to: bad)
            try withSQLite(bad) { sql in sql(mutation) }
            let before = try Data(contentsOf: bad)
            reject(mutation) { _ = try Ledger(file: bad, create: false) }
            reject(mutation) { try Ledger.snapshot(from: bad, to: missing, legacy: true) }
            try check(!fm.fileExists(atPath: missing.path) && Data(contentsOf: bad) == before)
        }
        print("PASS Ledger files · WAL snapshot, isolation, portable copy, exclusive creation, invalid files and \(invalid.count) corruptions")
    }

    static func withSQLite(_ file: URL, _ body: ((String) -> Void) throws -> Void) throws {
        var db: OpaquePointer?
        precondition(sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK)
        defer { sqlite3_close(db) }
        try body { sql in
            precondition(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, String(cString: sqlite3_errmsg(db)))
        }
    }

    static func reject(_ label: String = "", line: UInt = #line, _ operation: () throws -> Void) {
        do {
            try operation()
            preconditionFailure("Unexpected success at line \(line) \(label)")
        } catch {}
    }

    static func check(_ test: @autoclosure () throws -> Bool, line: UInt = #line) throws {
        let passed = try test()
        precondition(passed, "Ledger file test failed at line \(line)")
    }
}
