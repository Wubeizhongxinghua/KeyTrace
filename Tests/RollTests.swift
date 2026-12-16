import SwiftUI

@main
struct RollTests {
    static func main() {
        for size in [CGSize(width: 850, height: 300), CGSize(width: 1600, height: 800)] {
            let piano = RollLayout(size: size)
            for pitch in 21...108 {
                let key = piano.key(pitch)
                precondition(key.minX >= -0.001 && key.maxX <= size.width + 0.001)
                precondition(piano.pitch(at: CGPoint(x: key.midX, y: key.midY)) == pitch)
                precondition(piano.pitch(at: CGPoint(x: key.midX, y: 1)) == pitch)
            }
            let c4 = piano.key(60)
            precondition(abs(c4.minX - size.width * 23 / 52) < 0.01)
            precondition(piano.pitch(at: CGPoint(x: c4.maxX - 1, y: 2)) == 61)
            precondition(piano.pitch(at: CGPoint(x: c4.maxX - 1, y: c4.maxY - 1)) == 60)
            precondition(piano.pitch(at: CGPoint(x: 0, y: 1)) == 21)
            precondition(piano.pitch(at: CGPoint(x: size.width - 1, y: 1)) == 108)
            for p in [CGPoint(x: -1, y: 0), CGPoint(x: size.width + 1, y: 2),
                      CGPoint(x: 10, y: -1), CGPoint(x: 1, y: size.height)] {
                precondition(piano.pitch(at: p) == nil)
            }
            let note = RollNote(pitch: 60, velocity: 90, start: 4, end: 5)
            let past = piano.bar(note, time: 6, horizon: 4, live: true)
            let future = piano.bar(note, time: 3, horizon: 4, live: false)
            precondition(past == future)
            precondition(abs(past.minY - piano.line * 0.5) < 0.01)
            let held = RollNote(pitch: 60, velocity: 90, start: 0, end: .infinity)
            let long = piano.bar(held, time: 12, horizon: 4, live: true)
            precondition(long.minY <= 0 && long.maxY == piano.line)
            precondition(piano.bar(held, time: 12, horizon: 4, live: false) == long)
        }

        precondition(RollStyle.allCases.count==8 && RollStyle(-1) == .aurora)
        for style in RollStyle.allCases {
            for pitch in 21...108 {
                var last = 1.0
                for velocity in 1...127 {
                    let rgb = VelocityPalette.components(style,pitch,velocity)
                    let luma = rgb.x*0.2126 + rgb.y*0.7152 + rgb.z*0.0722
                    precondition(rgb.min() >= -0.00001 && rgb.max() <= 1.00001 && luma < last)
                    last = luma
                }
                precondition(last <= 0.301)
            }
        }
        print("PASS velocity shade · 8 effects × 88 keys × 127 velocities")

        let pointer = RollPointer()
        var events: [Int] = []
        for key in [60, 60, 61, nil, nil, 64, nil] {
            pointer.move(to: key) { events.append($1 ? $0 : -$0) }
        }
        precondition(events == [60, -60, 61, -61, 64, -64])

        let index = RollIndex()
        var notes: [RollNote] = []
        for i in 0..<100_000 {
            let t = Double(i / 4) / 10
            let stop = i % 31_499 == 0 ? Double.infinity : t + Double(i % 83) / 7
            notes.append(RollNote(pitch: i % 88 + 21, velocity: 80, start: t, end: stop))
        }
        for t in [0.0, 1234.0, 13.4, 2059.5, 2501, 2413, 3000, 0] {
            let actual = index.visible(in: notes, from: t, through: t + 4)
            precondition(actual == notes.filter { $0.start <= t + 4 && $0.end >= t })
        }
        notes[0].end = 1
        precondition(index.visible(in: notes, from: 3000, through: 3001) == notes.filter { $0.end >= 3000 })
        precondition(index.visible(in: [], from: 0, through: 1).isEmpty)
        print("Roll OK: 88 keys at two sizes, timing, drag/release and 100,000-note seeking")
    }
}
