import Foundation

/// Short piano arrangements entered here as MIDI pitches. No imported MIDI or recordings.
struct SampleMusic {
    let id: String
    let title: String
    let subdivision: Int
    let reference: Int
    var renderAudio = false
    var events = [PianoEvent]()
    var tempo = [TempoPoint]()
    var time = 0.0

    static var album: [SampleMusic] { [winterWind(), prelude(), moonlight(), waterfall(), elise(), minuet(), twinkle()] }

    // Each cell is one subdivision of a quarter note. Keep finger releases separate from the pedal.
    private mutating func phrase(_ bpm: Int, _ cells: Int, perBeat: Int? = nil) -> (start: Double, step: Double) {
        let start = time
        let step = 60 / Double(bpm * (perBeat ?? subdivision))
        tempo.append(TempoPoint(time: start, bpm: Double(bpm)))
        time += Double(cells) * step
        return (start, step)
    }

    private mutating func note(_ pitch: Int, _ velocity: Int, _ start: Double, _ length: Double) {
        events.append(.init(time: start, status: 144, data1: pitch, data2: velocity))
        events.append(.init(time: start + length, status: 128, data1: pitch, data2: 0))
    }

    private mutating func pedal(_ start: Double, _ end: Double, _ depth: Int, cc: Int = 64) {
        events.append(.init(time: start, status: 176, data1: cc, data2: depth))
        events.append(.init(time: end, status: 176, data1: cc, data2: 0))
    }

    private func finish() -> Self {
        var score = self
        score.events.sort { $0.time < $1.time }
        return score
    }


