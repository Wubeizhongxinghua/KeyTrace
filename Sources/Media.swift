import Foundation
import AVFoundation

enum MediaError: LocalizedError {
    case microphone, write, invalid
    var errorDescription: String? {
        switch self {
        case .microphone: return tr("需要在「系统设置 → 隐私与安全性 → 麦克风」中允许琴迹使用麦克风，也可以关闭现场收音后单独录 MIDI。","Allow KeyTrace in System Settings → Privacy & Security → Microphone, or turn off the mic to record MIDI only.")
        case .write: return tr("无法开始收音，请检查系统输入设备和磁盘空间。","Could not record audio. Check your input device and free disk space.")
        case .invalid: return tr("MIDI 事件的顺序或范围无效。","Invalid MIDI event order or range.")
        }
    }
}

final class MicCapture:NSObject, AVAudioRecorderDelegate {
    private var recorder: AVAudioRecorder?
    var onFailure: ((String)->Void)?
    static func request(_ completion:@escaping (Bool)->Void) {
        AVCaptureDevice.requestAccess(for:.audio) { ok in DispatchQueue.main.async { completion(ok) } }
    }
    func start(_ url:URL) throws {
        guard AVCaptureDevice.authorizationStatus(for:.audio) == .authorized else { throw MediaError.microphone }
        let r = try AVAudioRecorder(url:url,settings:[
            AVFormatIDKey:kAudioFormatMPEG4AAC, AVSampleRateKey:44100,
            AVNumberOfChannelsKey:1, AVEncoderBitRateKey:160000
        ])
        r.delegate = self
        guard r.prepareToRecord(), r.record() else { throw MediaError.write }
        recorder = r
    }
    func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder,error:Error?) {
        onFailure?(error?.localizedDescription ?? tr("现场录音编码失败。","Could not encode microphone audio."))
    }
    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder,successfully flag:Bool) {
        if !flag { onFailure?(tr("现场收音意外中断，MIDI 仍在记录。","Microphone recording stopped unexpectedly. MIDI capture continues.")) }
    }
    func stop() -> Double? {
        guard let r = recorder else { return nil }
        let duration = r.currentTime
        r.stop()
        recorder = nil
        return duration
    }
}

/// Standard MIDI file, type 0. The tempo map shares one timeline with the original events.
enum MIDIFile {
    private static func vlq(_ n:Int) -> [UInt8] {
        var v = n
        var out = [UInt8(n & 127)]
        while v > 127 {
            v >>= 7
            out.insert(UInt8(v & 127)|128,at:0)
        }
        return out
    }
    static func encode(_ events:[PianoEvent], duration:Double,
                       tempo:[TempoPoint] = [], reference:Int = 0) throws -> Data {
        guard (0..<1e8).contains(duration), (tempo.last?.time ?? 0) <= duration,
              TempoRecord(config: .init(reference:reference), points:tempo).valid else { throw MediaError.invalid }

        // Keep the original millisecond format for takes without tempo information.
        // 2048 PPQ keeps each tick below 1 ms even at 30 BPM, and the beat
        // fractions remain exact when AudioToolbox reads note times as Float.
        let ppq = tempo.isEmpty && reference == 0 ? 1000 : 2048
        func micros(_ bpm:Double) -> Int { Int((60_000_000 / bpm).rounded()) }
        var period = micros(tempo.first?.bpm ?? Double(reference == 0 ? 60 : reference))
        var bytes = [UInt8]()
        var last = 0
        var previous = 0.0
        var anchorTick = 0
        var anchorTime = 0.0
        var next = 1 // The first estimate sets the starting tempo at tick zero.
        var ticksPerSecond:Double { Double(ppq) * 1_000_000 / Double(period) }
        func writeTempo() {
            bytes += [0xff, 0x51, 3, UInt8(period >> 16), UInt8((period >> 8) & 255), UInt8(period & 255)]
        }
        func delta(to time:Double) throws {
            // Keep simultaneous notes and controls on the tempo change's own tick,
            // even when the next segment has a much finer time resolution.
            if time == previous { bytes.append(0); return }
            let tick = max(anchorTick, Int((Double(anchorTick) + (time - anchorTime) * ticksPerSecond).rounded()))
            guard tick >= last, tick - last <= 0x0fffffff else { throw MediaError.invalid }
            bytes += vlq(tick - last)
            last = tick
            previous = time
        }
        func advance(to time:Double) throws {
            while next < tempo.count, tempo[next].time <= time {
                let point = tempo[next]
                next += 1
                let newPeriod = micros(point.bpm)
                guard newPeriod != period else { continue }
                try delta(to:point.time)
                // Anchor at the instant a reader actually reaches the rounded tick.
                // This carries the residual into the next segment instead of losing it.
                anchorTime += Double(last - anchorTick) / ticksPerSecond
                anchorTick = last
                period = newPeriod
                writeTempo()
            }
            try delta(to:time)
        }

        bytes.append(0)
        writeTempo()
        var active = PlayState()
        for e in events {
            guard e.time >= previous, e.time < 1e8,
                  (128...239).contains(e.status), (0...127).contains(e.data1),
                  (0...127).contains(e.data2) else { throw MediaError.invalid }
            try advance(to:e.time)
            bytes += [UInt8(e.status),UInt8(e.data1)]
            if e.kind != 0xC0 && e.kind != 0xD0 { bytes.append(UInt8(e.data2)) }
            active.apply(e)
        }
        try advance(to:max(previous,duration))
        for id in active.keys.keys.sorted() { bytes += [UInt8(128+id/128),UInt8(id%128),0,0] }
        for id in active.pedals.keys.sorted() { bytes += [UInt8(176+id/128),UInt8(id%128),0,0] }
        bytes += [255,47,0]
        guard let count = UInt32(exactly:bytes.count) else { throw MediaError.invalid }
        var result = Data("MThd".utf8)
        result.append(contentsOf:[0,0,0,6,0,0,0,1,UInt8(ppq >> 8),UInt8(ppq & 255)])
        result.append(Data("MTrk".utf8))
        withUnsafeBytes(of:count.bigEndian) { result.append(contentsOf:$0) }
        result.append(contentsOf:bytes)
        return result
    }
}
