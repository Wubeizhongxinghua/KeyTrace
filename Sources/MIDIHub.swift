import CoreAudio
import CoreMIDI
import Foundation

/// Public operations and callbacks run on the main thread. Only decoding runs on CoreMIDI's thread.
final class MIDIHub {
    private(set) var sources: [(id: Int32, name: String)] = []
    private(set) var selected: Int32?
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

    init(enumerate: @escaping () -> [MIDIEndpointRef] = {
        (0..<MIDIGetNumberOfSources()).map(MIDIGetSource)
    }) {
        self.enumerate = enumerate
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
        refresh()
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
        sources = []
        for ref in enumerate() {
            var id: Int32 = 0
            var offline: Int32 = 0
            guard ref != 0,
                  MIDIObjectGetIntegerProperty(ref, kMIDIPropertyUniqueID, &id) == noErr,
                  endpoints[id] == nil else { continue }
            if MIDIObjectGetIntegerProperty(ref, kMIDIPropertyOffline, &offline) == noErr, offline != 0 {
                continue
            }
            let name = Self.string(ref, kMIDIPropertyDisplayName)
                ?? Self.string(ref, kMIDIPropertyName) ?? "MIDI \(id)"
            endpoints[id] = ref
            sources.append((id, name))
        }

        let desired: Int32?
        switch choice {
        case .automatic:
            desired = sources.first { Self.isPreferred($0.name) }?.id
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
        if force || oldID != selected || !sources.elementsEqual(previous, by: ==) {
            onSources?()
        }
    }

    static func isPreferred(_ name: String) -> Bool {
        let normalized = name.uppercased().filter { $0.isLetter || $0.isNumber }
            .replacingOccurrences(of: "蓝牙", with: "")
            .replacingOccurrences(of: "BLUETOOTH", with: "")
        return normalized.hasSuffix("FP40MIDI") || normalized.hasSuffix("FP40")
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
