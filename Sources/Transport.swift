import Foundation
import Combine
import AVFoundation

enum Timebase {
    static var now: Double { ProcessInfo.processInfo.systemUptime }
}

/// Physical key durations stay independent of the damper pedal.
struct RollSequence {
    private(set) var notes: [RollNote] = []
    private var down: [Int:Int] = [:]
    mutating func feed(_ e: PianoEvent) {
        guard e.isOn || e.isOff else { return }
        if let i = down.removeValue(forKey:e.keyID) {
            notes[i].end = max(notes[i].start + 0.025, e.time)
        }
        if e.isOn {
            down[e.keyID] = notes.count
            notes.append(RollNote(pitch:e.data1,velocity:e.data2,start:e.time,end:.infinity))
        }
    }
    mutating func prune(before t:Double) {
        guard notes.count > 64, notes.contains(where: { $0.end < t }) else { return }
        let ids = Dictionary(uniqueKeysWithValues:down.map { ($0.value, $0.key) })
        var keep: [RollNote] = []
        down.removeAll(keepingCapacity:true)
        for (i,n) in notes.enumerated() where n.end >= t {
            if let id = ids[i] { down[id] = keep.count }
            keep.append(n)
        }
        notes = keep
    }
    mutating func close(at t:Double) {
        for i in down.values { notes[i].end = max(notes[i].start + 0.025, t) }
        down.removeAll()
    }
    static func build(_ events:[PianoEvent], duration:Double) -> [RollNote] {
        var result = Self()
        events.forEach { result.feed($0) }
        result.close(at:duration)
        return result.notes
    }
}

/// Reconstruct only keys and dampers which should still sound at a seek target.
struct PlayState {
    var keys:[Int:PianoEvent] = [:]
    var sustained:[Int:PianoEvent] = [:]
    var pedals:[Int:PianoEvent] = [:]
    private var sostenuto = Set<Int>()

    private func damperDown(_ channel:Int) -> Bool {
        (pedals[channel*128+64]?.data2 ?? 0) >= 64
    }

    mutating func apply(_ e:PianoEvent) {
        if e.isOn {
            sostenuto.remove(e.keyID)
            sustained[e.keyID] = nil
            keys[e.keyID] = e
        } else if e.isOff, let onset = keys.removeValue(forKey:e.keyID) {
            if damperDown(e.channel) || sostenuto.contains(e.keyID) { sustained[e.keyID] = onset }
        } else if e.pedal {
            let wasDown = (pedals[e.keyID]?.data2 ?? 0) >= 64
            let down = e.data2 >= 64
            pedals[e.keyID] = e.data2 > 0 ? e : nil
            guard e.data1 != 67, down != wasDown else { return }
            if e.data1 == 66 {
                if down {
                    for key in keys.values where key.channel == e.channel { sostenuto.insert(key.keyID) }
                } else {
                    sostenuto = sostenuto.filter { $0 / 128 != e.channel }
                }
            }
            if !down && !damperDown(e.channel) {
                sustained = sustained.filter { $0.value.channel != e.channel || sostenuto.contains($0.key) }
            }
        }
    }
    func restore(_ send:(PianoEvent)->Void) {
        // Recreate the keys held at the CC66 edge before sounding later notes.
        let controls = pedals.values.sorted { $0.keyID < $1.keyID }
        let notes = (Array(keys.values) + Array(sustained.values)).sorted { $0.keyID < $1.keyID }
        for e in controls where e.data1 != 66 { send(e) }
        for e in notes where sostenuto.contains(e.keyID) { send(e) }
        for e in controls where e.data1 == 66 { send(e) }
        for e in notes where !sostenuto.contains(e.keyID) { send(e) }
        for e in notes where sustained[e.keyID] != nil {
            send(PianoEvent(time:e.time,status:0x80|e.channel,data1:e.data1,data2:0))
        }
    }
}

final class Transport: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var offset = 0.0
    @Published private(set) var rate = 1.0
    @Published private(set) var useAudio = false
    @Published private(set) var take: Take?
    @Published var volume:Float = 0.7 {
        didSet { sound.volume = volume; player?.volume = volume }
    }
    var onError: ((String)->Void)?
    private(set) var notes:[RollNote] = []
    private(set) var events:[PianoEvent] = []
    private let sound = PianoSound()
    private var player:AVAudioPlayer?
    private var timer:Timer?
    private var origin = 0.0
    private var cursor = 0
    var duration:Double { take?.duration ?? 0 }
    var hasAudio:Bool { player != nil }
    var position:Double {
        if !running { return offset }
        if useAudio, let player, player.isPlaying { return min(duration,player.currentTime) }
        return min(duration,offset + max(0,Timebase.now-origin)*rate)
    }
    func load(_ take:Take?, events:[PianoEvent]=[], audio:URL?=nil) {
        pause()
        offset = 0
        player = nil
        useAudio = false
        self.events = events
        notes = RollSequence.build(events,duration:take?.duration ?? 0)
        if let url=audio {
            do {
                let p = try AVAudioPlayer(contentsOf:url)
                p.enableRate = true
                p.volume = volume
                player = p
                if let take, take.noteCount > 0 && p.duration + 0.35 < take.duration {
                    onError?(tr("现场录音提前结束，已选用完整 MIDI。现场声音仍可单独导出。","Audio ends early. Using the full MIDI track. You can still export the audio separately."))
                    player = nil
                } else { useAudio = true }
            } catch { onError?(tr("现场录音无法读取，已切换到 MIDI。\(error.localizedDescription)","Could not read audio. Switched to MIDI. \(error.localizedDescription)")) }
        }
        self.take = take
    }
    func updateMetadata(_ value: Take) { if value.id == take?.id { take = value } }
    func play() {
        guard !running, duration > 0 else { return }
        if offset >= duration - 0.001 { offset = 0 }
        if useAudio, let p = player {
            p.currentTime = offset
            p.rate = Float(rate)
            guard p.play() else { onError?(tr("无法播放现场录音，请切换到 MIDI。","Could not play the audio. Choose MIDI playback.")); return }
        } else {
            do { try sound.prepare() }
            catch { onError?(tr("钢琴音源无法启动。\(error.localizedDescription)","Could not start piano playback. \(error.localizedDescription)")); return }
            sound.volume = volume
            cursor = 0
            var state = PlayState()
            while cursor < events.count && events[cursor].time < offset {
                state.apply(events[cursor])
                cursor += 1
            }
            state.restore(sound.send)
        }
        origin = Timebase.now
        running = true
        tick()
        guard running else { return }
        let next = Timer(timeInterval:0.005,repeats:true) { [weak self] _ in self?.tick() }
        timer = next
        RunLoop.main.add(next, forMode:.common)
    }
    private func tick() {
        guard running else { return }
        let t = position
        if !useAudio {
            while cursor < events.count && events[cursor].time <= t {
                sound.send(events[cursor])
                cursor += 1
            }
        }
        if t >= duration || (useAudio && player?.isPlaying == false) {
            pause()
            offset = duration
        }
    }
    func pause() {
        let t = position
        timer?.invalidate()
        timer = nil
        if running {
            player?.pause()
            if !useAudio { sound.silence() }
            running = false
            offset = t
        }
    }
    func seek(_ to:Double) {
        let resume = running
        pause()
        offset = min(duration,max(0,to))
        if resume && offset < duration { play() }
    }
    func setSpeed(_ value:Double) {
        let resume = running
        pause()
        rate = value
        if resume { play() }
    }
    func setAudio(_ flag:Bool) {
        let resume = running
        pause()
        useAudio = flag && hasAudio
        if resume { play() }
    }
}
