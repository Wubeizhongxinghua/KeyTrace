import Foundation

struct PianoEvent: Codable, Equatable {
    var time: Double
    var status: Int
    var data1: Int
    var data2: Int
    var kind: Int { status & 0xF0 }
    var channel: Int { status & 15 }
    var isOn: Bool { kind == 0x90 && data2 > 0 }
    var isOff: Bool { kind == 0x80 || (kind == 0x90 && data2 == 0) }
    var keyID: Int { channel * 128 + data1 }
    var pedal: Bool { kind == 0xB0 && [64, 66, 67].contains(data1) }
}

struct RollNote: Equatable {
    var pitch: Int
    var velocity: Int
    var start: Double
    var end: Double
}

struct DayStats: Codable, Equatable {
    var seconds: Double = 0
    var counts = [Int](repeating: 0, count: 128)
    var sums = [Int](repeating: 0, count: 128)
    var histogram = [Int](repeating: 0, count: 128)
    var total: Int { counts.reduce(0, +) }
    var mean: Double { total == 0 ? 0 : Double(sums.reduce(0, +)) / Double(total) }
    var pitches: Int { counts.filter { $0 > 0 }.count }
    func mean(at i: Int) -> Double { counts[i] == 0 ? 0 : Double(sums[i]) / Double(counts[i]) }
    mutating func merge(_ other: DayStats) {
        seconds += other.seconds
        for i in 0..<128 {
            counts[i] += other.counts[i]
            sums[i] += other.sums[i]
            histogram[i] += other.histogram[i]
        }
    }
}

struct Take: Identifiable, Equatable {
    var id: String
    var title: String
    var created: Date
    var duration: Double
    var noteCount: Int
    var hasAudio: Bool
}

enum Format {
    static func pitch(_ i: Int) -> String {
        ["C","C♯","D","D♯","E","F","F♯","G","G♯","A","A♯","B"][i % 12] + String(i / 12 - 1)
    }
    static func clock(_ seconds: Double, tenths: Bool = false) -> String {
        let n = max(0, Int(seconds))
        let base = n >= 3600 ? String(format:"%d:%02d:%02d", n/3600, n/60%60, n%60) : String(format:"%02d:%02d", n/60, n%60)
        return tenths ? base + String(format:".%d", Int(max(0,seconds)*10)%10) : base
    }
    static func length(_ t: Double) -> String {
        let n = Int(t)
        if n >= 3600 { return tr("\(n/3600) 小时 \(n/60%60) 分","\(n/3600) h \(n/60%60) min") }
        if n >= 60 { return tr("\(n/60) 分 \(n%60) 秒","\(n/60) min \(n%60) s") }
        if t > 0 && n == 0 { return tr("<1 秒","<1 s") }
        return tr("\(n) 秒","\(n) s")
    }
    static func date(_ d: Date, _ pattern: String = "M月d日") -> String {
        let f = DateFormatter()
        f.locale = UIStrings.locale
        let englishTemplates = ["M月d日":"MMM d","M月":"MMM","yyyy年M月d日  EEEE":"EEEE, MMM d, yyyy",
                                "M月d日  HH:mm:ss":"MMM d  HH:mm:ss","yyyy年M月d日  HH:mm":"MMM d, yyyy  HH:mm",
                                "yyyy年M月d日":"MMM d, yyyy","M月d日 EEEE":"EEE, MMM d","M月d日 E":"EEE, MMM d"]
        f.dateFormat = UIStrings.english ? englishTemplates[pattern] ?? pattern : pattern
        return f.string(from: d)
    }
}

struct TempoPoint:Codable,Equatable {
    var time:Double
    var bpm:Double
}

struct TempoConfig:Codable,Equatable {
    /// 0 asks for automatic subdivision. The reference only disambiguates estimates.
    var subdivision:Int=0
    var reference:Int=0
}

struct TempoRecord:Codable,Equatable {
    var config:TempoConfig
    var points:[TempoPoint]
    var valid:Bool {
        guard (0...4).contains(config.subdivision),config.reference==0 || (30...240).contains(config.reference) else { return false }
        var last = -1.0
        for p in points {
            guard p.time>=0,p.time>last,p.time<1e8,(30...240).contains(p.bpm) else { return false }
            last=p.time
        }
        return true
    }
}

/// The choice is read before the first window, and the application posts a
/// change notification to refresh its menu and views without reopening a file.
enum UIStrings {
    static let preference = "KeyTrace.language"
    static let didChange = Notification.Name("KeyTrace.languageChanged")
    static func usesEnglish(_ identifier:String) -> Bool {
        !identifier.lowercased().hasPrefix("zh")
    }
    static var english = usesEnglish(UserDefaults.standard.string(forKey:preference)
                                     ?? Locale.preferredLanguages.first ?? "en")
    static var locale:Locale { Locale(identifier:english ? "en_US" : "zh_CN") }
    static func choose(english value:Bool) {
        english=value
        UserDefaults.standard.set(value ? "en":"zh-Hans", forKey:preference)
        NotificationCenter.default.post(name:didChange,object:nil)
    }
}

@inline(__always) func tr(_ zh:String,_ en:String)->String {
    UIStrings.english ? en:zh
}
