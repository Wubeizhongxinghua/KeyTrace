import Foundation
@main struct PedalTests {
    static func main() {
        func cc(_ t:Double,_ n:Int,_ v:Int,_ ch:Int=0)->PianoEvent {
            PianoEvent(time:t,status:176+ch,data1:n,data2:v)
        }
        var live=PerformanceTrack()
        let events=[cc(0,64,31),cc(0.2,66,127),cc(0.5,64,88,1),cc(0.6,67,101),cc(0.8,64,0,1),cc(1.1,64,0),cc(1.5,66,0),cc(2,67,0)]
        for e in events { live.feed(e) }
        let loaded=PerformanceTrack(events:events)
        func assertAt(_ t:Double,_ values:[Int]) {
            precondition(live.lanes.map { $0.value(at:t) }==values)
            precondition(loaded.lanes.map { $0.value(at:t) }==values)
        }
        assertAt(-0.1,[0,0,0])
        assertAt(0.2,[31,127,0])
        assertAt(0.7,[88,127,101])
        assertAt(0.8,[31,127,101])
        live.prune(before:0.9)
        assertAt(1.0,[31,127,101])
        assertAt(1.6,[0,0,101])
        assertAt(2,[0,0,0])
        live.add(.init(time:2,bpm:80))
        live.add(.init(time:4,bpm:90))
        precondition(live.bpm(at:1)==nil && live.bpm(at:3)==80 && live.bpm(at:4)==90 && live.bpm(at:9)==nil)
        func note(_ t:Double,_ key:Int,_ velocity:Int)->PianoEvent {
            PianoEvent(time:t,status:0x92,data1:key,data2:velocity)
        }
        let notes=[note(0,60,1),note(0,61,103),note(0.02,67,127),note(1,62,39)]
        let input=notes+[note(1.1,62,0),PianoEvent(time:1.2,status:0x82,data1:67,data2:88),cc(1.4,64,95)]
        var stream=PerformanceTrack()
        for event in input { stream.feed(event) }
        let replay=PerformanceTrack(events:input)
        precondition(stream.strikes==notes && replay.strikes==notes)
        precondition(replay.lastStrike(at:-1)==nil && replay.lastStrike(at:0.5)==notes[2])
        precondition(replay.lastStrike(at:6)==nil && replay.lastStrike(at:1)==notes[3])
        precondition(replay.chord(around:0.02).map(\.data2)==[1,103,127])
        precondition(replay.nearestStrike(at:0.011,velocity:102,within:0.02)==notes[1])
        precondition(replay.nearestStrike(at:0.005,velocity:126,within:0.02)==notes[2])
        precondition(replay.nearestStrike(at:0.5,velocity:84,within:0.1)==nil)
        precondition(replay.velocityMarks(in:0...1,columns:400)==notes)
        stream.prune(before:1)
        precondition(stream.strikes==[notes[3]])
        let dense=PerformanceTrack(events:(0..<12700).map { note(Double($0)/1000,60,$0%127+1) })
        let marks=dense.velocityMarks(in:0...12.7,columns:40)
        precondition(marks.count==80 && marks.allSatisfy { $0.data2==1 || $0.data2==127 })
        precondition(dense.strikes.count==12700)
        print("PASS pedal lanes, BPM gaps, live and replay velocities, chord picking, pruning and dense columns")
    }
}