    private static func winterWind() -> Self {
        // The playback map is explicit. The app's optional re-estimator supports
        // fixed subdivisions 1...4 only, so its initial setting is automatic.
        var s = Self(id: "C0250011-0007-4000-8000-000000000007",
                     title: "冬风练习曲 · Winter Wind · Op. 25/11", subdivision: 0, reference: 138, renderAudio: true)
        func chord(_ keys: [Int], _ v: Int, _ onset: Double, _ hold: Double) {
            for (i, pitch) in keys.enumerated() {
                let voice = i == keys.count - 1 ? 5 : i == 0 ? 0 : -8
                s.note(pitch, v + voice, onset + Double(i) * 0.002, hold)
            }
        }

        // Lento, bars 1–4. The bare E is repeated with the same dotted rhythm in harmony.
        for bar in 0..<4 {
            let (t, q) = s.phrase([61,55,57,48][bar], 4, perBeat: 1)
            if bar == 0 || bar == 2 {
                let repeated = bar == 0 ? [64] : [48,55,60,64]
                let v = bar == 0 ? 46 : 37
                chord(repeated, v, t, q * 0.94)
                chord(repeated, v - 5, t + q, q * 0.68)
                chord(repeated, v - 8, t + q * 1.75, q * 0.19)
                chord(repeated, v - 2, t + 2 * q, q * 0.91)
                chord(bar == 0 ? [65] : [41,57,60,65], v + 4, t + 3 * q, q * 0.99)
                s.pedal(t + 0.04, t + 2.84 * q, 72)
                s.pedal(t + 3.02 * q, t + 3.94 * q, 78)
            } else if bar == 1 {
                chord([64], 44, t, 0.94 * q)
                chord([60], 37, t + q, 0.88 * q)
                chord([64], 35, t + q * 2, 1.82 * q)
                s.pedal(t + 0.06, t + 3.87 * q, 81)
            } else {
                chord([36,55,60,64], 37, t, 0.93 * q)
                chord([41,57,60], 34, t + q, 0.94 * q)
                chord([36,55,60], 32, t + 2 * q, 0.91 * q)
                chord([64], 35, t + 2 * q, 1.89 * q)
                chord([35,56,62], 31, t + 3 * q, 0.86 * q)
                for i in 0..<4 { s.pedal(t + (Double(i) + 0.04) * q, t + (Double(i) + 0.94) * q, 86) }
            }
        }
        // Allegro con brio. A chromatic upper line alternates with chord tones.
        // The first descent passes down through four registers, then turns upward.
        let fall = [101,96,100,93,99,96, 98,93,97,93,96,88,
                    95,88,94,84,93,88, 92,84,91,84,90,81]
        let low = [65,60,64,57,63,60, 62,57,61,57,60,52, 59,52,58,48,57,52, 56,48,57,52,60,53]
        let arch = [64,59,62,65,76,71, 74,77,89,84,88,77, 88,83,86,77,74,69, 72,65,62,57,60,53]
        let reply = [64,59,62,65,76,71, 74,77,89,84,88,76, 88,83,86,76,74,69, 72,64,62,57,60,59]
        let rise = [69,64,68,71,81,76, 80,83,93,88,92,83, 92,87,90,83,80,75, 78,71,68,63,66,59]
        let dMinor = [77,70,76,67,75,70, 74,67,73,67,72,64, 71,64,70,60,69,64, 68,60,67,60,66,57]
        let toDominant = [65,60,64,58,63,60, 62,55,61,58,60,55, 58,55,60,58,61,55, 62,58,63,55,64,58]
        let rows = [fall, fall.map { $0 - 12 }, fall.map { $0 - 24 }, low, arch, reply, rise,
                    Array(rise.prefix(12)) + [100], fall, fall.map { $0 - 12 }, dMinor, toDominant,
                    arch, reply, rise, [92,88,90,83,88,80, 86,80,83,76,80,74, 76,71,74,68,71,64, 68,62,64,59,62,56]]
        let speeds = [134,138,141,140,137,139,142,130,138,141,144,142,138,141,139,129]
        let dynamics = [6,3,-4,-9,-4,0,3,9,8,4,-3,-8,0,4,8,11]
        for (bar, row) in rows.enumerated() {
            let (t, d) = s.phrase(speeds[bar], 24, perBeat: 6)
            let q = 6 * d
            let v = 91 + dynamics[bar]
            for (i, key) in row.enumerated() {
                let accent = [11,-6,4,-8,2,-5][i % 6]
                let velocity = v - 17 + (key - 51) / 3 + accent
                let hold = bar == 7 && i == 12 ? 4.4 : 0.91
                s.note(key, velocity, t + Double(i) * d, hold * d)
            }
            func bass(_ keys: [Int], _ beat: Double, _ length: Double, _ offset: Int = 0) {
                chord(keys, v + offset, t + beat * q, length * q)
            }
            switch bar {
            case 0,2,8,10:
                let keys = bar == 10 ? [43,52] : bar == 2 ? [45,52] : [57,60,64]
                bass([33], 0, 0.62, 4)
                bass(keys, 1, 0.69)
                bass(keys, 1.75, 0.18, -10)
                bass(keys, 2, 0.88, -2)
                bass(bar == 10 ? [43,53] : bar == 2 ? [45,53] : [57,60,65], 3, 0.94, 4)
            case 1,9:
                bass([57,60,64], 0, 0.95)
                bass([52,57,60], 1, 0.92, -4)
                bass([57,60,64], 2, 1.8)
            case 3,11:
                bass([45,52], 0, 0.88)
                bass([33,48], 1, 0.88, -6)
                bass([33,40], 2, 1.8)
            case 4,12:
                bass([32], 0, 0.56)
                bass([53,62], 1, 0.68)
                bass([53,62], 1.75, 0.17, -8)
                bass([53,60], 2, 0.9)
                bass([33,45], 3, 0.8, 4)
            case 5,13:
                bass([32,44], 0, 0.62)
                for i in 0..<3 { bass([[55,62],[53,62],[52,62]][i], 1 + Double(i)/3, 0.29, -i * 3) }
                bass([52,60], 2, 0.91)
                bass([33,45], 3, 0.84, 3)
            case 6,14:
                bass([35,47], 0, 0.67)
                bass([47,56,64], 1, 0.31)
                bass([68], 4.0/3, 0.29, -6)
                bass([73], 5.0/3, 0.29, -3)
                bass([59,63,68,69], 2, 0.86)
                bass([47,59], 3, 0.74)
            default:
                bass([40,52], 0, 0.88)
                bass([56,68], 1, 0.29)
                bass([54,66], 4.0/3, 0.29, -5)
                bass([56,68], 5.0/3, 0.29, -1)
                bass([52,56,64], 2, 0.76, 3)
                if bar == 15 { bass([28,40], 3, 0.82, 7) }
            }
            s.pedal(t + 0.02, t + q * 1.84, 85 + (bar * 7) % 37)
            s.pedal(t + q * 2.02, t + q * 2.93, 94 + bar % 5 * 7)
            if bar != 7 { s.pedal(t + q * 3.06, t + q * 3.91, 83 + bar % 6 * 5) }
        }
        // A short A minor cadence closes this excerpt.
        let (t, q) = s.phrase(104, 4, perBeat: 1)
        chord([33,45,57,60,64,69], 104, t, 2.94 * q)
        s.pedal(t + 0.031, t + 3.69 * q, 120)
        return s.finish()
    }

