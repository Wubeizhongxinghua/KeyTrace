import Foundation

@main enum PedalSeekTests {
    static func check(_ ok: Bool, line: Int = #line) {
        if !ok {
            print("FAIL pedal seek at line \(line)")
            exit(1)
        }
    }

    static func main() {
        func cc(_ number: Int, _ value: Int, _ channel: Int = 0) -> PianoEvent {
            PianoEvent(time:0, status:0xB0 | channel, data1:number, data2:value)
        }
        func key(_ pitch: Int, _ velocity: Int, _ channel: Int = 0) -> PianoEvent {
            PianoEvent(time:0, status:0x90 | channel, data1:pitch, data2:velocity)
        }
        func restored(_ source: PlayState) -> [PianoEvent] {
            var events: [PianoEvent] = []
            source.restore { events.append($0) }
            return events
        }

        var partial = PlayState()
        for e in [cc(64,63), cc(66,1), cc(67,127), key(60,96), key(60,0)] { partial.apply(e) }
        check(partial.sustained.isEmpty && partial.keys.isEmpty)
        check(partial.pedals.count == 3 && partial.pedals[64]?.data2 == 63)
        check(restored(partial).allSatisfy(\.pedal))
        for e in [cc(64,64), key(60,88), key(60,0)] { partial.apply(e) }
        check(partial.sustained[60]?.data2 == 88)
        partial.apply(cc(64,30))
        check(partial.sustained.isEmpty && partial.pedals[64]?.data2 == 30)

        var channels = PlayState()
        for e in [key(60,80), key(60,90,15), cc(66,100), cc(64,92,15),
                  key(60,0), key(60,0,15), cc(64,0,15)] { channels.apply(e) }
        check(Set(channels.sustained.keys) == [60])
        for e in [key(60,50), key(60,0)] { channels.apply(e) }
        check(channels.sustained.isEmpty && restored(channels) == [cc(66,100)])

        // CC66 captures only the pressed keys on the rising edge, even under CC64.
        let phrase = [
            cc(67,31), cc(64,96), key(48,55), key(48,0),
            key(60,88), key(62,45), key(60,76,15), cc(66,64),
            key(64,100), cc(66,119), key(60,0), key(64,0), key(65,99),
            cc(64,14), key(60,0,15), key(62,0), cc(66,63),
            cc(66,100), key(65,0), cc(64,105), cc(66,0),
            cc(64,0), cc(67,0)
        ].enumerated().map { index, event in
            var e = event
            e.time = Double(index) / 8
            return e
        }
        var state = PlayState()
        for (index, e) in phrase.enumerated() {
            state.apply(e)
            let output = restored(state)
            var resumed = PlayState()
            for event in output { resumed.apply(event) }
            check(resumed.keys == state.keys && resumed.sustained == state.sustained)
            check(resumed.pedals == state.pedals)
            // Future releases after a seek or rate change must have the same effect.
            var continuous = state
            for event in phrase.dropFirst(index + 1) {
                continuous.apply(event)
                resumed.apply(event)
                check(resumed.keys == continuous.keys && resumed.sustained == continuous.sustained)
            }
            switch index {
            case 12:
                let before = output.prefix { !($0.pedal && $0.data1 == 66) }
                check(Set(before.filter(\.isOn).map(\.keyID)) == [60,62])
                check(output.prefix(2).contains(phrase[0]) && output.prefix(2).contains(phrase[1]))
                check(Set(state.sustained.keys) == [48,60,64])
            case 14: check(Set(state.sustained.keys) == [60])
            case 15: check(Set(state.sustained.keys) == [60,62])
            case 16: check(state.sustained.isEmpty && state.pedals[66]?.data2 == 63)
            case 20: check(Set(state.sustained.keys) == [65])
            default: break
            }
        }
        check(restored(state).isEmpty)
        print("PASS raw CC64/66/67, thresholds, channel isolation and \(phrase.count) pedal seek positions")
    }
}
