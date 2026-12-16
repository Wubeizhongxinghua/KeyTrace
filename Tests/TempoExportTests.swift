import Foundation
import AudioToolbox

@main enum TempoExportTests {
    // AudioToolbox decodes note pairs into a start and a duration, both in beats.
    // Convert both endpoints independently since the speed can change mid-note.
    static func check(_ file: Data, events: [PianoEvent], tempo: [TempoPoint], end: Double) {
        var sequence: MusicSequence?
        precondition(NewMusicSequence(&sequence) == noErr)
        let seq = sequence!
        defer { DisposeMusicSequence(seq) }
        precondition(MusicSequenceFileLoadData(seq, file as CFData, .midiType, []) == noErr)
        var tempoTrack: MusicTrack?, track: MusicTrack?
        precondition(MusicSequenceGetTempoTrack(seq, &tempoTrack) == noErr)
        precondition(MusicSequenceGetIndTrack(seq, 0, &track) == noErr)

        func seconds(_ beat: Double) -> Double {
            var time = 0.0
            precondition(MusicSequenceGetSecondsForBeats(seq, beat, &time) == noErr)
            return time
        }
        func near(_ time: Double, _ expected: Double) {
            precondition(abs(time - expected) < 0.00051, "read \(time)s, expected \(expected)s")
        }
        var length = 0.0, size = UInt32(MemoryLayout<Double>.size)
        precondition(MusicTrackGetProperty(track!, kSequenceTrackProperty_TrackLength, &length, &size) == noErr)
        near(seconds(length), end)

        var points = [TempoPoint](), heard = [PianoEvent]()
        for source in [tempoTrack!, track!] {
            var iterator: MusicEventIterator?
            precondition(NewMusicEventIterator(source, &iterator) == noErr)
            let it = iterator!
            defer { DisposeMusicEventIterator(it) }
            var hasEvent = DarwinBoolean(false)
            while true {
                precondition(MusicEventIteratorHasCurrentEvent(it, &hasEvent) == noErr)
                guard hasEvent.boolValue else { break }
                var beat = 0.0, type: MusicEventType = 0, payload: UnsafeRawPointer?
                precondition(MusicEventIteratorGetEventInfo(it, &beat, &type, &payload, &size) == noErr)
                switch type {
                case kMusicEventType_ExtendedTempo:
                    let p = payload!.loadUnaligned(as: ExtendedTempoEvent.self)
                    points.append(.init(time: seconds(beat), bpm: p.bpm))
                case kMusicEventType_MIDINoteMessage:
                    let n = payload!.loadUnaligned(as: MIDINoteMessage.self)
                    heard.append(.init(time: seconds(beat), status: 144 + Int(n.channel),
                                       data1: Int(n.note), data2: Int(n.velocity)))
                    heard.append(.init(time: seconds(beat + Double(n.duration)), status: 128 + Int(n.channel),
                                       data1: Int(n.note), data2: Int(n.releaseVelocity)))
                case kMusicEventType_MIDIChannelMessage:
                    let c = payload!.loadUnaligned(as: MIDIChannelMessage.self)
                    heard.append(.init(time: seconds(beat), status: Int(c.status),
                                       data1: Int(c.data1), data2: Int(c.data2)))
                default: break
                }
                precondition(MusicEventIteratorNextEvent(it) == noErr)
            }
        }
        precondition(points.count == tempo.count, "got \(points.count) tempo changes, expected \(tempo.count)")
        for (actual, expected) in zip(points, tempo) {
            near(actual.time, expected.time)
            precondition(abs(actual.bpm - expected.bpm) < 0.0005)
        }
        precondition(heard.count == events.count, "got \(heard.count) events, expected \(events.count)")
        for (actual, expected) in zip(heard.sorted { $0.time < $1.time }, events) {
            near(actual.time, expected.time)
            if let i = tempo.firstIndex(where: { $0.time == expected.time }) {
                precondition(actual.time == points[i].time, "coincident note or CC shifted off its tempo change")
            }
            precondition(actual.status == expected.status && actual.data1 == expected.data1 &&
                         actual.data2 == expected.data2, "\(actual) differs from \(expected)")
        }
    }