    private static func prelude() -> Self {
        var s = Self(id: "BACA0846-0001-4000-8000-000000000001",
                     title: "C 大调前奏曲 · Prelude in C · BWV 846", subdivision: 4, reference: 74, renderAudio: true)
        // Opening arpeggios, then a short return to C. Hold the two lower voices.
        let harmony = [
            [48,52,55,60,64], [48,50,57,62,65], [47,50,55,62,65], [48,52,55,60,64],
            [48,52,57,64,69], [48,50,54,57,62], [47,50,55,62,67], [47,48,52,55,60],
            [45,48,52,55,60], [38,45,50,54,60], [43,47,50,55,59], [43,50,53,59,62],
            [36,48,55,60,64]
        ]
        let speeds = [72,74,76,71,74,77,75,73,76,79,75,71,63]
        let swell = [0,3,6,-3,5,8,3,0,6,11,8,4,-4]
        for (bar, chord) in harmony.enumerated() {
            for half in 0..<2 {
                let (t, d) = s.phrase(speeds[bar] + (half == 0 ? 0 : bar == 12 ? -9 : -2), 8)
                s.pedal(t + 0.036, t + d * 7.9, 84 + (bar * 13 + half * 7) % 41)
                for (i, index) in [0,1,2,3,4,2,3,4].enumerated() {
                    let v = [61,47,53,59,73,48,57,66][i] + swell[bar] - half * 3
                    let hold = i < 2 ? 7.8 - Double(i) : (i == 7 ? 0.93 : 1.22)
                    s.note(chord[index], v, t + d * Double(i), d * hold)
                }
            }
        }
        let (t, d) = s.phrase(49, 12)
        for (i, p) in [36,43,52,55,60,64,72].enumerated() {
            s.note(p, [51,45,43,40,45,47,59][i], t + 0.029 * Double(i), 10 * d)
        }
        s.pedal(t + 0.045, s.time - 0.04, 101)
        return s.finish()
    }

    private static func elise() -> Self {
        var s = Self(id: "BEED0059-0002-4000-8000-000000000002",
                     title: "致爱丽丝 · Für Elise · WoO 59", subdivision: 2, reference: 105)
        // Eighth-note pulse. The melody crosses hands in the rising sequences.
        let a = [[76,75,76,71,74,72], [69,0,0,60,64,69], [71,0,0,64,68,71],
                 [72,0,0,64,76,75], [76,75,76,71,74,72], [69,0,0,60,64,69],
                 [71,0,0,64,72,71], [69,0,0,71,72,74]]
        let b = [[76,0,0,67,77,76], [74,0,0,65,76,74], [72,0,0,64,74,72],
                 [71,0,0,64,76,0], [76,0,0,76,88,87], [88,87,88,75,76,75]]
        let bass = [[Int](), [45,52,57], [40,52,56], [45,52,57], [], [45,52,57],
                    [40,52,56], [45,52,57], [48,55,60], [43,50,59], [45,52,57],
                    [40,52,56], [40,52,64], []]
        let speeds = [104,109,111,104,102,108,102,98,110,114,112,101,97,100]
        let (pickup, step) = s.phrase(96, 2)
        s.note(76, 60, pickup, step * 0.88)
        s.note(75, 53, pickup + step, step * 0.92)
        for (bar, index) in (Array(0..<14) + Array(0..<8)).enumerated() {
            let last = bar == 21
            let (t, d) = s.phrase(last ? 76 : speeds[index], last ? 9 : 6)
            let dynamic = (8...10).contains(index) ? 9 : (bar >= 14 ? -5 : 0)
            if !bass[index].isEmpty {
                s.pedal(t + 0.03, t + d * (last ? 8.8 : 4.8), 91 + bar % 6 * 6)
            }
            for (i, p) in bass[index].enumerated() {
                s.note(p, [53,40,45][i] + dynamic, t + d * Double(i), d * (last ? 5 : 1.35))
            }
            for (i, p) in (a + b)[index].enumerated() where p > 0 && (!last || i == 0) {
                let hold = (i == 0 && !bass[index].isEmpty) ? (last ? 7.6 : 2.72) : 0.91
                s.note(p, [76,57,70,53,65,61][i] + dynamic, t + d * Double(i) + 0.009, hold * d)
            }
        }
        return s.finish()
    }

