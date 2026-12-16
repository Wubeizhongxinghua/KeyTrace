import Foundation
import AudioToolbox
import SQLite3

@main enum StudioTests {
    static let original = TempoConfig(subdivision: 4, reference: 100)
    static let adjusted = TempoConfig(subdivision: 2, reference: 0)

    // Decode the actual sibling .mid independently of the app's encoder.
    static func inspect(_ file: Data, bpm: Double, events: [PianoEvent]) {
        var sequence: MusicSequence?
        precondition(NewMusicSequence(&sequence) == noErr)
        let seq = sequence!
        defer { DisposeMusicSequence(seq) }
        precondition(MusicSequenceFileLoadData(seq, file as CFData, .midiType, []) == noErr)
        func seconds(_ beat: Double) -> Double {
            var s = 0.0
            precondition(MusicSequenceGetSecondsForBeats(seq, beat, &s) == noErr)
            return s
        }
        precondition(abs(60 / seconds(1) - bpm) < 0.001)
        var track: MusicTrack?, iterator: MusicEventIterator?
        precondition(MusicSequenceGetIndTrack(seq, 0, &track) == noErr)
        precondition(NewMusicEventIterator(track!, &iterator) == noErr)
        let it = iterator!
        defer { DisposeMusicEventIterator(it) }
        var notes = [PianoEvent](), pedals = [PianoEvent]()
        var has = DarwinBoolean(false)
        while true {
            precondition(MusicEventIteratorHasCurrentEvent(it, &has) == noErr)
            guard has.boolValue else { break }
            var beat = 0.0, type: MusicEventType = 0, data: UnsafeRawPointer?, size: UInt32 = 0
            precondition(MusicEventIteratorGetEventInfo(it, &beat, &type, &data, &size) == noErr)
            if type == kMusicEventType_MIDINoteMessage {
                let note = data!.loadUnaligned(as: MIDINoteMessage.self)
                notes.append(.init(time: seconds(beat), status: 144 + Int(note.channel),
                                   data1: Int(note.note), data2: Int(note.velocity)))
                precondition(abs(seconds(beat + Double(note.duration)) - seconds(beat) - 0.1) < 0.001)
            } else if type == kMusicEventType_MIDIChannelMessage {
                let cc = data!.loadUnaligned(as: MIDIChannelMessage.self)
                pedals.append(.init(time: seconds(beat), status: Int(cc.status),
                                    data1: Int(cc.data1), data2: Int(cc.data2)))
            }
            precondition(MusicEventIteratorNextEvent(it) == noErr)
        }
        func match(_ actual: [PianoEvent], _ expected: [PianoEvent]) {
            precondition(actual.count == expected.count)
            for (a, e) in zip(actual, expected) {
                precondition(a.status == e.status && a.data1 == e.data1 && a.data2 == e.data2 &&
                             abs(a.time - e.time) < 0.00051, "\(a) differs from \(e)")
            }
        }
        match(notes, events.filter(\.isOn))
        match(pedals, events.filter(\.pedal))
    }

