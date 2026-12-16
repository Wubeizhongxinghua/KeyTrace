import Foundation

@main
enum ArchiveTests {
    static let files = FileManager.default

    static func expectFailure(_ action: () throws -> Void, line: UInt = #line) {
        do { try action() }
        catch { return }
        preconditionFailure("Unexpectedly accepted archive operation", line: line)
    }

    static func checkArchive(_ session: Session, in directory: URL) -> URL {
        guard session.ready, let file = session.archiveFile else {
            preconditionFailure(session.issue ?? "Missing archive file")
        }
        let path = directory.resolvingSymlinksInPath().path
        precondition(session.directory.resolvingSymlinksInPath().path == path)
        precondition(file.deletingLastPathComponent().resolvingSymlinksInPath().path == path)
        precondition(file.pathExtension == "keytrace" && files.fileExists(atPath: file.path))
        var folder: ObjCBool = false
        let recordings = directory.appendingPathComponent("录音")
        precondition(files.fileExists(atPath: recordings.path, isDirectory: &folder) && folder.boolValue)
        return file
    }

    static func midi(_ directory: URL, _ take: Take) -> URL {
        directory.appendingPathComponent("录音").appendingPathComponent(take.id + ".mid")
    }

    static func checkBytes(_ file: URL, _ expected: Data) throws {
        let bytes = try Data(contentsOf: file)
        precondition(bytes == expected, "Unexpected contents of \(file.lastPathComponent)")
    }

    static func record(_ session: Session, key: Int, during: () -> Void = {}) throws -> Take {
        precondition(!session.micEnabled)
        session.startRecording()
        guard let id = session.recordingID else { preconditionFailure("Recording did not start") }
        let t = session.recordStart
        session.receive(.init(time: t, status: 0x90, data1: key, data2: 93))
        during()
        precondition(session.recordingID == id)
        session.receive(.init(time: t + 0.5, status: 0x80, data1: key, data2: 0))
        session.stopRecording()
        session.refresh()
        guard let take = session.review else { preconditionFailure("Recording lost") }
        precondition(take.id == id && take.noteCount == 1 && session.takes == [take])
        let stats = session.days.values.reduce(into: DayStats()) { $0.merge($1) }
        precondition(stats.total == 1 && stats.counts[key] == 1 && stats.sums[key] == 93)
        let events = session.transport.events
        precondition(events.count == 2 && events[0].data1 == key && events[1].isOff)
        try checkBytes(midi(session.directory, take), MIDIFile.encode(events, duration: take.duration))
        return take
    }

    static func main() throws {
        let root = files.temporaryDirectory.appendingPathComponent("KeyTrace-ArchiveTests-\(UUID())", isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        let a = root.appendingPathComponent("练习 A", isDirectory: true)
        let b = root.appendingPathComponent("练习 B", isDirectory: true)
        let copy = root.appendingPathComponent("副本", isDirectory: true)
        let moved = root.appendingPathComponent("移到这里", isDirectory: true)
        let audio = Data("mock M4A".utf8)
        var original: Take
        let days: [Date: DayStats]
        let midiBytes: Data

        do {
            let session = Session(directory: a, isolated: true)
            defer { session.shutdown() }
            let aFile = checkArchive(session, in: a)
            precondition(session.days.isEmpty && session.takes.isEmpty)
            original = try record(session, key: 60)
            days = session.days
            midiBytes = try Data(contentsOf: midi(a, original))
            let audioFile = session.audioURL(original.id)
            // Resolve the existing parent. The .m4a isn't created until microphone capture.
            let folder = midi(a,original).deletingLastPathComponent().resolvingSymlinksInPath()
            precondition(audioFile.deletingLastPathComponent().resolvingSymlinksInPath().path == folder.path)
            precondition(audioFile.lastPathComponent == original.id + ".m4a")

            let bad = root.appendingPathComponent("损坏.keytrace")
            let invalid = Data("invalid database".utf8)
            try invalid.write(to: bad)
            expectFailure { try session.openArchive(bad) }
            try checkBytes(bad, invalid)
            precondition(session.archiveFile == aFile && session.takes == [original] && session.days == days)
            precondition(session.review == original && session.transport.events.count == 2)

            let duplicate=a.appendingPathComponent("同目录副本.keytrace")
            try files.copyItem(at:aFile,to:duplicate)
            expectFailure { try session.openArchive(duplicate) }
            expectFailure { try session.openArchive(a) }
            session.delete(original)
            precondition(session.takes == [original] && session.issue != nil)
            try checkBytes(midi(a,original),midiBytes)
            try files.moveItem(at:duplicate,to:root.appendingPathComponent("另一个文件.keytrace"))

            try session.newArchive(at: b)
            let bFile = checkArchive(session, in: b)
            session.refresh()
            precondition(session.live && session.transport.events.isEmpty)
            precondition(session.takes.isEmpty && session.days.isEmpty)
            let second = try record(session, key: 72) {
                expectFailure { try session.openArchive(aFile) }
                expectFailure { try session.newArchive(at: copy) }
                expectFailure { try session.saveArchiveAs(at: copy) }
                precondition(session.archiveFile == bFile && !files.fileExists(atPath: copy.path))
            }
            let bDays = session.days
            expectFailure { try session.newArchive(at: a) }
            expectFailure { try session.saveArchiveAs(at: a) }
            precondition(session.archiveFile == bFile && session.takes == [second] && session.days == bDays)

            // Model a microphone recording without requesting access or starting playback.
            try audio.write(to: audioFile)
            try Ledger(directory: a).finish(id: original.id, duration: original.duration, hasAudio: true)
            original.hasAudio = true
            try session.openArchive(aFile)
            precondition(session.days == days && session.takes == [original])
            try session.saveArchiveAs(at: copy)
            _ = checkArchive(session, in: copy)
            precondition(session.days == days && session.takes == [original])
            try checkBytes(midi(copy, original), midiBytes)
            try checkBytes(session.audioURL(original.id), audio)
            session.rename(original, title: "副本独有")
            try session.openArchive(b)
            precondition(session.days == bDays && session.takes == [second])
            session.open(second)
            precondition(session.transport.events.map(\.data1) == [72, 72])
            try session.openArchive(a)
            precondition(session.days == days && session.takes == [original])
        }

        // Reopen the moved copy with only the database and M4A, then remove its take.
        try files.moveItem(at: copy, to: moved)
        try files.moveItem(at: midi(moved, original), to: root.appendingPathComponent("移出的录音.mid"))
        do {
            let session = Session(directory: moved, isolated: true)
            defer { session.shutdown() }
            _ = checkArchive(session, in: moved)
            var renamed = original
            renamed.title = "副本独有"
            precondition(session.days == days && session.takes == [renamed])
            let audioFile = session.audioURL(renamed.id)
            try checkBytes(audioFile, audio)
            try checkBytes(midi(moved, renamed), midiBytes)
            session.delete(renamed)
            precondition(session.takes.isEmpty && session.days == days)
            precondition(!files.fileExists(atPath: midi(moved, renamed).path))
            precondition(!files.fileExists(atPath: audioFile.path))
            try session.openArchive(a)
            precondition(session.days == days && session.takes == [original])
            try checkBytes(midi(a, original), midiBytes)
            try checkBytes(session.audioURL(original.id), audio)
            try session.openArchive(moved)
            precondition(session.days == days && session.takes.isEmpty)
        }
        print("PASS Archive · new, open, switch, reject invalid/overwrite/recording, copy, move, restart, MIDI recovery, deletion")
    }
}
