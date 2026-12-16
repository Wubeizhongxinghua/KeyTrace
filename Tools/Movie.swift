// Run from KeyTrace with ffmpeg on PATH:
// mkdir -p .build
// xcrun swiftc -sdk "$(xcrun --show-sdk-path)" -swift-version 5 -target "$(uname -m)-apple-macosx15.0" -O Sources/{Models,Example,Roll,Transport,Sound,Bounce}.swift Tools/Movie.swift -o .build/Movie && .build/Movie
import SwiftUI
import AppKit

/// Offscreen preview of the built-in piece. No session, MIDI device, or recording store.
@main struct Movie {
    enum Failure: Error { case bitmap, encoder(Int32) }

    @MainActor static func main() throws {
        let files = FileManager.default
        let temp = files.temporaryDirectory.appendingPathComponent("KeyTraceMovie-\(UUID())")
        try files.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: temp) }
        let audio = temp.appendingPathComponent("example.m4a")
        let video = temp.appendingPathComponent("preview.mp4")

        // Stop between phrases, after the final release at 12.115 s.
        let gallery=CommandLine.arguments.contains("--effects")
        let end = gallery ? 32.2 : 12.15
        let duration = end + 1.5  // Bounce renders the release and fade.
        let events = Example.events.filter { $0.time <= end }
        let notes = RollSequence.build(events, duration: end)
        try Bounce.render(events: events, duration: end, to: audio) { _ in true }

        let width = 1440, height = 720, fps = gallery ? 30 : 60
        let frames = Int((duration * Double(fps)).rounded())
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: format), let pixels = context.data else { throw Failure.bitmap }

        let pipe = Pipe()
        let encoder = Process()
        encoder.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        encoder.arguments = [
            "ffmpeg", "-nostdin", "-v", "error", "-f", "rawvideo", "-pixel_format", "bgra",
            "-video_size", "\(width)x\(height)", "-framerate", "\(fps)", "-i", "pipe:0", "-i", audio.path,
            "-c:v", "libx264", "-crf", "15", "-preset", "fast", "-pix_fmt", "yuv420p",
            "-vf", "scale=out_color_matrix=bt709", "-colorspace", "bt709", "-color_primaries", "bt709",
            "-color_trc", "bt709",
            // The example peaks near -20 dBFS on macOS. Preserve its dynamics and fade.
            "-af", "volume=16dB,alimiter=limit=0.79:level=0:latency=1,afade=t=out:st=\(end):d=1.5",
            "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", video.path
        ]
        encoder.standardInput = pipe
        try encoder.run()
        do {
            defer {
                try? pipe.fileHandleForWriting.close()
                encoder.waitUntilExit()
            }
            for frame in 0..<frames {
                try autoreleasepool {
                    let second=Double(frame)/Double(fps)
                    let preset=gallery ? RollStyle(min(7,Int(second/4))) : .aurora
                    let roll = RollView(notes: notes, time: Double(frame) / Double(fps), duration: duration,
                                        live: false, style: preset.rawValue, horizon: 4, onKey: { _, _ in })
                        .frame(width: bounds.width, height: bounds.height)
                        .overlay(alignment: .topLeading) {
                            HStack(spacing:8) {
                                Text(gallery ? "琴迹  ·  "+preset.name : "琴迹 · 示例演奏")
                                    .font(.system(size: 19, weight: .medium)).tracking(1.5)
                                if gallery {
                                    Spacer()
                                    Text("轻  1")
                                    ForEach([1,22,43,64,85,106,127],id: \.self) { value in
                                        RoundedRectangle(cornerRadius:2)
                                            .fill(VelocityPalette.color(preset,60,value))
                                            .frame(width:16,height:13)
                                    }
                                    Text("127  重")
                                }
                            }.font(.system(size:15,weight:.medium)).foregroundStyle(preset.text.opacity(0.86)).padding(26)
                        }
                    let renderer = ImageRenderer(content: roll)
                    renderer.isOpaque = true
                    renderer.render { _, draw in
                        context.saveGState()
                        draw(context)
                        context.restoreGState()
                    }
                    try pipe.fileHandleForWriting.write(contentsOf:
                        Data(bytesNoCopy: pixels, count: height * context.bytesPerRow, deallocator: .none))
                }
            }
        }
        guard encoder.terminationStatus == 0 else { throw Failure.encoder(encoder.terminationStatus) }
        let target = URL(fileURLWithPath: gallery ? "Preview/琴迹特效.mp4" : "Preview/琴迹演示.mp4")
        try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if files.fileExists(atPath: target.path) {
            _ = try files.replaceItemAt(target, withItemAt: video)
        } else {
            try files.moveItem(at: video, to: target)
        }
        print("\(target.path) · \(width)×\(height) · \(frames) frames · \(fps) fps · \(notes.count) notes")
    }
}