    private static func minuet() -> Self {
        var s = Self(id: "AE7C0114-0003-4000-8000-000000000003",
                     title: "G 大调小步舞曲 · Minuet in G · Anh. 114", subdivision: 2, reference: 108)
        // First strain with a lightly detached bass. Zeroes extend the preceding note.
        let opening = [[74,0,67,69,71,72], [74,0,67,0,67,0], [76,0,72,74,76,78], [79,0,67,0,67,0]]
        let melody = opening + [[72,0,74,72,71,69], [71,0,72,71,69,67], [66,0,67,69,71,67], [71,69,69,0,0,0]]
            + opening + [[72,0,74,72,71,69], [71,0,72,71,69,67], [69,0,71,69,67,66], [67,0,0,0,0,0]]
        let bass = [[43,59,62], [47,55,59], [48,55,60], [47,55,59], [45,52,57], [43,50,55],
                    [38,50,54], [38,54,57], [43,59,62], [47,55,59], [48,55,60], [47,55,59],
                    [45,52,57], [43,50,55], [38,54,50], [43,50,59]]
        let speeds = [104,108,111,107,110,108,105,98,107,111,114,109,111,107,101,91]
        for (bar, row) in melody.enumerated() {
            let (t, d) = s.phrase(speeds[bar], 6)
            for (i, p) in row.enumerated() where p > 0 {
                let next = row[(i+1)...].firstIndex(where: { $0 > 0 }) ?? 6
                let v = [76,62,66,61,68,59][i] + (p - 72) / 2 + (bar > 7 ? 3 : 0)
                s.note(p, v, t + d * Double(i), d * Double(next - i) * (next == 6 ? 0.79 : 0.9))
            }
            for (i, p) in bass[bar].enumerated() {
                let beat = bar == 15 ? 0 : i
                s.note(p, [56,43,47][i], t + d * Double(2 * beat), d * (bar == 15 ? 5 : 1.4))
            }
            if [3,7,11,15].contains(bar) {
                s.pedal(t + 0.02, t + d * (bar == 15 ? 5.6 : 1.6), 74)
            }
        }
        return s.finish()
    }

    private static func twinkle() -> Self {
        var s = Self(id: "ABCD0012-0004-4000-8000-000000000004",
                     title: "小星星 · Twinkle, Twinkle, Little Star", subdivision: 2, reference: 87)
        let theme = [[72,72,79,79], [81,81,79,0], [77,77,76,76], [74,74,72,0]]
        let answer = [[79,79,77,77], [76,76,74,0]]
        let c = [48,55,60,64], f = [41,48,57,60], g = [43,50,59,65], am = [45,52,57,60]
        let harmony = [c,c,f,c,f,c,g,c,c,g,am,g,c,f,c,g,c,c,f,c,f,c,g,c]
        let speeds = [86,90,88,82,91,88,92,83,88,90,85,72]
        for (bar, melody) in (theme + answer + answer + theme).enumerated() {
            let (t, d) = s.phrase(speeds[bar], 8)
            if bar == 6 { s.pedal(t, t + 7.8 * d, 92, cc: 67) }
            for (i, pitch) in melody.enumerated() where pitch > 0 {
                let v = [70,62,76,64][i] + (bar == 6 ? -12 : bar >= 8 ? 5 : 0)
                let hold = i == 2 && melody[3] == 0 ? 3.55 : 1.73
                s.note(pitch, v, t + Double(2 * i) * d + 0.01, d * hold)
            }
            for half in 0..<2 {
                let begin = t + Double(half * 4) * d
                let chord = harmony[bar * 2 + half]
                let cadence = bar == 11 && half == 1
                for (i, p) in chord.enumerated() {
                    let delay = cadence ? 0.026 : d
                    s.note(p, [52,41,50,43][i], begin + delay * Double(i), d * (cadence ? 3.3 : 0.95))
                }
                s.pedal(begin + 0.025, begin + d * 3.96, 90 + (bar * 19 + half * 4) % 33)
            }
        }
        return s.finish()
    }

