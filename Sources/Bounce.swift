import AVFoundation

/// Synchronous offline export. The caller owns the temporary file, including on cancellation.
enum Bounce {
    private enum Failure: LocalizedError {
        case invalid, render
        var errorDescription: String? {
            switch self {
            case .invalid: return tr("录音时长或 MIDI 事件无效。","Invalid recording duration or MIDI event.")
            case .render: return tr("无法离线合成钢琴音频。","Could not render piano audio offline.")
            }
        }
    }

    static func render(events: [PianoEvent], duration: Double, to destination: URL,
                       progress: (Double) -> Bool) throws {
        guard progress(0) else { throw CancellationError() }
        guard duration.isFinite, duration >= 0, duration < 1e8 else { throw Failure.invalid }
        let rate = 44100.0
        let chunk: AVAudioFrameCount = 4096
        let end = max(duration, events.last?.time ?? 0)
        guard end.isFinite, end < 1e8 else { throw Failure.invalid }
        let lastFrame = Int64((end * rate).rounded())
        let total = lastFrame + Int64(1.5 * rate)
        let fade = Int64(rate * 0.1)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else {
            throw Failure.render
        }
        let engine = AVAudioEngine()
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: chunk)
        let sound = PianoSound(engine: engine)
        defer { engine.stop() }
        try sound.prepare()
        let file = try AVAudioFile(forWriting: destination, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192000
        ])
        defer { file.close() }

        var written: Int64 = 0
        var lastReport: Int64 = 0
        let interval = min(Int64(rate), total / 400)
        func write(until boundary: Int64) throws {
            var retries = 0
            while written < boundary {
                let count = AVAudioFrameCount(min(Int64(chunk), boundary - written))
                let status = try engine.renderOffline(count, to: buffer)
                if status == .cannotDoInCurrentContext, retries < 8 {
                    retries += 1
                    continue
                }
                guard status == .success, buffer.frameLength == count else { throw Failure.render }
                retries = 0
                // Fade the last 100 ms of residual reverb to avoid a hard cut.
                if written + Int64(count) > total - fade, let samples = buffer.floatChannelData {
                    for i in Int(max(0, total - fade - written))..<Int(count) {
                        let gain = Float(total - written - Int64(i) - 1) / Float(fade)
                        for c in 0..<Int(format.channelCount) { samples[c][i] *= gain }
                    }
                }
                try file.write(from: buffer)
                written += Int64(count)
                if written < total, written - lastReport >= interval {
                    guard progress(Double(written) / Double(total)) else { throw CancellationError() }
                    lastReport = written
                }
            }
        }

        // Round absolute times once so tiny note gaps never accumulate timing error.
        var previous = 0.0
        for event in events {
            guard event.time.isFinite, event.time >= previous, event.time <= end,
                  (128...239).contains(event.status), (0...127).contains(event.data1),
                  (0...127).contains(event.data2) else { throw Failure.invalid }
            try write(until: Int64((event.time * rate).rounded()))
            sound.send(event)
            previous = event.time
        }
        try write(until: lastFrame)
        // Let the instrument release held keys and sustained notes naturally.
        for channel in 0..<16 {
            for control in [64, 66, 67, 123] {
                sound.send(PianoEvent(time: end, status: 0xB0 | channel, data1: control, data2: 0))
            }
        }
        try write(until: total)
        guard progress(1) else { throw CancellationError() }
    }
}
