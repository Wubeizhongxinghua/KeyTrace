import Foundation
import Darwin

@main
struct LedgerTests {
    static func main() throws {
        let args = CommandLine.arguments
        let writing = args.count == 3 && args[1] == "--simulate-interruption"
        let folder = writing ? URL(fileURLWithPath: args[2]) : FileManager.default.temporaryDirectory
            .appendingPathComponent("KeyTrace-LedgerTests-\(UUID().uuidString)", isDirectory: true)
        defer { if !writing { try? FileManager.default.removeItem(at: folder) } }

        let calendar = Calendar.current
        let midnight = calendar.date(from: DateComponents(year: 2026, month: 3, day: 9))!
        let previous = calendar.startOfDay(for: midnight.addingTimeInterval(-1))
        let c = PianoEvent(time: 0, status: 0x90, data1: 60, data2: 72)
        let e = PianoEvent(time: 0, status: 0x92, data1: 64, data2: 127)
        let pedal = PianoEvent(time: 0.25, status: 0xB0, data1: 64, data2: 127)
        let zero = PianoEvent(time: 0.5, status: 0x90, data1: 60, data2: 0)
        let off = PianoEvent(time: 1, status: 0x82, data1: 64, data2: 40)
        let low = PianoEvent(time: 2, status: 0x9F, data1: 0, data2: 1)
        let high = PianoEvent(time: 3, status: 0x90, data1: 127, data2: 64)
        let expected = [c, e, pedal, zero, off, low, high]
        let id = "take-'🎹'"

        if writing {
            let ledger = try Ledger(directory: folder)
            @discardableResult
            func play(_ event: PianoEvent, _ t: Double) throws -> [Date: DayStats] {
                try ledger.ingest(event, at: midnight.addingTimeInterval(t), idle: 5)
            }
            try check(play(off, -4).isEmpty)
            try check(play(pedal, -3).isEmpty)
            try play(c, -2)
            try play(e, -2)
            try play(zero, -1.5)
            let split = try play(off, 1)
            try check(split.count == 2 && split[previous]?.seconds == 2 && split[midnight]?.seconds == 1)
            try check(split[previous]?.total == 2 && split[midnight]?.total == 0)
            try check(split[previous]?.counts[60] == 1 && split[previous]?.sums[64] == 127)
            try check(split[previous]?.histogram[72] == 1 && split[previous]?.histogram[127] == 1)
            try check(split[previous]?.histogram.reduce(0, +) == 2)

            try play(pedal, 5)
            let gap = try play(low, 9)
            try check(gap.count == 1 && gap[midnight]?.seconds == 1)
            try play(high, 14)
            ledger.finishSession()
            try play(c, 15)
            try play(zero, 15.5)
            try play(PianoEvent(time: 800, status: 0x91, data1: 60, data2: 64), 16)
            try check(play(PianoEvent(time: 0, status: 0x90, data1: 128, data2: 100), 16).isEmpty)
            try check(play(PianoEvent(time: 0, status: 0x90, data1: 60, data2: 128), 16).isEmpty)
            let today = try ledger.allDays()[midnight]!
            try check(today.seconds == 7 && today.total == 4)
            try check(today.counts[0] == 1 && today.counts[127] == 1 && today.mean(at: 60) == 68)
            try check(today.histogram[64] == 2 && today.histogram[0] == 0)
            try check(ledger.takes().isEmpty)

            try ledger.begin(id: id, title: "试奏 'A'", created: midnight)
            try ledger.append([c, e, pedal], to: id)
            let reader = try Ledger(directory: folder)
            try check(reader.events(for: id) == [c, e, pedal])
            try check(reader.allDays()[midnight] == today)
            try ledger.append([zero, off, low, high], to: id)
            // Terminate before finish(), bypassing both connections' sqlite3_close.
            withExtendedLifetime((ledger, reader)) { _exit(0) }
        }

        let writer = Process()
        writer.executableURL = URL(fileURLWithPath: args[0])
        writer.arguments = ["--simulate-interruption", folder.path]
        var env=ProcessInfo.processInfo.environment
        env["TZ"] = calendar.timeZone.identifier == "Asia/Tokyo" ? "America/New_York" : "Asia/Tokyo"
        writer.environment = env
        var recordingCalendar = calendar
        recordingCalendar.timeZone = TimeZone(identifier:env["TZ"]!)!
        let recordedAt = recordingCalendar.date(from:DateComponents(year:2026,month:3,day:9))!
        try writer.run()
        writer.waitUntilExit()
        try check(writer.terminationReason == .exit && writer.terminationStatus == 0)

        do {
            let ledger = try Ledger(directory: folder)
            let days = try ledger.allDays()
            try check(days.count == 2 && days[midnight]?.seconds == 7)
            try check(ledger.events(for: id) == expected)
            let recovered = Take(id: id, title: "试奏 'A'", created: recordedAt,
                                 duration: 3, noteCount: 4, hasAudio: false)
            try check(ledger.takes() == [recovered])
            do {
                var invalid = c
                invalid.time = .nan
                try ledger.append([c, invalid], to: id)
                preconditionFailure("Invalid batch accepted")
            } catch {}
            try check(ledger.events(for: id) == expected)
            try check(ledger.takes() == [recovered])
            try ledger.finish(id: id, duration: 4.25, hasAudio: true)
            try ledger.rename(id: id, title: "新名字 🎹")
            try ledger.begin(id: "two", title: "二", created: recordedAt.addingTimeInterval(1))
            try ledger.append([high], to: "two")
            try check(ledger.takes().map(\.id) == ["two", id])
            try check(ledger.allDays() == days)
        }

        let ledger = try Ledger(directory: folder)
        let saved = try ledger.takes().last!
        try check(saved.title == "新名字 🎹" && saved.hasAudio && saved.duration == 4.25)
        let days = try ledger.allDays()
        try ledger.delete(id: id)
        try check(ledger.events(for: id).isEmpty)
        try check(ledger.events(for: "two") == [high])
        try check(ledger.takes().map(\.id) == ["two"])
        try check(ledger.allDays() == days)
        print("PASS Ledger · timing, midnight, time zone change, velocities, process interruption, rollback, rename and deletion")
    }

    static func check(_ condition: @autoclosure () throws -> Bool, line: UInt = #line) throws {
        let passed = try condition()
        precondition(passed, "Ledger test failed at line \(line)")
    }
}