    private static func moonlight() -> Self {
        var s = Self(id: "BEED0027-0005-4000-8000-000000000005",
                     title: "月光奏鸣曲 Ⅲ · Moonlight III · Op. 27/2", subdivision: 4, reference: 152)
        // Presto agitato. Walk a four-note shape up one inversion at a time.
        // Two accented chords interrupt each ascent. Condense the return into a tonic cadence.
        let waves = [
            (37,44,[56,61,64],149), (36,44,[56,60,63],153),
            (35,44,[56,61,64],156), (33,45,[57,61,66],158),
            (32,44,[56,61,64],154), (32,44,[56,60,63],159),
            (37,44,[56,61,64],152)
        ]
        for (wave, pattern) in waves.enumerated() {
            let (bass, fifth, shape, bpm) = pattern
            let (t, d) = s.phrase(bpm, 32)
            for i in 0..<16 {
                let v = (i % 2 == 0 ? 60 : 42) + (i / 2)
                s.note(i % 2 == 0 ? bass : fifth, v, t + Double(i * 2) * d, d * 1.16)
            }
            func upper(_ n: Int) -> Int { shape[n % 3] + 12 * (n / 3) }
            for group in 0..<6 {
                for j in 0..<4 {
                    let v = 49 + group * 5 + [8,1,4,10][j] + wave
                    s.note(upper(group + j), v, t + Double(group * 4 + j) * d, d * 0.96)
                }
            }
            for beat in [24,28] {
                let start = t + Double(beat) * d
                for j in 6...9 {
                    s.note(upper(j), 93 + (j - 6) * 5 - (beat == 28 ? 5 : 0), start, d * 1.76)
                }
                s.pedal(start + 0.012, start + 2.48 * d, 107)
            }
        }
        let (t, d) = s.phrase(132, 14)
        for p in [25,37,56,61,64,68] { s.note(p, 97, t, 9 * d) }
        s.pedal(t + 0.03, t + 12 * d, 113)
        return s.finish()
    }

    private static func waterfall() -> Self {
        var s = Self(id: "C0010010-0006-4000-8000-000000000006",
                     title: "瀑布练习曲 · Waterfall Étude · Op. 10/1", subdivision: 4, reference: 148)
        // Wide tenths turn at the top of the keyboard. Each pair of bars
        // spans four octaves over a held left-hand octave. Shortened harmonic arc.
        let waves = [
            (36,[48,55,60,64],142), (35,[47,55,62,65],146),
            (33,[45,52,60,64],149), (43,[55,60,64,67],151),
            (41,[53,60,65,69],153), (38,[50,57,62,65],151),
            (43,[55,62,65,71],145), (36,[48,55,60,64],137)
        ]
        for (wave, pattern) in waves.enumerated() {
            let (bass, shape, speed) = pattern
            for up in [true, false] {
                let (t, d) = s.phrase(speed + (up ? 0 : -3), 16)
                if up {
                    for p in [bass - 12, bass] { s.note(p, 72 + wave, t, 30 * d) }
                }
                s.pedal(t + 0.034, t + 15.94 * d, up ? 109 : 89)
                for i in 0..<16 {
                    let n = up ? i : 15 - i
                    let p = shape[n % 4] + (n / 4) * 12
                    let v = 50 + n * 2 + [11,1,3,7][n % 4] + (wave > 4 ? 5 : 0)
                    s.note(p, v, t + Double(i) * d, d * 0.96)
                }
            }
        }
        let (t, d) = s.phrase(114, 16)
        for (i, p) in [24,36,48,55,60,64].enumerated() { s.note(p, 72 + i, t + Double(i) * 0.012, 13 * d) }
        s.pedal(t + 0.02, s.time - 0.08, 117)
        return s.finish()
    }
}
