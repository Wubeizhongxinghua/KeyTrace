import CoreAudio
import CoreMIDI
import Foundation

/// Public operations and callbacks run on the main thread. Only decoding runs on CoreMIDI's thread.
final class MIDIHub {
    enum Transport: Equatable { case usb, bluetooth, other }

    struct Source: Equatable {
        let id: Int32
        let name: String
        let transport: Transport
    }

    struct DeviceInfo {
        let drivers: [String]
        var model = ""
        var offline = false

        var transport: Transport {
            // AppleMIDIUSBDriver, AppleMIDIBluetoothDriver and vendor drivers.
            // Never infer the transport from the user-editable endpoint name.
            let owner = drivers.joined(separator: " ").lowercased()
            if owner.contains("iacdriver") || owner.contains("network") ||
               owner.contains("rtpdriver") || owner.contains("virtual") { return .other }
            if owner.contains("bluetooth") || owner.hasPrefix("blemidi") || owner.contains(".blemidi") {
                return .bluetooth
            }
            if owner.contains("usb") || model.localizedCaseInsensitiveContains("USB") { return .usb }
            return .other
        }
    }

    private(set) var sources: [Source] = []
    private(set) var selected: Int32?
    var isPaused: Bool {
        if case .manual(nil) = choice { return true }
        return false
    }
    var isAutomatic: Bool {
        if case .automatic = choice { return true }
        return false
    }
    var onSources: (() -> Void)?
    var onDisconnect: (() -> Void)?
    var onEvent: ((PianoEvent) -> Void)?
    var onError: ((String) -> Void)?

    private enum Selection {
        case automatic
        case manual(Int32?) // nil means explicitly disconnected, even after a hot plug.
    }
    private var choice = Selection.automatic
    private var client: MIDIClientRef = 0
    private var port: MIDIPortRef = 0
    private var endpoint: MIDIEndpointRef = 0
    private var listening = false
    private var generation = 0
    private var lastTime = 0.0
    private let enumerate: () -> [MIDIEndpointRef]
    private let deviceInfo: (MIDIEndpointRef) -> DeviceInfo?

    init(enumerate: @escaping () -> [MIDIEndpointRef] = {
        (0..<MIDIGetNumberOfSources()).map(MIDIGetSource)
    }, deviceInfo: @escaping (MIDIEndpointRef) -> DeviceInfo? = MIDIHub.readDevice) {
        self.enumerate = enumerate
        self.deviceInfo = deviceInfo
    }

    func start() {
        if client == 0 {
            let result = MIDIClientCreateWithBlock("琴迹 KeyTrace" as CFString, &client) { [weak self] _ in
                DispatchQueue.main.async { [weak self] in self?.refresh() }
            }
            guard result == noErr else {
                onError?(tr("无法启动 CoreMIDI（\(result)）","Could not start CoreMIDI (\(result))."))
                onSources?()
                return
            }
        }
        listening = true
        refresh(force: true)
    }

    func select(_ id: Int32?) {
        choice = .manual(id)
        refresh(force: true)
    }

    func selectAutomatic() {
        choice = .automatic
        refresh(force: true)
    }

    func stop() {
        listening = false
        disconnect()
        sources = []
        onSources?()
    }

    deinit {
        disconnect()
        // Keep the client alive across stop/start. Disposing the last client can stop MIDIServer.
        if client != 0 { MIDIClientDispose(client) }
    }

    private func refresh(force: Bool = false) {
        guard listening else { return }
        let previous = sources
        let oldID = selected
        var endpoints = [Int32: MIDIEndpointRef]()
        var preferred = Set<Int32>()
        sources = []
        for ref in enumerate() {
            var id: Int32 = 0
            guard ref != 0,
                  MIDIObjectGetIntegerProperty(ref, kMIDIPropertyUniqueID, &id) == noErr,
                  endpoints[id] == nil, !Self.isOffline(ref) else { continue }
            let device = deviceInfo(ref)
            guard device?.offline != true else { continue }
            let name = Self.string(ref, kMIDIPropertyDisplayName)
                ?? Self.string(ref, kMIDIPropertyName) ?? "MIDI \(id)"
            endpoints[id] = ref
            sources.append(Source(id: id, name: name, transport: device?.transport ?? .other))
            if Self.isPreferred(name) || Self.isPreferred(device?.model ?? "") {
                preferred.insert(id)
            }
        }

        let desired: Int32?
        switch choice {
        case .automatic:
            let usb = sources.filter { $0.transport == .usb }
            if usb.count == 1 {
                desired = usb[0].id
            } else {
                let transport: Transport = usb.isEmpty ? .bluetooth : .usb
                let matches = sources.filter { $0.transport == transport && preferred.contains($0.id) }
                desired = matches.count == 1 ? matches[0].id : nil
            }
        case .manual(let id):
            desired = id
        }
        if let id = desired, let ref = endpoints[id] {
            if endpoint != ref || selected != id {
                disconnect()
                connect(ref, id: id)
            }
        } else if selected != nil {
            disconnect()
        }
        if force || oldID != selected || sources != previous {
            onSources?()
        }
    }

