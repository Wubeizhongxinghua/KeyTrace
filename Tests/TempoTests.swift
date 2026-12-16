import Foundation

@main struct TempoTests {
    static func note(_ time: Double) -> PianoEvent {
        PianoEvent(time: time, status: 0x90, data1: 60, data2: 75)
    }

    static func run(_ times: [Double], _ subdivision: Int = 0, _ reference: Int = 0) -> [TempoPoint] {
        TempoTracker.analyze(times.map(note), config: TempoConfig(subdivision: subdivision, reference: reference))
    }

    static func main() {
        // A nonzero time origin also exercises streaming with absolute MIDI timestamps.
        let origin = 1_800_000_000.0
        for n in 1...4 {
            for bpm in [30, 68, 100, 156, 240] {
                let step = 60 / Double(bpm * n)
                let times = (0..<24).map { origin + Double($0) * step }
                let points = run(times, n, 110)
                precondition(points.count >= 6)
                precondition(points.allSatisfy { abs($0.bpm - Double(bpm)) < 0.001 && times.contains($0.time) })
                for (a,b) in zip(points, points.dropFirst()) {
                    precondition((0.149...max(1.5, step + 0.001)).contains(b.time - a.time))
                }
            }
        }
        for n in [1,2,4] {
            let times = (0..<16).map { Double($0) * 0.6 / Double(n) }
            precondition(abs(run(times).last!.bpm - 100) < 0.001)
        }
        let triplets = (0..<16).map { Double($0) * 0.2 }
        precondition(abs(run(triplets, 0, 96).last!.bpm - 100) < 0.001)
        precondition(abs(run(triplets, 0, 144).last!.bpm - 150) < 0.001)
        precondition(run(triplets, 1).isEmpty)
        precondition(run([0, 0.5, 1]).isEmpty)
        precondition(run([0, 0.1, 0.66, 1.64, 2.06, 2.17, 2.94]).isEmpty)

        var chordEvents: [PianoEvent] = []
        let times = (0..<12).map { Double($0) * 0.5 }
        for t in times {
            chordEvents.append(note(t))
            chordEvents.append(PianoEvent(time:t+0.019, status:0x92, data1:64, data2:55))
            chordEvents.append(PianoEvent(time:t+0.039, status:0x92, data1:67, data2:55))
            chordEvents.append(PianoEvent(time:t+0.1, status:0xB0, data1:64, data2:127))
            chordEvents.append(PianoEvent(time:t+0.2, status:0x90, data1:60, data2:0))
            chordEvents.append(PianoEvent(time:t+0.3, status:0x80, data1:64, data2:50))
        }
        var live = TempoTracker(config: TempoConfig())
        let points = chordEvents.compactMap { live.feed($0) }
        precondition(points == run(times))
        precondition(points == TempoTracker.analyze(chordEvents, config: TempoConfig()))
        precondition(points.count == 9 && points.allSatisfy { $0.bpm == 120 })

        let jitter = times.enumerated().map { $0.element + ($0.offset.isMultiple(of: 2) ? 0.012 : -0.012) }
        let noisy = run((jitter + [3.18]).sorted(), 1)
        precondition(noisy.count >= 6 && noisy.allSatisfy { abs($0.bpm - 120) < 3 })
        let faster = (1...6).map { 5.5 + Double($0) * 0.4 }
        let change = run(times + faster, 1)
        precondition(change.contains { $0.time <= faster[2] && abs($0.bpm - 150) < 0.01 })
        for gap in [1.6, 6.0] {
            let phrase = (0..<7).map { 5.5 + gap + Double($0) * 0.75 }
            let after = run(times + phrase).filter { $0.time > 5.5 }
            precondition(after.first?.time == phrase[3])
            precondition(after.allSatisfy { abs($0.bpm - 80) < 0.01 })
        }
        print("PASS TempoTracker streaming/replay, subdivisions 1–4, 30–240 BPM, chord, jitter, rest, tempo change and reference")
    }
}
