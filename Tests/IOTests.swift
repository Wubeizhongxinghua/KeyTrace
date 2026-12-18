import AVFAudio
import CoreAudio
import CoreMIDI
import Foundation

private struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

private func check(_ ok: Bool, _ reason: String) throws {
    if !ok { throw Failure(reason) }
}

private func waitFor(_ reason: String, _ condition: () -> Bool) throws {
    let deadline = Date().addingTimeInterval(2)
    while !condition() {
        if Date() >= deadline { throw Failure("Timeout: " + reason) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
}

private final class VirtualSource {
    private(set) var endpoint: MIDIEndpointRef = 0
    private(set) var id: Int32 = 0
    private let canSend: Bool

    init(_ client: MIDIClientRef, _ name: String, discoveryOnly: Bool = false, uid: Int32? = nil) throws {
        canSend = !discoveryOnly
        try check(MIDISourceCreateWithProtocol(client, name as CFString, ._1_0, &endpoint) == noErr,
                  "Create virtual input")
        if canSend {
            try check(MIDIObjectSetIntegerProperty(endpoint, kMIDIPropertyPrivate, 1) == noErr,
                      "Hide input from other processes")
        }
        if let uid {
            try check(MIDIObjectSetIntegerProperty(endpoint, kMIDIPropertyUniqueID, uid) == noErr,
                      "Restore private input UID")
        }
        try check(MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyUniqueID, &id) == noErr,
                  "Read input ID")
    }

    func send(_ packets: [(MIDITimeStamp, [UInt32])]) throws {
        try check(canSend, "Only private sources may send test notes")
        var list = MIDIEventList()
        try withUnsafeMutablePointer(to: &list) { buffer in
            let capacity = MemoryLayout<MIDIEventList>.size
            let size = packets.reduce(8) { $0 + 12 + $1.1.count * 4 }
            try check(size <= capacity, "MIDI packet buffer overflow")
            var cursor = MIDIEventListInit(buffer, ._1_0)
            for (stamp, words) in packets {
                cursor = MIDIEventListAdd(buffer, capacity, cursor,
                                          stamp, words.count, words)
            }
            try check(MIDIReceivedEventList(endpoint, buffer) == noErr, "Virtual input delivery")
        }
    }

    func close() {
        if endpoint != 0 { MIDIEndpointDispose(endpoint) }
        endpoint = 0
    }

    deinit { close() }
}

@main
enum IOTests {
    static func main() {
        do {
            try midi()
            print("PASS CoreMIDI: USB/Bluetooth selection, hot plug, pause, UID reconnect, notes, pedals and timestamps")
            try audio()
        } catch {
            print("FAIL \(error)")
            exit(1)
        }
    }

    static func midi() throws {
        try check(MIDIHub.isPreferred("FP-40 MIDI蓝牙") && MIDIHub.isPreferred("FP-40 MIDI Bluetooth")
                  && MIDIHub.isPreferred("FP-40 MIDI") && !MIDIHub.isPreferred("Other MIDI"),
                  "Preferred input matching")

        var client: MIDIClientRef = 0
        try check(MIDIClientCreateWithBlock("KeyTrace IO Tests" as CFString, &client, nil) == noErr,
                  "Create virtual input client")
        defer { MIDIClientDispose(client) }
        try discovery(client)
        try selection(client)
        try privateEvents(client)
    }

    static func discovery(_ client: MIDIClientRef) throws {
        let hub = MIDIHub()
        var notifications = 0, errors: [String] = []
        var mainThread = true
        hub.onSources = { notifications += 1; mainThread = mainThread && Thread.isMainThread }
        hub.onError = { errors.append($0) }
        hub.start()
        defer { hub.stop() }
        try check(notifications > 0 && hub.isAutomatic, "Initial discovery")
        let usb = hub.sources.filter { $0.transport == .usb }
        if usb.count == 1 {
            try check(hub.selected == usb[0].id, "Select the only live USB MIDI source")
            print("PASS live USB MIDI source selected")
        } else if usb.isEmpty {
            print("SKIP live USB: no online USB MIDI source")
        }
        // Paired Bluetooth devices can still be inspected while powered down.
        for i in 0..<MIDIGetNumberOfDevices() {
            let device = MIDIGetDevice(i)
            for j in 0..<MIDIDeviceGetNumberOfEntities(device) {
                let entity = MIDIDeviceGetEntity(device, j)
                for k in 0..<MIDIEntityGetNumberOfSources(entity) {
                    let source = MIDIEntityGetSource(entity, k)
                    var name: Unmanaged<CFString>?
                    guard MIDIObjectGetStringProperty(source, kMIDIPropertyDisplayName, &name) == noErr,
                          let label = name?.takeRetainedValue() as String?,
                          label == "FP-40 MIDI蓝牙" else { continue }
                    try check(MIDIHub.isPreferred(label), "Registered Bluetooth piano name")
                    var offline: Int32 = 0, id: Int32 = 0
                    if MIDIObjectGetIntegerProperty(source, kMIDIPropertyOffline, &offline) == noErr,
                       offline != 0 {
                        try check(MIDIObjectGetIntegerProperty(source, kMIDIPropertyUniqueID, &id) == noErr
                                  && !hub.sources.contains { $0.id == id }, "Exclude offline piano")
                        print("PASS registered device: \(label) matches, offline endpoint excluded")
                    }
                }
            }
        }
        hub.select(nil)

        // Public discovery must work without manually refreshing. Never send via this endpoint.
        let probe = try VirtualSource(client, "KeyTrace Discovery", discoveryOnly: true)
        try waitFor("Detect input") { hub.sources.contains { $0.id == probe.id } }
        try check(hub.selected == nil, "Manual disconnect survives hot plug")
        hub.select(probe.id)
        try check(hub.selected == probe.id, "Select new input")
        probe.close()
        try waitFor("Detect unplug") { hub.selected == nil && !hub.sources.contains { $0.id == probe.id } }
        try check(mainThread && errors.isEmpty, "Discovery callbacks: \(errors)")
    }

    static func selection(_ client: MIDIClientRef) throws {
        typealias Device = MIDIHub.DeviceInfo
        let usb = Device(drivers: ["com.apple.AppleMIDIUSBDriver"])
        let bluetooth = Device(drivers: ["com.apple.AppleMIDIBluetoothDriver"])
        try check(usb.transport == .usb && bluetooth.transport == .bluetooth, "System drivers")
        try check(Device(drivers: ["vendor.BLEMIDIDriver"]).transport == .bluetooth,
                  "Vendor Bluetooth LE driver")
        try check(Device(drivers: ["vendor.USBMIDIDriver"]).transport == .usb
                  && Device(drivers: ["vendor.USBCableMIDI"]).transport == .usb
                  && Device(drivers: ["vendor.MIDI"], model: "USB MIDI Interface").transport == .usb,
                  "Vendor USB driver and hardware model")
        for driver in ["com.apple.AppleMIDIIACDriver", "com.apple.AppleMIDINetworkDriver"] {
            try check(Device(drivers: [driver], model: "USB MIDI").transport == .other,
                      "IAC and network devices are not USB")
        }

        let virtual = try VirtualSource(client, "USB FP-40 MIDI蓝牙")
        let plain = MIDIHub(enumerate: { [virtual.endpoint] })
        plain.start()
        try check(plain.sources.first?.transport == .other && plain.selected == nil,
                  "A virtual source cannot claim a hardware transport by name")
        plain.stop()

        let piano = try VirtualSource(client, "Digital Piano")
        let second = try VirtualSource(client, "MIDI Interface")
        let wireless = try VirtualSource(client, "FP-40 MIDI蓝牙")
        var refs = [wireless.endpoint, virtual.endpoint]
        var devices = [piano.endpoint: usb, second.endpoint: usb, wireless.endpoint: bluetooth]
        let hub = MIDIHub(enumerate: { refs }, deviceInfo: { devices[$0] })
        var changes = 0, disconnects = 0, errors: [String] = []
        hub.onSources = { changes += 1 }
        hub.onDisconnect = { disconnects += 1 }
        hub.onError = { errors.append($0) }
        hub.start()
        defer { hub.stop() }
        try check(hub.selected == wireless.id, "Automatic FP-40 Bluetooth fallback")
        refs.append(piano.endpoint)
        hub.start()
        try check(hub.selected == piano.id && disconnects == 1, "Unique USB takes precedence over Bluetooth")
        let previous = changes
        hub.select(piano.id)
        try check(!hub.isAutomatic && changes > previous && disconnects == 1, "Notify mode-only change")
        refs.append(second.endpoint)
        hub.start()
        try check(hub.selected == piano.id, "Manual selection survives another USB connection")
        hub.selectAutomatic()
        try check(hub.isAutomatic && hub.selected == nil, "Ambiguous USB requires manual choice")
        devices[second.endpoint]?.model = "FP-40"
        hub.start()
        try check(hub.selected == second.id, "Only preferred USB model among several USB ports")
        devices[piano.endpoint]?.model = "FP-40"
        hub.start()
        try check(hub.selected == nil, "Multiple preferred USB ports are ambiguous")
        devices[second.endpoint]?.offline = true
        hub.start()
        try check(hub.selected == piano.id && !hub.sources.contains { $0.id == second.id },
                  "Offline hardware excluded even when its endpoint remains")
        hub.select(nil)
        devices[second.endpoint]?.offline = false
        refs.removeAll { $0 == piano.endpoint }
        hub.start()
        try check(hub.selected == nil && !hub.isAutomatic, "Pause survives USB removal and reconnect")
        hub.selectAutomatic()
        try check(hub.selected == second.id && hub.isAutomatic, "Resume automatic USB input")
        hub.select(second.id)
        refs.removeAll { $0 == second.endpoint }
        second.close()
        hub.start()
        try check(hub.selected == nil && !hub.isAutomatic, "Missing manual UID cannot fall back to Bluetooth")
        let replugged = try VirtualSource(client, "Reconnected", uid: second.id)
        devices[replugged.endpoint] = usb
        refs.append(replugged.endpoint)
        hub.start()
        try check(hub.selected == second.id && !hub.isAutomatic, "Reconnect new endpoint by UID")
        var note: Int?
        hub.onEvent = { note = $0.data1 }
        try replugged.send([(0, [MIDI1UPNoteOn(0, 0, 62, 75)])])
        try waitFor("Receive on reconnected endpoint") { note == 62 }
        try check(errors.isEmpty, "Input selection: \(errors)")
    }

    static func privateEvents(_ client: MIDIClientRef) throws {
        // Supply private endpoint references and substitute driver metadata only.
        // CoreMIDI provides the UIDs, names, port connections, timestamps and delivery.
        let a = try VirtualSource(client, "Digital Piano")
        let b = try VirtualSource(client, "FP-40 MIDI蓝牙")
        defer { a.close(); b.close() }
        let hub = MIDIHub(enumerate: { [b.endpoint, a.endpoint] }, deviceInfo: { ref in
            MIDIHub.DeviceInfo(drivers: [ref == a.endpoint ? "com.apple.AppleMIDIUSBDriver"
                                                         : "com.apple.AppleMIDIBluetoothDriver"])
        })
        var events: [PianoEvent] = [], errors: [String] = []
        var mainThread = true
        hub.onError = { errors.append($0) }
        hub.onEvent = { events.append($0); mainThread = mainThread && Thread.isMainThread }
        hub.start()
        defer { hub.stop() }
        try check(hub.selected == a.id, "Auto-select simulated USB piano over Bluetooth")
        let stamp = AudioGetCurrentHostTime() - AudioConvertNanosToHostTime(150_000_000)
        let later = stamp + AudioConvertNanosToHostTime(125_000_000)
        try b.send([(0, [MIDI1UPNoteOn(0, 0, 70, 96)])])
        try a.send([
            (stamp, [MIDI1UPNoteOn(0, 2, 60, 78), MIDI1UPNoteOn(0, 2, 64, 96),
                     MIDI1UPControlChange(0, 2, 64, 127)]),
            (later, [MIDI1UPNoteOff(0, 2, 60, 45), MIDI1UPNoteOn(0, 2, 64, 0),
                     MIDI1UPControlChange(0, 2, 64, 0)])
        ])
        try waitFor("Receive chord and pedal") { events.count >= 6 }
        try check(events.map(\.status) == [0x92, 0x92, 0xB2, 0x82, 0x92, 0xB2]
                  && events.map(\.data1) == [60, 64, 64, 60, 64, 64]
                  && events.map(\.data2) == [78, 96, 127, 45, 0, 0]
                  && events[3].isOff && events[4].isOff, "Preserve note, controller and channel data")
        try check(events[0].time == events[1].time &&
                  abs(events[3].time - events[0].time - 0.125) < 0.00001, "Preserve host timestamps")
        let before = ProcessInfo.processInfo.systemUptime
        try a.send([(0, [MIDI1UPNoteOn(0, 2, 67, 62)])])
        try a.send([(1, [MIDI1UPNoteOff(0, 2, 67, 0)])])
        try waitFor("Correct invalid timestamps") { events.count >= 8 }
        try check(events[6].time >= before - 0.001 && events[7].time >= events[6].time
                  && events[7].time <= ProcessInfo.processInfo.systemUptime + 0.001, "Uptime conversion")

        // Switch from within a batch. Its remaining note must be discarded.
        hub.onEvent = { [weak hub] event in
            events.append(event)
            if event.data1 == 71 { hub?.select(b.id) }
        }
        try a.send([(0, [MIDI1UPNoteOn(0, 0, 71, 100), MIDI1UPNoteOn(0, 0, 72, 100)])])
        try waitFor("Switch to B") { hub.selected == b.id }
        try a.send([(0, [MIDI1UPNoteOff(0, 0, 71, 0)])])
        try b.send([(0, [MIDI1UPNoteOn(0, 0, 73, 100)])])
        try waitFor("Receive only B") { events.last?.data1 == 73 }
        try check(events.count == 10, "Discard old connection events")
        hub.select(a.id)
        try a.send([(0, [MIDI1UPControlChange(0, 2, 64, 33), MIDI1UPControlChange(0, 2, 66, 81),
                        MIDI1UPControlChange(0, 2, 67, 24)])])
        try waitFor("Receive continuous pedal values on USB") { events.count >= 13 }
        try check(events.suffix(3).map(\.data1) == [64, 66, 67]
                  && events.suffix(3).map(\.data2) == [33, 81, 24], "Preserve pedal controller values")
        hub.stop()
        try check(hub.selected == nil && hub.sources.isEmpty, "Stop listening")
        hub.start()
        try check(hub.selected == a.id, "Reconnect by UID")
        try check(mainThread && errors.isEmpty, "Main-thread callbacks: \(errors)")
    }

    static func audio() throws {
        let engine = AVAudioEngine()
        let frames: AVAudioFrameCount = 4096
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            throw Failure("Create stereo rendering buffer")
        }
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: frames)
        try check(engine.isInManualRenderingMode, "Offline audio required")
        let piano = PianoSound(engine: engine)
        defer { engine.stop() }
        try piano.prepare()

        func peak() throws -> Float {
            let status = try engine.renderOffline(frames, to: buffer)
            guard status == .success, buffer.frameLength == frames,
                  let samples = buffer.floatChannelData else {
                throw Failure("Offline rendering failed (\(status.rawValue))")
            }
            var level: Float = 0
            for channel in 0..<Int(format.channelCount) {
                for value in UnsafeBufferPointer(start: samples[channel], count: Int(frames)) {
                    try check(value.isFinite, "Non-finite audio")
                    level = max(level, abs(value))
                }
            }
            return level
        }
        piano.send(PianoEvent(time: 0, status: 0x90, data1: 60, data2: 100))
        let note = try peak()
        try check(note > 0.0001, "Silent piano attack (\(note))")
        piano.silence()
        _ = try peak() // allow the mixer's gain ramp to finish
        let muted = try peak()
        try check(muted < 0.000001, "Audio after silence (\(muted))")
        piano.send(PianoEvent(time: 1, status: 0x92, data1: 64, data2: 100))
        let resumed = try peak()
        try check(resumed > 0.0001, "Playback remains muted after a new note")
        print("PASS offline piano: note peak \(note), silence peak \(muted), resumed peak \(resumed)")
    }
}
