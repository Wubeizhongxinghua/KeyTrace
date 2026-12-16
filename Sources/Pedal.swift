import Foundation

struct PedalSample:Equatable {
    let time:Double
    let value:Int
}

/// Index pedal changes by time. The strip displays the maximum value across channels.
/// The recording itself keeps every channel and every controller message.
struct PedalLane {
    private var channels = [Int](repeating:0,count:16)
    private(set) var changes:[PedalSample]=[]
    mutating func feed(_ e:PianoEvent) {
        channels[e.channel]=e.data2
        let value=channels.max() ?? 0
        if changes.last?.value == value { return }
        changes.append(PedalSample(time:e.time,value:value))
    }
    func value(at time:Double)->Int {
        let i=changes.through(time,at:\.time)
        return i>0 ? changes[i-1].value:0
    }
    mutating func prune(before t:Double) {
        let i=changes.through(t,at:\.time)
        if i>1 { changes.removeFirst(i-1) }
    }
}

extension Array {
    func through(_ time:Double, at key:KeyPath<Element,Double>)->Int {
        var low=0,high=count
        while low<high {
            let middle=(low+high)/2
            if self[middle][keyPath:key] <= time { low=middle+1 } else { high=middle }
        }
        return low
    }
}

struct PerformanceTrack {
    static let controls=[64,66,67]
    static var labels:[String] {
        UIStrings.english ? ["Sustain", "Sostenuto", "Soft"] : ["延音", "选择延音", "弱音"]
    }
    static let gap=2.15
    private(set) var lanes=[PedalLane(),PedalLane(),PedalLane()]
    private(set) var tempo:[TempoPoint]=[]
    private(set) var strikes:[PianoEvent]=[]
    init(events:[PianoEvent]=[],tempo:[TempoPoint]=[]) {
        self.tempo=tempo
        for e in events { feed(e) }
    }
    mutating func feed(_ e:PianoEvent) {
        if e.isOn { strikes.append(e) }
        if e.pedal,let i=Self.controls.firstIndex(of:e.data1) { lanes[i].feed(e) }
    }
    func lastStrike(at t:Double)->PianoEvent? {
        let i=strikes.through(t,at:\.time)
        guard i>0,t-strikes[i-1].time<Self.gap else { return nil }
        return strikes[i-1]
    }
    func chord(around t:Double)->ArraySlice<PianoEvent> {
        let left=strikes.through(t-0.045,at:\.time)
        let right=strikes.through(t+0.045,at:\.time)
        return strikes[left..<right]
    }
    func nearestStrike(at t:Double,velocity:Double,within tolerance:Double)->PianoEvent? {
        let i=strikes.through(t,at:\.time)
        let pair=strikes[max(0,i-1)..<min(strikes.count,i+1)]
        guard let nearest=pair.min(by:{ abs($0.time-t)<abs($1.time-t) }),
              abs(nearest.time-t)<=tolerance else { return nil }
        return chord(around:nearest.time).min {
            let a=abs(Double($0.data2)-velocity),b=abs(Double($1.data2)-velocity)
            return a==b ? abs($0.time-t)<abs($1.time-t):a<b
        }
    }

    /// Thin only the drawing. Keep both ends of each dense column's dynamic range.
    func velocityMarks(in span:ClosedRange<Double>,columns:Int)->[PianoEvent] {
        guard columns>0, span.upperBound>span.lowerBound else { return [] }
        let start=strikes.through(span.lowerBound.nextDown,at:\.time)
        let end=strikes.through(span.upperBound,at:\.time)
        let visible=strikes[start..<end]
        guard visible.count>columns*2,let first=visible.first else { return Array(visible) }
        let scale=Double(columns)/(span.upperBound-span.lowerBound)
        var marks:[PianoEvent]=[]
        marks.reserveCapacity(columns*2)
        var low=first,high=first,column = -1
        for note in visible {
            let next=min(columns-1,Int((note.time-span.lowerBound)*scale))
            if next != column {
                if column>=0 {
                    marks.append(low)
                    if high.data2 != low.data2 { marks.append(high) }
                }
                column=next
                low=note
                high=note
            } else if note.data2<low.data2 { low=note }
            else if note.data2>high.data2 { high=note }
        }
        marks.append(low)
        if high.data2 != low.data2 { marks.append(high) }
        return marks
    }
    mutating func add(_ p:TempoPoint) { tempo.append(p) }
    mutating func replaceTempo(_ points:[TempoPoint]) { tempo=points }
    func bpm(at t:Double)->Double? {
        let i=tempo.through(t,at:\.time)
        guard i>0,t-tempo[i-1].time<Self.gap else { return nil }
        return tempo[i-1].bpm
    }
    mutating func prune(before t:Double) {
        let expired=strikes.through(t.nextDown,at:\.time)
        if expired>0 { strikes.removeFirst(expired) }
        for i in lanes.indices { lanes[i].prune(before:t) }
        let i=tempo.through(t-Self.gap,at:\.time)
        if i>0 { tempo.removeFirst(i) }
    }
}