    static func verify(_ session: Session, _ take: Take, _ events: [PianoEvent],
                       _ config: TempoConfig, _ bpm: Double) throws -> Data {
        precondition(session.review == take && session.issue == nil && session.reviewTempo == config)
        precondition(session.transport.events == events)
        let starts = events.filter(\.isOn)
        let roll = session.transport.notes
        precondition(starts.count == 36 && roll.map(\.pitch) == starts.map(\.data1))
        precondition(roll.map(\.velocity) == starts.map(\.data2))
        let track = session.playbackTrack
        precondition(abs((track.bpm(at: 1.8) ?? 0) - bpm) < 0.001)
        precondition(track.lanes.map { $0.value(at: 0) } == [31, 0, 0])
        precondition(track.lanes.map { $0.value(at: 0.8) } == [97, 80, 109])
        precondition(track.lanes.map { $0.value(at: take.duration) } == [0, 0, 0])
        let stored = try Ledger(directory: session.directory).tempo(for: take.id)
        precondition(stored == TempoRecord(config: config, points: track.tempo))
        let url = session.directory.appendingPathComponent("录音/\(take.id).mid")
        let bytes = try Data(contentsOf: url)
        inspect(bytes, bpm: bpm, events: events)
        return bytes
    }

    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("KeyTrace-Studio-\(UUID())", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("录音")
        let copy = root.appendingPathComponent("副本")
        let take: Take, events: [PianoEvent], updated: Data
        do {
            let s = Session(directory: source, isolated: true)
            defer { s.shutdown() }
            precondition(s.ready && !s.micEnabled)
            s.receive(.init(time: Timebase.now, status: 176, data1: 64, data2: 31))
            let prior=Timebase.now-1
            for i in 0...4 {
                s.receive(.init(time:prior+0.15*Double(i),status:144,data1:52,data2:56+i),physical:false)
                s.receive(.init(time:prior+0.15*Double(i)+0.1,status:128,data1:52,data2:0),physical:false)
            }
            let live=s.liveTrack
            s.setTempo(original)
            precondition(s.liveTrack.strikes==live.strikes && s.liveTrack.lanes[0].changes==live.lanes[0].changes)
            precondition(abs((s.liveTrack.tempo.last?.bpm ?? 0)-100)<0.01)
            s.startRecording()
            precondition(s.recording)
            var input = [PianoEvent(time: 0, status: 176, data1: 64, data2: 31)]
            func emit(_ offset: Double, _ status: Int, _ key: Int, _ value: Int) {
                var event = PianoEvent(time: s.recordStart + offset, status: status, data1: key, data2: value)
                s.receive(event)
                event.time -= s.recordStart
                input.append(event)
            }
            for i in 0..<18 {
                let t = Double(i) * 0.15, low = 48 + i % 8
                emit(t, 144, low, 1 + i * 3)
                emit(t + 0.008, 146, low + 19, 127 - i * 2)
                switch i {
                case 1: emit(t + 0.02, 176, 64, 97)
                case 2: emit(t + 0.02, 178, 66, 80)
                case 3: emit(t + 0.02, 178, 67, 109)
                case 8: emit(t + 0.02, 178, 66, 0)
                default: break
                }
                emit(t + 0.1, 144, low, 0)
                emit(t + 0.108, 130, low + 19, 45)
            }
            s.stopRecording()
            guard let saved = s.review else { preconditionFailure(s.issue ?? "Missing recording") }
            take = saved
            events = s.transport.events
            precondition(take.noteCount == 36 && Array(events.dropLast(2)) == input)
            let tail = events.suffix(2).sorted { $0.data1 < $1.data1 }
            precondition(tail == [.init(time: take.duration, status: 176, data1: 64, data2: 0),
                                  .init(time: take.duration, status: 178, data1: 67, data2: 0)])
            let first = try verify(s, take, events, original, 100)
            s.setTempo(adjusted)
            updated = try verify(s, take, events, adjusted, 200)
            precondition(first != updated)
            try s.saveArchiveAs(at: copy)
            s.open(take)
            let copied = try verify(s, take, events, adjusted, 200)
            precondition(copied == updated)
        }
        let restored = Session(directory: copy, isolated: true)
        defer { restored.shutdown() }
        precondition(restored.takes == [take])
        restored.open(take)
        let reopened = try verify(restored, take, events, adjusted, 200)
        precondition(reopened == updated)
        let exported=copy.appendingPathComponent("录音/\(take.id).mid")
        let custom=Data("external edit".utf8)
        try custom.write(to:exported,options:.atomic)
        restored.setTempo(original)
        let preserved=try Data(contentsOf:exported)
        precondition(preserved==custom && restored.issue != nil)
        let extra=root.appendingPathComponent("外部编辑")
        try restored.saveArchiveAs(at:extra)
        let duplicate=try Data(contentsOf:extra.appendingPathComponent("录音/\(take.id).mid"))
        precondition(duplicate==custom)
        // Damage only the derived track in the original temporary fixture.
        let database=source.appendingPathComponent(Ledger.filename)
        var db:OpaquePointer?
        precondition(sqlite3_open_v2(database.path,&db,SQLITE_OPEN_READWRITE,nil)==SQLITE_OK)
        precondition(sqlite3_exec(db,"UPDATE take_tempos SET track=x'FF00'",nil,nil,nil)==SQLITE_OK)
        sqlite3_close(db)
        try fm.removeItem(at:source.appendingPathComponent("录音/\(take.id).mid"))
        let backup=try PracticeArchive.open(source)
        let recovery=backup.performanceTempo(take,events:events)
        precondition(recovery.recovered && !recovery.record.points.isEmpty)
        let rebuilt=try Data(contentsOf:backup.midi(take.id))
        inspect(rebuilt,bpm:recovery.record.points[0].bpm,events:events)
        print("PASS corrupt tempo recovery and independent MIDI edits")
        print("PASS Studio recording · 36 pitches/velocities (1…127), zero-velocity releases, CC64/66/67, 100→200 BPM, MIDI, copy, restart")
    }
}
