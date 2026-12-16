import Foundation

@main
enum SessionTests {
    static func totals(_ session: Session) -> DayStats {
        session.refresh()
        return session.days.values.reduce(into: DayStats()) { $0.merge($1) }
    }

    static func main() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("KeyTrace-SessionTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        do {
            let session = Session(directory: directory, isolated: true)
            precondition(session.ready && session.live && session.issue == nil)
            precondition(session.days.isEmpty && session.takes.isEmpty && !session.micEnabled)

            // Keep timestamps within the input latency window. The two-second gap is idle.
            session.idle = 1
            let t = Timebase.now - 4
            session.receive(.init(time: t, status: 0x90, data1: 60, data2: 50))
            session.receive(.init(time: t + 0.5, status: 0x90, data1: 60, data2: 0))
            session.receive(.init(time: t + 1.5, status: 0x9F, data1: 72, data2: 79), physical: false)
            session.receive(.init(time: t + 1.6, status: 0x8F, data1: 72, data2: 0), physical: false)
            session.receive(.init(time: t + 2.5, status: 0x92, data1: 60, data2: 90))
            session.receive(.init(time: t + 2.75, status: 0x82, data1: 60, data2: 40))
            let stats = totals(session)
            precondition(stats.total == 2 && stats.counts[60] == 2 && stats.mean(at: 60) == 70)
            precondition(stats.histogram[50] == 1 && stats.histogram[90] == 1)
            precondition(abs(stats.seconds - 0.75) < 0.02)
            precondition(session.roll.notes.count == 3 && session.takes.isEmpty)
            session.shutdown()
        }

        do {
            let folder=directory.appendingPathComponent("CC")
            let s=Session(directory:folder,isolated:true)
            s.startRecording()
            let t=s.recordStart
            for channel in 0...1 {
                s.receive(.init(time:t,status:144+channel,data1:65,data2:45))
                s.receive(.init(time:t,status:176+channel,data1:64,data2:127))
            }
            s.receive(.init(time:t+0.2,status:176,data1:123,data2:0))
            precondition(s.roll.notes[0].end.isFinite && s.roll.notes[1].end.isInfinite)
            s.receive(.init(time:t+0.3,status:177,data1:120,data2:0))
            precondition(s.roll.notes[1].end.isFinite && s.sustaining)
            s.receive(.init(time:t+0.4,status:176,data1:121,data2:0))
            precondition(!s.sustaining && totals(s).total==2)
            s.stopRecording()
            precondition(s.review?.noteCount==2 && s.transport.events.count==8)
            s.shutdown()
        }
        let take: Take
        let events: [PianoEvent]
        let days: [Date: DayStats]
        do {
            let session = Session(directory: directory, isolated: true)
            precondition(totals(session).total == 2)
            session.receive(.init(time: Timebase.now, status: 0xB2, data1: 64, data2: 127))
            precondition(session.sustaining)
            session.startRecording()
            guard let id = session.recordingID else { preconditionFailure("Recording failed to start") }
            session.startRecording()
            precondition(session.recordingID == id && session.live)

            // Explicit offsets avoid sleeping or starting an audio device.
            let t = session.recordStart
            session.receive(.init(time: t + 0.125, status: 0x92, data1: 64, data2: 100))
            session.receive(.init(time: t + 0.25, status: 0x92, data1: 67, data2: 75))
            session.receive(.init(time: t + 0.75, status: 0x92, data1: 64, data2: 0))
            session.receive(.init(time: t + 1, status: 0x9F, data1: 72, data2: 79), physical: false)
            session.receive(.init(time: t + 1.5, status: 0x8F, data1: 72, data2: 0), physical: false)
            precondition(session.hitCount == 3 && session.recording)
            session.stopRecording()
            guard let saved = session.review else { preconditionFailure("No saved take") }
            take = saved
            precondition(take.id == id && take.noteCount == 3 && take.duration >= 1.5 && !take.hasAudio)
            precondition(!session.recording && session.takes == [take] && session.issue == nil)
            events = [
                .init(time: 0, status: 0xB2, data1: 64, data2: 127),
                .init(time: 0.125, status: 0x92, data1: 64, data2: 100),
                .init(time: 0.25, status: 0x92, data1: 67, data2: 75),
                .init(time: 0.75, status: 0x92, data1: 64, data2: 0),
                .init(time: 1, status: 0x9F, data1: 72, data2: 79),
                .init(time: 1.5, status: 0x8F, data1: 72, data2: 0),
                .init(time: take.duration, status: 0x82, data1: 67, data2: 0),
                .init(time: take.duration, status: 0xB2, data1: 64, data2: 0)
            ]
            precondition(session.transport.events == events)
            let stats = totals(session)
            precondition(stats.total == 4 && stats.counts[72] == 0)
            precondition(stats.sums[64] == 100 && stats.sums[67] == 75)
            days = session.days
            session.shutdown()
            precondition(!session.sustaining && session.roll.notes.allSatisfy { $0.end.isFinite })
        }

