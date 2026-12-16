import Foundation
import AudioToolbox
import AVFoundation
@main enum MediaTests {
    static func main() throws {
        let events:[PianoEvent] = [
            .init(time:0,status:144,data1:60,data2:70),
            .init(time:0,status:144,data1:67,data2:110),
            .init(time:0.1,status:176,data1:64,data2:127),
            .init(time:1.25,status:144,data1:60,data2:0),
            .init(time:1.5,status:176,data1:64,data2:0),
            .init(time:2,status:128,data1:67,data2:32)
        ]
        var s = PlayState()
        for e in events.prefix(4) { s.apply(e) }
        var sent = [PianoEvent]()
        s.restore { sent.append($0) }
        precondition(sent.filter(\.isOn).count == 2 && sent.filter(\.isOff).count == 1 && sent.first?.pedal == true)
        s.apply(events[4])
        precondition(s.keys.count == 1 && s.sustained.isEmpty && s.pedals.isEmpty)
        let notes = RollSequence.build(events,duration:2)
        precondition(notes.count == 2 && notes.first?.end == 1.25 && notes.last?.end == 2)
        let encoded = try MIDIFile.encode(events,duration:2)
        var seq:MusicSequence?
        precondition(NewMusicSequence(&seq)==0)
        defer { DisposeMusicSequence(seq!) }
        precondition(MusicSequenceFileLoadData(seq!,encoded as CFData,.midiType,[])==0)
        var track:MusicTrack?
        precondition(MusicSequenceGetIndTrack(seq!,0,&track)==0)
        var len = MusicTimeStamp(0), size = UInt32(8)
        precondition(MusicTrackGetProperty(track!,kSequenceTrackProperty_TrackLength,&len,&size)==0)
        precondition(abs(len-2)<0.001)
        var example = DayStats()
        Example.stats(today:Date()).values.forEach { example.merge($0) }
        precondition(example.histogram.reduce(0,+)==example.total)
        var weighted = 0
        for i in 0..<128 { weighted += example.histogram[i] * i }
        precondition(weighted == example.sums.reduce(0,+))
        let player = Transport()
        player.load(Example.take,events:Example.events)
        precondition(player.notes.count == Example.take.noteCount)
        player.seek(15)
        precondition(player.position == 15)
        let audio=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".wav")
        defer { try? FileManager.default.removeItem(at:audio) }
        let format=AVAudioFormat(standardFormatWithSampleRate:44100,channels:1)!
        do {
            let file=try AVAudioFile(forWriting:audio,settings:format.settings)
            let silence=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:22050)!
            silence.frameLength=22050
            silence.floatChannelData![0].initialize(repeating:0,count:22050)
            try file.write(from:silence)
        }
        var message:String?
        player.onError = {message=$0}
        var short=Example.take
        short.hasAudio=true
        player.load(short,events:Example.events,audio:audio)
        precondition(!player.useAudio && message != nil)
        short.duration=0.5
        player.volume=0
        player.load(short,events:Array(events.prefix(3)),audio:audio)
        precondition(player.useAudio && player.hasAudio)
        player.setSpeed(0.75)
        player.play()
        RunLoop.main.run(until:Date().addingTimeInterval(0.18))
        precondition(player.running && player.position>0)
        player.pause()
        player.seek(0.24)
        precondition(!player.running && player.position==0.24)
        player.setAudio(false)
        player.play()
        RunLoop.main.run(until:Date().addingTimeInterval(0.5))
        precondition(!player.running && player.position==short.duration)
        print("PASS truncated audio fallback, local audio playback, seek/pause, 0.75x, MIDI ending")
        print("PASS seek, sustain, velocity zero, two notes, MIDI file read via AudioToolbox (\(len) beats), example histograms, notes=\(player.notes.count)")
    }
}
