import Foundation
import SQLite3
import AVFoundation
import AudioToolbox

@main
enum SampleArchive {
    static let fm = FileManager.default
    static let calendar = Calendar(identifier: .gregorian)
    static let pieces = SampleMusic.album
    static let offsets = [0, 1, 2, 3, 5, 6, 8]

    static func check(_ ok: Bool, _ message: String) throws {
        if !ok { throw ArchiveError(message) }
    }

    static func main() {
        do {
            let args = CommandLine.arguments
            let folder = URL(fileURLWithPath: args[2], isDirectory: true)
            let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try fm.createDirectory(at: temp, withIntermediateDirectories: false)
            defer { try? fm.removeItem(at: temp) }
            let generated = temp.appendingPathComponent("Generated")
            let copy = temp.appendingPathComponent("Copy")
            if args[1] == "--output" {
                try check(!fm.fileExists(atPath: folder.path), "Choose a new folder. Existing folders are never replaced.")
                try generate(generated)
                try fm.copyItem(at: generated, to: copy)
            } else {
                try fm.copyItem(at: folder, to: copy)
            }
            try verify(copy)
            if args[1] == "--output" {
                try fm.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: generated, to: folder)
            }
            print("PASS \(folder.path)")
        } catch {
            print("FAIL \(error.localizedDescription)")
            exit(1)
        }
    }

    // Fixed seed. Build individual attacks, including the arrangements in their session totals.
    static func practice(ending today: Date) -> [Date: DayStats] {
        var seed: UInt64 = 10740
        func random(_ n: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int(seed >> 32) % n
        }
        var days = [Date: DayStats]()
        for age in 0..<365 {
            if age == 4 || (age >= 7 && random(10) < (age > 245 ? 5 : 3) && !offsets.contains(age)) { continue }
            let date = calendar.date(byAdding: .day, value: -age, to: today)!
            var stats = DayStats()
            func play(_ key: Int, _ velocity: Int) {
                stats.counts[key] += 1
                stats.sums[key] += velocity
                stats.histogram[velocity] += 1
            }
            let minutes = age < 7 ? [37,58,21,67,0,44,13][age] : 7 + random(age > 200 ? 43 : 72)
            stats.seconds = Double(minutes * 60 + random(60))
            let dynamics = random(27) - 13
            let register = 50 + random(23)
            let attacks = Int(stats.seconds * Double(10 + random(16)) / 10)
            for _ in 0..<attacks {
                var key = register + random(30) - random(30)
                if random(40) == 0 { key = 21 + random(88) }
                if [1,3,6,8,10].contains(key % 12) && random(5) < 3 { key -= 1 }
                let v = 5 + random(42) + random(43) + random(25) + dynamics + (key - 55) / 4
                play(key, max(1, min(127, v)))
            }
            if let index = offsets.firstIndex(of: age) {
                let song = pieces[index]
                for e in song.events where e.isOn { play(e.data1, e.data2) }
                stats.seconds += song.time
            }
            days[date] = stats
        }
        return days
    }

    // Bulk insert synthetic daily totals instead of running a million live input transactions.
    static func writeDays(_ days: [Date: DayStats], to file: URL) throws {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        try check(sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, "Open statistics")
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        try check(sqlite3_exec(db, "BEGIN", nil, nil, nil) == SQLITE_OK, "Begin statistics")
        let sql = "INSERT INTO days(day, stats) VALUES (?, ?)"
        try check(sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, "Prepare statistics")
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        for (day, totals) in days.sorted(by: { $0.key < $1.key }) {
            let c = calendar.dateComponents([.year, .month, .day], from: day)
            let number = c.year! * 10000 + c.month! * 100 + c.day!
            let data = try encoder.encode(totals)
            try check(sqlite3_bind_int(stmt, 1, Int32(number)) == SQLITE_OK, "Bind day")
            try data.withUnsafeBytes { bytes in
                try check(sqlite3_bind_blob(stmt, 2, bytes.baseAddress, Int32(bytes.count), nil) == SQLITE_OK,
                          "Bind statistics")
                try check(sqlite3_step(stmt) == SQLITE_DONE, "Write statistics")
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
            }
        }
        try check(sqlite3_exec(db, "COMMIT", nil, nil, nil) == SQLITE_OK, "Commit statistics")
    }

    static func generate(_ folder: URL) throws {
        let archive = try PracticeArchive.create(at: folder)
        let ledger = archive.ledger
        let now = Date()
        let today = calendar.startOfDay(for: now)
        try writeDays(practice(ending: today), to: archive.file)
        for (i, song) in pieces.enumerated() {
            let day = calendar.date(byAdding: .day, value: -offsets[i], to: today)!
            let created = i == 0 ? now : calendar.date(byAdding: .hour, value: 15 + i, to: day)!
            try ledger.begin(id: song.id, title: song.title, created: created)
            try ledger.append(song.events, to: song.id)
            let config = TempoConfig(subdivision: song.subdivision, reference: song.reference)
            try ledger.saveTempo(id: song.id, record: .init(config: config, points: song.tempo))
            if song.renderAudio {
                try Bounce.render(events: song.events, duration: song.time, to: archive.audio(song.id)) { _ in true }
            }
            try ledger.finish(id: song.id, duration: song.time + (song.renderAudio ? 1.5 : 0), hasAudio: song.renderAudio)
        }
        for take in try ledger.takes() { try archive.materializeMIDI(take) }
    }

    static func checkMIDI(_ data: Data, _ duration: Double) throws {
        var sequence: MusicSequence?
        try check(NewMusicSequence(&sequence) == noErr, "New music sequence")
        guard let seq = sequence else { throw ArchiveError("No music sequence") }
        defer { DisposeMusicSequence(seq) }
        try check(MusicSequenceFileLoadData(seq, data as CFData, .midiType, []) == noErr, "Decode MIDI")
        var track: MusicTrack?
        try check(MusicSequenceGetIndTrack(seq, 0, &track) == noErr, "MIDI track")
        var length = 0.0, seconds = 0.0, size = UInt32(MemoryLayout<Double>.size)
        try check(MusicTrackGetProperty(track!, kSequenceTrackProperty_TrackLength, &length, &size) == noErr,
                  "MIDI track length")
        try check(MusicSequenceGetSecondsForBeats(seq, length, &seconds) == noErr && abs(seconds-duration) < 0.001,
                  "MIDI duration")
    }

    static func checkAudio(_ url: URL, _ duration: Double) throws {
        let audio = try AVAudioFile(forReading: url)
        let format = audio.processingFormat
        try check(abs(Double(audio.length) / format.sampleRate - duration) < 0.06 && format.channelCount == 2,
                  "Stereo duration")
        guard let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192) else { throw ArchiveError("PCM") }
        var peak: Float = 0
        while audio.framePosition < audio.length {
            let remaining = audio.length - audio.framePosition
            let count = AVAudioFrameCount(min(remaining, Int64(pcm.frameCapacity)))
            try audio.read(into: pcm, frameCount: count)
            try check(pcm.frameLength > 0, "Short audio read")
            if let channel = pcm.floatChannelData?[0] {
                for i in 0..<Int(pcm.frameLength) { peak = max(peak, abs(channel[i])) }
            }
        }
        try check(peak > 0.01, "Empty recording")
        print("  Stereo AAC peak \(peak)")
    }

    static func verify(_ folder: URL) throws {
        // Capture file names before opening. PracticeArchive automatically repairs a missing MIDI.
        let media = folder.appendingPathComponent(PracticeArchive.recordingsName)
        let expected = pieces.map { $0.id + ".mid" } + pieces.filter(\.renderAudio).map { $0.id + ".m4a" }
        try check(try Set(fm.contentsOfDirectory(atPath: media.path)) == Set(expected), "Recording files")
        let file = folder.appendingPathComponent(Ledger.filename)
        let takes = try PracticeArchive.open(file).ledger.takes()
        let archive = try PracticeArchive.open(folder)
        try check(try archive.ledger.takes() == takes && takes.count == pieces.count, "Reopen recording list")
        let days = try archive.ledger.allDays()
        guard let today = days.keys.max() else { throw ArchiveError("Missing practice days") }
        try check(days == practice(ending: today), "Daily key counts, velocity totals and durations")
        var total = DayStats()
        for day in days.values { total.merge(day) }
        try check(total.pitches == 88, "Keyboard range")
        print("\(days.count) days · \(total.total) attacks · \(total.pitches) keys")
        for (i, song) in pieces.enumerated() {
            let take = takes[i]
            let events = try archive.ledger.events(for: take.id)
            let record = try archive.ledger.tempo(for: take.id)
            try check(take.id == song.id && take.title == song.title && take.hasAudio == song.renderAudio, "Metadata")
            try check(take.duration == song.time + (song.renderAudio ? 1.5 : 0) && take.duration >= 20, "Duration")
            let config = TempoConfig(subdivision: song.subdivision, reference: song.reference)
            try check(events == song.events && record == TempoRecord(config: config, points: song.tempo),
                      "MIDI events and tempo")
            var pressed = Set<Int>()
            var pedals = Set<Int>()
            for event in events {
                if event.isOn {
                    try check((21...108).contains(event.data1), "Pitch outside piano range")
                    try check(pressed.insert(event.keyID).inserted, "Repeated attack \(event)")
                }
                if event.isOff { try check(pressed.remove(event.keyID) != nil, "Unexpected release \(event)") }
                if event.pedal && event.data2 >= 64 { pedals.insert(event.data1) }
                if event.pedal && event.data2 < 64 { pedals.remove(event.data1) }
            }
            try check(pressed.isEmpty && pedals.isEmpty, "Stuck notes or pedals")
            let roll = RollSequence.build(events, duration: take.duration)
            try check(take.noteCount == events.filter(\.isOn).count && roll.count == take.noteCount, "Piano roll")
            let data = try Data(contentsOf: archive.midi(take.id))
            try check(try data == archive.midiData(take), "MIDI byte comparison")
            try checkMIDI(data, take.duration)
            print("\(take.title) · \(take.noteCount) notes · \(Format.clock(take.duration, tenths: true))")
            if take.hasAudio { try checkAudio(archive.audio(take.id), take.duration) }
        }
    }
}
