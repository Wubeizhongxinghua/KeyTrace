import Foundation

/// Explicitly requested examples only. No writes to the practice ledger.
enum Example {
    static var title:String { tr("浮光 · 试听片段", "Glimmer · Demo") }
    static var take:Take { Take(id:"example",title:title,created:Date(timeIntervalSince1970:0),duration:32,noteCount:events.filter(\.isOn).count,hasAudio:false) }
    static let events:[PianoEvent] = {
        let chords = [[48,55,60,64,67,71,76,79],[45,52,57,60,64,67,72,76],
                      [41,48,53,57,60,64,69,72],[43,50,55,59,62,67,71,74]]
        let pattern = [2,3,4,6,7,6,4,3,2,4,5,6,4,5,3,4]
        var result = [PianoEvent]()
        func note(_ pitch:Int,_ v:Int,_ start:Double,_ len:Double) {
            result.append(PianoEvent(time:start,status:144,data1:pitch,data2:v))
            result.append(PianoEvent(time:start+len,status:128,data1:pitch,data2:0))
        }
        for i in 0..<8 {
            let c = chords[i%4], base = Double(i)*4 + 0.22
            let gap=0.237+0.006*sin(Double(i)*1.4)
            for beat in [0,4,8,12] {
                let start=base+gap*Double(beat)
                result.append(.init(time:start+0.05,status:176,data1:64,data2:95+(i*7+beat*3)%33))
                result.append(.init(time:start+gap*3.55,status:176,data1:64,data2:0))
            }
            if i%3==1 {
                result.append(.init(time:base,status:176,data1:67,data2:127))
                result.append(.init(time:base+2.3,status:176,data1:67,data2:0))
            }
            for j in 0..<16 {
                let start = base+gap*Double(j)+0.011*sin(Double(j)*1.1)
                if j%4 == 0 { note(c[(j/4)%2] - (i>3 ? 12 : 0),41+(i*7+j)%24,start,0.81) }
                note(c[pattern[(j+(i>3 ? 4 : 0))%16]],34+((i*7+j*19)%62),start,0.34)
                if j%4 == 0 || j%8 == 6 { note(c[(j/2+2*i)%4+4]+12,108-j*2,start,j%4 == 0 ? 0.64 : 0.32) }
            }
        }
        return result.sorted { $0.time < $1.time }
    }()
    static func stats(today:Date) -> [Date:DayStats] {
        var days:[Date:DayStats] = [:]
        var seed:UInt64 = 58673
        func random(_ n:Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int(seed>>32) % n
        }
        for i in 0...365 {
            guard let day = Calendar.current.date(byAdding:.day,value:-i,to:today) else { continue }
            if i != 0 && (random(7) < 2 || (i > 210 && random(4) == 1)) { continue }
            var stats = DayStats()
            stats.seconds = Double(i == 0 ? 2638 : (6+random(71))*60 + random(60))
            let count = Int(stats.seconds * 1.6)
            for _ in 0..<count {
                let pitch = 24 + (random(36) + random(36)) + (random(4) == 0 ? 4 : 0)
                let v = min(127,8 + random(49)+random(43)+random(17)+max(0,pitch-52)/3)
                stats.counts[pitch]+=1
                stats.sums[pitch]+=v
                stats.histogram[v]+=1
            }
            days[day] = stats
        }
        return days
    }
}