    static func isPreferred(_ name: String) -> Bool {
        let normalized = name.uppercased().filter { $0.isLetter || $0.isNumber }
            .replacingOccurrences(of: "蓝牙", with: "")
            .replacingOccurrences(of: "BLUETOOTH", with: "")
            .replacingOccurrences(of: "USB", with: "")
        return normalized.hasSuffix("FP40MIDI") || normalized.hasSuffix("FP40")
    }

    private static func isOffline(_ ref: MIDIObjectRef) -> Bool {
        var flag: Int32 = 0
        return MIDIObjectGetIntegerProperty(ref, kMIDIPropertyOffline, &flag) == noErr && flag != 0
    }

    private static func readDevice(_ ref: MIDIEndpointRef) -> DeviceInfo? {
        // CoreMIDI virtual sources have no owning entity. Keep them manually selectable.
        var entity: MIDIEntityRef = 0, device: MIDIDeviceRef = 0
        guard MIDIEndpointGetEntity(ref, &entity) == noErr, entity != 0,
              MIDIEntityGetDevice(entity, &device) == noErr, device != 0 else { return nil }
        let drivers = [device, entity, ref].compactMap { string($0, kMIDIPropertyDriverOwner) }
        return DeviceInfo(drivers: drivers, model: string(device, kMIDIPropertyModel) ?? "",
                          offline: isOffline(entity) || isOffline(device))
    }

    private static func string(_ ref: MIDIObjectRef, _ key: CFString) -> String? {
        var value: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(ref, key, &value) == noErr,
              let name = value?.takeRetainedValue() as String?, !name.isEmpty else { return nil }
        return name
    }

    private func disconnect() {
        generation &+= 1
        if port != 0 {
            if endpoint != 0 {
                MIDIPortDisconnectSource(port, endpoint)
                onDisconnect?()
            }
            MIDIPortDispose(port)
        }
        port = 0
        endpoint = 0
        selected = nil
        lastTime = 0
    }

    private func connect(_ ref: MIDIEndpointRef, id: Int32) {
        // A fresh port binds this receive block to one connection. A queued old batch
        // cannot leak through even if the user immediately reselects the same device.
        let token = generation
        let clock = InputClock()
        var result = MIDIInputPortCreateWithProtocol(client, tr("钢琴输入","Piano In") as CFString, ._1_0, &port) {
            [weak self] list, _ in
            let batch = clock.decode(list)
            guard !batch.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                for var event in batch {
                    guard token == self.generation else { return }
                    event.time = max(event.time, self.lastTime)
                    self.lastTime = event.time
                    self.onEvent?(event)
                }
            }
        }
        if result == noErr {
            result = MIDIPortConnectSource(port, ref, nil)
        }
        guard result == noErr else {
            disconnect()
            onError?(tr("无法连接 MIDI 输入（\(result)）","Could not connect to MIDI input (\(result))."))
            return
        }
        endpoint = ref
        selected = id
    }
}

private struct InputClock {
    private let ticksPerSecond = AudioGetHostClockFrequency()
    private let offset: Double

    init() {
        offset = ProcessInfo.processInfo.systemUptime - Double(AudioGetCurrentHostTime()) / ticksPerSecond
    }

    func decode(_ list: UnsafePointer<MIDIEventList>) -> [PianoEvent] {
        let now = ProcessInfo.processInfo.systemUptime
        var events = [PianoEvent]()
        // The visitor handles multiword UMPs and variable-length packets in place.
        // Copy only the piano events before the CoreMIDI receive block returns.
        withUnsafeMutablePointer(to: &events) { buffer in
            MIDIEventListForEachEvent(list, { context, stamp, message in
                guard let context, message.type == .channelVoice1 else { return }
                let voice = message.channelVoice1
                let data: (UInt8, UInt8)
                switch voice.status {
                case .noteOn, .noteOff:
                    data = (voice.note.number, voice.note.velocity)
                case .controlChange:
                    data = (voice.controlChange.index, voice.controlChange.data)
                default: return
                }
                let status = Int(voice.status.rawValue) << 4 | Int(voice.channel)
                let output = context.assumingMemoryBound(to: [PianoEvent].self)
                output.pointee.append(PianoEvent(time: Double(stamp), status: status,
                                                 data1: Int(data.0), data2: Int(data.1)))
            }, buffer)
        }
        for i in events.indices {
            let ticks = events[i].time
            let time = ticks / ticksPerSecond + offset
            // Zero means now. Reject broken driver epochs without moving the whole take.
            events[i].time = ticks > 0 && time >= now - 30 && time <= now + 0.1 ? time : now
        }
        return events
    }
}