    static func main() throws {
        let notes = [PianoEvent(time: 0, status: 144, data1: 60, data2: 70),
                     PianoEvent(time: 1, status: 128, data1: 60, data2: 32)]
        let legacy = try MIDIFile.encode(notes, duration: 2)
        // Exact type-0 bytes produced by the original 60 BPM / 1000 PPQ writer.
        precondition(legacy == Data([
            77,84,104,100,0,0,0,6,0,0,0,1,3,232,77,84,114,107,0,0,0,21,
            0,255,81,3,15,66,64,0,144,60,70,135,104,128,60,32,135,104,255,47,0
        ]))
        check(legacy, events: notes, tempo: [.init(time: 0, bpm: 60)], end: 2)
        let reference = try MIDIFile.encode(notes, duration: 2, reference: 93)
        check(reference, events: notes, tempo: [.init(time: 0, bpm: 93)], end: 2)
        // On a 30 → 240 BPM jump the first tick error can span several faster ticks.
        let jump = [TempoPoint(time: 0, bpm: 30), TempoPoint(time: 1.0004, bpm: 240)]
        let simultaneous = notes.map { PianoEvent(time: $0.time + 1.0004, status: $0.status, data1: $0.data1, data2: $0.data2) }
        check(try MIDIFile.encode(simultaneous, duration: 3, tempo: jump), events: simultaneous, tempo: jump, end: 3)

        let events: [PianoEvent] = [
            .init(time: 0.0012, status: 176, data1: 64, data2: 31),
            .init(time: 0.2345, status: 146, data1: 68, data2: 112),
            .init(time: 0.7512, status: 176, data1: 64, data2: 99),
            .init(time: 1.2571, status: 178, data1: 66, data2: 80),
            .init(time: 1.2580, status: 176, data1: 64, data2: 0),
            .init(time: 2.9004, status: 191, data1: 67, data2: 1),
            .init(time: 3.6656, status: 130, data1: 68, data2: 33),
            .init(time: 3.7231, status: 145, data1: 48, data2: 45)
        ]
        let tempo: [TempoPoint] = [.init(time: 0.731, bpm: 101.3), .init(time: 1.2571, bpm: 30),
                                    .init(time: 2.9001, bpm: 240), .init(time: 3.88, bpm: 91.234)]
        let file = try MIDIFile.encode(events, duration: 4.2283, tempo: tempo, reference: 82)
        let releases: [PianoEvent] = [.init(time: 4.2283, status: 129, data1: 48, data2: 0),
                                      .init(time: 4.2283, status: 178, data1: 66, data2: 0),
                                      .init(time: 4.2283, status: 191, data1: 67, data2: 0)]
        check(file, events: events + releases, tempo: [.init(time: 0, bpm: 101.3)] + tempo.dropFirst(), end: 4.2283)

        let dense = (0..<1000).map { TempoPoint(time: Double($0) * 0.001, bpm: 93) }
        let repeated = try MIDIFile.encode(notes, duration: 2, tempo: dense)
        precondition(repeated == reference)
        let changes = (0..<1001).map { TempoPoint(time: Double($0) * 3.12346, bpm: $0 % 2 == 0 ? 31.7 : 233.51) }
        let late = notes.map { PianoEvent(time: $0.time + 3124, status: $0.status, data1: $0.data1, data2: $0.data2) }
        check(try MIDIFile.encode(late, duration: 3126, tempo: changes), events: late, tempo: changes, end: 3126)

        func reject(_ points: [TempoPoint], reference: Int = 0, end: Double = 2, input: [PianoEvent]? = nil) {
            do {
                _ = try MIDIFile.encode(input ?? notes, duration: end, tempo: points, reference: reference)
                preconditionFailure("accepted invalid map \(points)")
            } catch MediaError.invalid {} catch { preconditionFailure("\(error)") }
        }
        for bad in [29.99, 240.01, Double.infinity, .nan] { reject([.init(time: 0, bpm: bad)]) }
        for bad in [-1.0, 2.1, Double.infinity, .nan] { reject([.init(time: bad, bpm: 90)]) }
        reject([.init(time: 1, bpm: 90), .init(time: 0.5, bpm: 93)])
        reject([], reference: Int.max)
        reject([], end: .nan)
        reject([], end: 1e7)
        reject([], input: Array(notes.reversed()))
        reject([], input: [.init(time: .nan, status: 144, data1: 60, data2: 70)])
        reject([], input: [.init(time: 0, status: 176, data1: 67, data2: 128)])
        print("PASS MIDI tempo map (1001 points), note and pedal timing, raw CC64/66/67, tails, legacy, reference, malformed input")
    }
}
