import AVFoundation

private struct Failure: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

private func check(_ condition: Bool, _ message: String) throws {
    if !condition { throw Failure(message) }
}

@main
enum BounceTests {
    static func main() async {
        do {
            try await Task.detached { try verify() }.value
        } catch {
            print("FAIL \(error)")
            exit(1)
        }
    }

    static func verify() throws {
        try check(!Thread.isMainThread, "Expected background rendering")
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let output = temp.appendingPathComponent("piano.m4a")
        let events = [
            PianoEvent(time: 0.213, status: 0x90, data1: 60, data2: 35),
            PianoEvent(time: 0.351, status: 0x80, data1: 60, data2: 0),
            PianoEvent(time: 1.213, status: 0x90, data1: 60, data2: 110),
            PianoEvent(time: 1.351, status: 0x90, data1: 60, data2: 0),
            PianoEvent(time: 2.2, status: 0xB0, data1: 64, data2: 127),
            PianoEvent(time: 2.213, status: 0x90, data1: 60, data2: 110),
            PianoEvent(time: 2.351, status: 0x80, data1: 60, data2: 0),
            PianoEvent(time: 3.0, status: 0xB0, data1: 64, data2: 0),
            PianoEvent(time: 10.25, status: 0x92, data1: 57, data2: 110)
        ]
        var previous = -1.0
        var count = 0
        try Bounce.render(events: events, duration: 10.5, to: output) { fraction in
            guard (0...1).contains(fraction), fraction > previous,
                  count != 0 || fraction == 0 else { return false }
            previous = fraction
            count += 1
            return true
        }
        try check(count > 2 && previous == 1, "Incomplete progress")
        let file = try AVAudioFile(forReading: output)
        let format = file.processingFormat
        let duration = Double(file.length) / format.sampleRate
        try check(file.fileFormat.streamDescription.pointee.mFormatID == kAudioFormatMPEG4AAC
                  && format.channelCount == 2, "Expected stereo AAC")
        try check(abs(duration - 12.0) < 0.06, "Unexpected duration \(duration)")

        func peak(_ start: Double, _ length: Double = 0.1) throws -> Float {
            let frames = AVAudioFrameCount(length * format.sampleRate)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
                throw Failure("No PCM buffer")
            }
            file.framePosition = AVAudioFramePosition(start * format.sampleRate)
            try file.read(into: buffer, frameCount: frames)
            guard let samples = buffer.floatChannelData, buffer.frameLength == frames else {
                throw Failure("Short read")
            }
            var level: Float = 0
            for c in 0..<Int(format.channelCount) {
                for value in UnsafeBufferPointer(start: samples[c], count: Int(frames)) {
                    level = max(level, abs(value))
                }
            }
            return level
        }
        let soft = try peak(0.23), loud = try peak(1.23)
        let released = try peak(1.78), sustained = try peak(2.78)
        let tail = try peak(10.51), finish = try peak(11.97, 0.02)
        try check(try peak(0.0) < 0.0001 && soft > 0.0001 && loud > soft * 1.5, "Velocity")
        try check(sustained > max(0.0001, released * 2), "Damper pedal \(released) vs \(sustained)")
        try check(try peak(10.1) < 0.0001 && peak(10.27) > 0.001, "Long rest or final onset")
        try check(tail > 0.0001 && finish < tail * 0.05, "Release tail \(tail) vs \(finish)")
        print("PASS stereo AAC \(duration)s, velocity \(soft)/\(loud), pedal \(released)/\(sustained), tail \(tail)/\(finish)")

        let partial = temp.appendingPathComponent("cancelled.m4a")
        var cancelledAt = 0.0
        do {
            try Bounce.render(events: events, duration: 3600, to: partial) { fraction in
                cancelledAt = fraction
                return fraction == 0
            }
            throw Failure("Export ignored cancellation")
        } catch is CancellationError {
            try check(cancelledAt > 0 && cancelledAt < 0.01, "Late cancellation")
            print("PASS cancellation at \(cancelledAt)")
        }
    }
}
