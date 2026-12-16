import AudioToolbox
import AVFAudio
import Foundation

/// Local playback only. The synth has no MIDI output connection or virtual endpoint.
final class PianoSound {
    private let engine: AVAudioEngine
    private var synth: AVAudioUnitMIDIInstrument?
    private var muted = true
    var volume: Float = 0.8 {
        didSet {
            volume = volume.isFinite ? min(1, max(0, volume)) : 0
            if !muted { engine.mainMixerNode.outputVolume = volume }
        }
    }

    init(engine: AVAudioEngine = AVAudioEngine()) {
        self.engine = engine
    }

    func prepare() throws {
        if synth == nil {
            var description = AudioComponentDescription(
                componentType: kAudioUnitType_MusicDevice,
                componentSubType: kAudioUnitSubType_DLSSynth,
                componentManufacturer: kAudioUnitManufacturer_Apple,
                componentFlags: 0, componentFlagsMask: 0)
            guard AudioComponentFindNext(nil, &description) != nil else {
                throw NSError(domain: "KeyTrace", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: tr("无法找到 macOS 系统钢琴音源","The macOS piano instrument is unavailable.")
                ])
            }
            let piano = AVAudioUnitMIDIInstrument(audioComponentDescription: description)
            engine.attach(piano)
            engine.connect(piano, to: engine.mainMixerNode, format: nil)
            engine.mainMixerNode.outputVolume = 0
            synth = piano
        }
        guard !engine.isRunning, let synth else { return }
        engine.prepare()
        try engine.start()
        for ch in UInt8(0)..<16 {
            // General MIDI melodic bank, program 0 (acoustic grand piano).
            synth.sendProgramChange(0, bankMSB: 0x79, bankLSB: 0, onChannel: ch)
        }
    }

    func send(_ e: PianoEvent) {
        guard let synth, (0...127).contains(e.data1), (0...127).contains(e.data2) else { return }
        if !engine.isRunning { try? prepare() } // e.g. the system changed audio outputs
        let ch = UInt8(e.channel)
        if e.isOn {
            if muted {
                muted = false
                engine.mainMixerNode.outputVolume = volume
            }
            synth.startNote(UInt8(e.data1), withVelocity: UInt8(e.data2), onChannel: ch)
        } else if e.isOff {
            synth.stopNote(UInt8(e.data1), onChannel: ch)
        } else if e.pedal || (e.kind == 0xB0 && [120, 121, 123].contains(e.data1)) {
            synth.sendController(UInt8(e.data1), withValue: UInt8(e.data2), onChannel: ch)
        }
    }

    func silence() {
        guard let synth else { return }
        muted = true
        engine.mainMixerNode.outputVolume = 0
        for ch in UInt8(0)..<16 {
            synth.sendController(120, withValue: 0, onChannel: ch) // all sound off
            synth.sendController(121, withValue: 0, onChannel: ch) // reset pedals
            synth.sendController(123, withValue: 0, onChannel: ch) // all notes off
        }
        synth.reset()
    }
}