        let title = "练习片段 · 第 8 小节"
        do {
            let session = Session(directory: directory, isolated: true)
            precondition(session.days == days && session.takes == [take])
            session.open(session.takes[0])
            let player = session.transport
            precondition(player.take == take && player.events == events && player.notes.count == 3)
            precondition(player.notes[0].end == 0.75 && player.notes[1].end == take.duration)
            player.seek(0.875)
            precondition(player.position == 0.875 && !player.running)
            var state = PlayState()
            for e in player.events where e.time <= player.position { state.apply(e) }
            precondition(state.sustained[events[1].keyID] == events[1])
            precondition(state.keys[events[2].keyID] == events[2] && state.pedals.count == 1)
            for e in player.events where e.time > player.position { state.apply(e) }
            precondition(state.keys.isEmpty && state.sustained.isEmpty && state.pedals.isEmpty)
            player.seek(take.duration + 1)
            precondition(player.position == take.duration)
            player.seek(-1)
            precondition(player.position == 0)
            session.rename(take, title: "  \(title)\n")
            precondition(session.review?.title == title && player.take?.title == title)
            session.open(Example.take)
            player.seek(10)
            session.goLive()
            session.refresh()
            precondition(session.live && player.events.isEmpty && session.days == days && session.issue == nil)
            session.shutdown()
        }

        do {
            let session = Session(directory: directory, isolated: true)
            guard let renamed = session.takes.first else { preconditionFailure("Rename lost take") }
            precondition(renamed.title == title && renamed.id == take.id)
            session.startRecording()
            guard let active = session.recordingID else { preconditionFailure("New take missing") }
            session.rename(renamed,title:title)
            precondition(session.takes == [renamed])
            let lookup = try Ledger(directory:directory)
            let current = try lookup.takes().first { $0.id == active }!
            session.rename(current,title:"Should not change")
            session.delete(current)
            let stillWriting = try lookup.takes().first { $0.id == active }
            precondition(stillWriting == current)
            session.receive(.init(time:Timebase.now,status:144,data1:62,data2:72),physical:false)
            session.stopRecording()
            guard let newTake = session.review else { preconditionFailure("Take lost") }
            precondition(newTake.id == active && newTake.noteCount == 1)
            session.delete(newTake)
            session.open(renamed)
            session.delete(renamed)
            precondition(session.live && session.transport.take == nil && session.transport.events.isEmpty)
            precondition(session.takes.isEmpty && session.issue == nil)
            session.startRecording()
            session.stopRecording()
            precondition(!session.recording && session.issue != nil && session.takes.isEmpty)
            session.shutdown()
        }
        let ledger = try Ledger(directory: directory)
        let remaining = try ledger.takes()
        let deleted = try ledger.events(for: take.id)
        let persisted = try ledger.allDays()
        precondition(remaining.isEmpty && deleted.isEmpty && persisted == days)
        print("PASS Session · idle timing, physical input, MIDI capture, pedal and key releases, restart, seek, rename, deletion, empty take, stats isolation")
    }
}
