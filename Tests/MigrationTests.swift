import Foundation
import SQLite3

@main struct MigrationTests {
    static func main() throws {
        let fm=FileManager.default
        let root=fm.temporaryDirectory.appendingPathComponent("KT-upgrade-"+UUID().uuidString,isDirectory:true)
        defer { try? fm.removeItem(at:root) }
        let old=root.appendingPathComponent("old",isDirectory:true)
        let target=root.appendingPathComponent("练习",isDirectory:true)
        let db=old.appendingPathComponent("KeyTrace.sqlite3")
        let id=UUID().uuidString
        let sample=Data("microphone-audio".utf8)
        let e=PianoEvent(time:0,status:144,data1:60,data2:57)
        let date=Date(timeIntervalSince1970:1700020000)
        try fm.createDirectory(at:old,withIntermediateDirectories:true)
        do {
            let v1=try Ledger(file:db,create:true)
            _=try v1.ingest(e,at:date,idle:30)
            try v1.begin(id:id,title:"保留录音",created:date)
            try v1.append([e],to:id)
            try v1.finish(id:id,duration:1.5,hasAudio:true)
        }
        try sample.write(to:old.appendingPathComponent(id+".m4a"))
        var v1:OpaquePointer?
        precondition(sqlite3_open(db.path,&v1)==SQLITE_OK)
        defer { sqlite3_close(v1) }
        let sql="PRAGMA journal_mode=WAL; PRAGMA application_id=0; PRAGMA user_version=0; UPDATE takes SET title='刚刚录好';"
        precondition(sqlite3_exec(v1,sql,nil,nil,nil)==SQLITE_OK)
        let session=try PracticeArchive.startup(remembered:nil,initial:target,legacy:old)
        let fetched=try session.ledger.takes(), days=try session.ledger.allDays()
        precondition(fetched.count==1 && fetched[0].title=="刚刚录好")
        precondition(days.count==1 && days.values.first?.total==1)
        let track=try Data(contentsOf:session.audio(id))
        let midi=try Data(contentsOf:session.midi(id))
        precondition(track==sample && midi.starts(with:"MThd".utf8))
        _=try session.ledger.ingest(e,at:date.addingTimeInterval(3),idle:30)
        let reopened=try PracticeArchive.startup(remembered:session.file,initial:target,legacy:old)
        let fresh=try reopened.ledger.allDays()
        precondition(fresh.values.first?.total==2)
        let original=try Data(contentsOf:old.appendingPathComponent(id+".m4a"))
        precondition(original==sample && fm.fileExists(atPath:db.path))
        let missing=root.appendingPathComponent("unknown.keytrace")
        do {
            _=try PracticeArchive.startup(remembered:missing,initial:target,legacy:old)
            preconditionFailure("Unexpected fallback for a missing archive")
        } catch {}
        precondition(!fm.fileExists(atPath:missing.path))
        let moved=root.appendingPathComponent("改名后",isDirectory:true)
        try fm.moveItem(at:target,to:moved)
        precondition(!session.available)
        let renamedFile=moved.appendingPathComponent("新名字.keytrace")
        try fm.moveItem(at:moved.appendingPathComponent(Ledger.filename),to:renamedFile)
        let renamed=try PracticeArchive.open(moved)
        let last=try renamed.ledger.allDays()
        precondition(renamed.file.resolvingSymlinksInPath().path==renamedFile.resolvingSymlinksInPath().path && last==fresh)
        let orphan=UUID().uuidString
        try renamed.ledger.begin(id:orphan,title:"意外中断",created:date)
        try Bounce.render(events:[e],duration:0.5,to:renamed.audio(orphan)) { _ in true }
        let restored=try PracticeArchive.open(renamedFile)
        let recovered=try restored.ledger.takes().first { $0.id == orphan }
        precondition(recovered?.hasAudio==true && (recovered?.duration ?? 0)>1.5)
        print("PASS recover audio after interrupted save, archive isolation")
        print("PASS startup · WAL migration, MIDI + audio, reopen, no missing-file fallback, moved/renamed file")
    }
}
