import SwiftUI
import CoreAudioKit
import UniformTypeIdentifiers

enum Page:String, CaseIterable {
    case overview = "练习概览", studio = "录音室", library = "录音库"
    var label:String {
        switch self { case .overview:return tr(rawValue,"Overview"); case .studio:return tr(rawValue,"Studio"); case .library:return tr(rawValue,"Library") }
    }
    var symbol:String {
        switch self {
        case .overview: return "chart.bar.xaxis"
        case .studio: return "pianokeys"
        case .library: return "waveform"
        }
    }
}

final class Session:ObservableObject {
    @Published var page:Page = .overview
    @Published var issue:String?
    @Published var today = Calendar.current.startOfDay(for:Date())
    @Published private(set) var days:[Date:DayStats] = [:]
    @Published private(set) var takes:[Take] = []
    @Published private(set) var activeID:Int32?
    @Published private(set) var recordingID:String?
    @Published private(set) var requesting = false
    @Published var review:Take?
    @Published var micEnabled = false
    @Published var rendering:Double?
    private var renderTask:Progress?
    @Published var showOptions = false
    @Published var showDemo = false
    @Published var heatMode = 0
    @Published private(set) var animating = false
    private var lastMotion = 0.0
    @Published var editing:Take?
    @Published var removing:Take?
    @Published var idle:Double {
        didSet { if !isolated { UserDefaults.standard.set(idle,forKey:"idle") } }
    }
    @Published private(set) var archiveFile:URL?
    @Published private(set) var recentFiles:[URL]=[]
    private var archive:PracticeArchive?
    private var lastFileCheck=0.0
    var directory:URL { archive?.folder ?? PracticeArchive.initialDirectory }
    var archiveName:String { ready ? directory.lastPathComponent:tr("选择存档","Choose Archive") }
    var canSwitchArchive:Bool { !recording && !requesting && rendering == nil && editing == nil && removing == nil }
    private static let recentKey="KeyTrace.recentArchives.v1"
    let hub = MIDIHub()
    let transport = Transport()
    private let mic = MicCapture()
    private let virtual = PianoSound()
    private var ledger:Ledger? { archive?.ledger }
    private var bluetooth:CABTLEMIDIWindowController?
    private let isolated:Bool
    private var watcher:Timer?
    private var systemObservers:[NSObjectProtocol] = []
    private(set) var roll = RollSequence()
    private(set) var recordStart = 0.0
    private(set) var lastHit:PianoEvent?
    private(set) var hitCount = 0
    private var lastRecorded = 0.0
    private var recordingState = PlayState()
    @Published private(set) var liveTempo = TempoConfig()
    @Published private(set) var reviewTempo = TempoConfig()
    private var tracker = TempoTracker(config:TempoConfig())
    private(set) var liveTrack = PerformanceTrack()
    private(set) var playbackTrack = PerformanceTrack()
    var tempoConfig:TempoConfig { live ? liveTempo:reviewTempo }
    private var lastPublished = 0.0
    private var pending:[Date:DayStats] = [:]
    private var inputKeys:Set<Int> = []
    private var heldMouse:Set<Int> = []
    private var pedals:[Int:PianoEvent] = [:]
    private var zone = TimeZone.current.identifier
    private var lastPrune = 0.0
    private(set) lazy var demoDays = Example.stats(today:today)
    var name:String? { hub.sources.first { $0.id == activeID }?.name }
    var recording:Bool { recordingID != nil }
    var ready:Bool { ledger != nil }
    var live:Bool { review == nil }
    var sustaining:Bool { pedals.values.contains { $0.data1 == 64 && $0.data2 >= 64 } }
    init(directory:URL? = nil, isolated:Bool = false, opening:URL? = nil) {
        self.isolated = isolated
        let timeout = UserDefaults.standard.double(forKey:"idle")
        self.idle = [15,30,60,120].contains(timeout) ? timeout : 30
        if !isolated {
            if let data=UserDefaults.standard.data(forKey:"liveTempo"),
               let config=try? JSONDecoder().decode(TempoConfig.self,from:data),
               TempoRecord(config:config,points:[]).valid {
                liveTempo=config
                tracker=TempoTracker(config:config)
            }
            recentFiles=(UserDefaults.standard.stringArray(forKey:Self.recentKey) ?? []).map { URL(fileURLWithPath:$0) }
        }
        do {
            let initial:PracticeArchive
            if let directory {
                initial = try FileManager.default.fileExists(atPath:directory.path) ? PracticeArchive.open(directory) : PracticeArchive.create(at:directory)
            } else {
                initial = try PracticeArchive.startup(remembered:recentFiles.first)
            }
            try activate(initial)
        } catch { issue = tr("存档打开失败。","Could not open the archive. ")+error.localizedDescription }
        if let opening { loadFile(opening) }
        transport.onError = { [weak self] msg in self?.issue = msg }
        mic.onFailure = { [weak self] msg in self?.issue = msg }
        hub.onError = { [weak self] msg in self?.issue = msg }
        hub.onEvent = { [weak self] e in self?.receive(e) }
        hub.onDisconnect = { [weak self] in self?.endInput() }
        hub.onSources = { [weak self] in
            guard let self else { return }
            activeID = hub.selected
        }
        if !isolated { connect() }
    }
    private func requireSwitch() throws {
        guard canSwitchArchive else { throw ArchiveError(tr("请先停止录音或完成当前操作，再切换存档。","Stop recording or finish the current task before switching archives.")) }
    }
    func newArchive(at folder:URL) throws {
        try requireSwitch()
        try activate(PracticeArchive.create(at:folder))
    }
    func openArchive(_ entry:URL) throws {
        try requireSwitch()
        try activate(PracticeArchive.open(entry))
    }
    func saveArchiveAs(at folder:URL) throws {
        try requireSwitch()
        guard let archive,archive.available else { throw ArchiveError(tr("请先打开有效存档。","Open a valid archive first.")) }
        try archive.ensureRecordingsDirectory()
        try activate(PracticeArchive.create(at:folder,copying:archive.file))
    }
    @discardableResult func loadFile(_ url:URL)->Bool {
        do { try openArchive(url); return true }
        catch { issue = error.localizedDescription; return false }
    }
    private func activate(_ next:PracticeArchive) throws {
        let history = try next.ledger.allDays()
        let library = try next.ledger.takes()
        // Keep the current practice and playback intact if validation fails.
        endInput()
        transport.load(nil)
        roll = RollSequence()
        playbackTrack=PerformanceTrack()
        resetLiveTrack()
        lastHit=nil
        animating=false
        pending.removeAll()
        hitCount=0
        showDemo=false
        review=nil
        page = .overview
        archive=next
        archiveFile=next.file
        days=history
        takes=library
        issue = next.missingAudio>0 ? tr("有 \(next.missingAudio) 段录音缺少现场声音。请检查存档的「录音」文件夹。","Missing audio files: \(next.missingAudio). Check the 录音 folder in your archive.") : nil
        recentFiles = [next.file] + recentFiles.filter { $0.path != next.file.path }.prefix(7)
        if !isolated {
            UserDefaults.standard.set(recentFiles.map(\.path),forKey:Self.recentKey)
        }
    }
    private func verifyLocation() {
        guard let archive,!archive.available else { return }
        // A missing disk or moved folder must not create an invisible replacement.
        if recording { _ = mic.stop(); recordingID=nil }
        self.archive=nil
        archiveFile=nil
        transport.load(nil)
        review=nil
        takes=[]
        days=[:]
        pending.removeAll()
        showDemo=false
        page = .overview
        issue=tr("存档已移动或无法访问，统计已暂停。请重新打开原存档。","The archive moved or is unavailable. Reopen it to resume tracking.")
    }
    private func connect() {
        hub.start()
        let t = Timer(timeInterval:0.2,repeats:true) { [weak self] _ in self?.refresh() }
        t.tolerance = 0.04
        RunLoop.main.add(t,forMode:.common)
        watcher = t
        let nc = NSWorkspace.shared.notificationCenter
        systemObservers.append(nc.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main) { [weak self] _ in
            self?.endInput()
            self?.transport.pause()
            self?.stopRecording()
        })
        systemObservers.append(nc.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main) { [weak self] _ in
            self?.hub.start()
            self?.refresh()
        })
    }
    func refresh() {
        if Timebase.now-lastFileCheck > 1 {
            lastFileCheck=Timebase.now
            verifyLocation()
        }
        if zone != TimeZone.current.identifier {
            zone = TimeZone.current.identifier
            ledger?.finishSession()
            pending.removeAll()
            do { days = try ledger?.allDays() ?? [:] }
            catch { issue = error.localizedDescription }
        }
        if animating && Timebase.now-lastMotion>12.2 && inputKeys.isEmpty && heldMouse.isEmpty {
            animating = false
        }
        let d = Calendar.current.startOfDay(for:Date())
        if d != today { today = d }
        if !pending.isEmpty {
            days.merge(pending) { _,new in new }
            pending.removeAll()
            lastPublished = Timebase.now
        }
    }
    func pair() {
        if bluetooth == nil { bluetooth = CABTLEMIDIWindowController(window:nil) }
        bluetooth?.showWindow(nil)
        bluetooth?.window?.makeKeyAndOrderFront(nil)
    }
    func receive(_ e:PianoEvent, physical:Bool = true) {
        if physical && e.kind == 0xB0 && [120,121,123].contains(e.data1) {
            // Some keyboards release a whole channel without individual note-offs.
            if e.data1 != 121 {
                for key in inputKeys where key/128 == e.channel {
                    receive(PianoEvent(time:e.time,status:128+e.channel,data1:key%128,data2:0))
                }
            }
            if e.data1 != 123 {
                for var p in pedals.values where p.channel == e.channel {
                    p.time = e.time
                    p.data2 = 0
                    receive(p)
                }
            }
            return
        }
        guard e.isOn || e.isOff || e.pedal, (0...127).contains(e.data1), (0...127).contains(e.data2) else { return }
        let now = Timebase.now
        if physical {
            if e.isOn { inputKeys.insert(e.keyID) }
            if e.isOff { inputKeys.remove(e.keyID) }
            if e.pedal { pedals[e.keyID] = e.data2 > 0 ? e : nil }
            if e.isOn || e.isOff {
                do {
                    let wall = Date().addingTimeInterval(min(0,max(-5,e.time-now)))
                    let changes = try ledger?.ingest(e,at:wall,idle:idle) ?? [:]
                    pending.merge(changes) { _,new in new }
                    if now-lastPublished >= 0.18 { refresh() }
                } catch { issue = tr("练习数据写入失败。\(error.localizedDescription)","Could not write practice data. \(error.localizedDescription)") }
            }
        }
        if e.isOn { lastHit = e }
        roll.feed(e)
        liveTrack.feed(e)
        if let point=tracker.feed(e) { liveTrack.add(point) }
        lastMotion = now
        if !animating { animating = true }
        if now-lastPrune >= 1.0 {
            roll.prune(before:now-9)
            liveTrack.prune(before:now-16)
            lastPrune = now
        }
        guard let id = recordingID else { return }
        var item = e
        item.time = max(lastRecorded,e.time-recordStart)
        lastRecorded = item.time
        if e.isOn { hitCount += 1 }
        recordingState.apply(item)
        do { try ledger?.append([item],to:id) }
        catch {
            issue = tr("录音写入失败。\(error.localizedDescription)","Could not write the recording. \(error.localizedDescription)")
            stopRecording()
        }
    }
    func mouseKey(_ key:Int,_ pressed:Bool) {
        if pressed {
            guard live, heldMouse.insert(key).inserted else { return }
            do { try virtual.prepare() } catch { issue = error.localizedDescription }
            virtual.volume = transport.volume
        } else {
            guard heldMouse.remove(key) != nil else { return }
        }
        let e = PianoEvent(time:Timebase.now,status:pressed ? 0x9F:0x8F,data1:key,data2:pressed ? 79:0)
        virtual.send(e)
        receive(e,physical:false)
    }
    func releaseMouse() {
        for k in heldMouse { mouseKey(k,false) }
    }
    private func endInput() {
        let now = Timebase.now
        for k in inputKeys { receive(PianoEvent(time:now,status:0x80+k/128,data1:k%128,data2:0),physical:false) }
        for var e in pedals.values { e.time = now; e.data2 = 0; receive(e,physical:false) }
        lastHit = nil
        pedals.removeAll()
        tracker=TempoTracker(config:liveTempo)
        inputKeys.removeAll()
        releaseMouse()
        ledger?.finishSession()
        refresh()
    }
    private func resetLiveTrack() {
        tracker=TempoTracker(config:liveTempo)
        liveTrack=PerformanceTrack(events:pedals.values.sorted { $0.time < $1.time })
    }

    func setTempo(_ config:TempoConfig) {
        guard !recording,!requesting,TempoRecord(config:config,points:[]).valid else { return }
        if let take=review {
            let points=TempoTracker.analyze(transport.events,config:config)
            if take.id != "example" {
                do {
                    guard let archive,archive.available else { throw ArchiveError(tr("请重新打开存档。","Reopen the archive.")) }
                    let track=TempoRecord(config:config,points:points)
                    if let warning=try archive.updateTempo(track,for:take,events:transport.events) { issue=warning }
                } catch { issue=error.localizedDescription; return }
            }
            playbackTrack=PerformanceTrack(events:transport.events,tempo:points)
            reviewTempo=config
        } else {
            guard liveTempo != config else { return }
            liveTempo=config
            tracker=TempoTracker(config:config)
            let points=liveTrack.strikes.compactMap { tracker.feed($0) }
            liveTrack.replaceTempo(points)
            if !isolated { UserDefaults.standard.set(try? JSONEncoder().encode(config),forKey:"liveTempo") }
        }
    }
    func startRecording() {
        verifyLocation()
        guard !recording, !requesting, ready else { return }
        goLive()
        if micEnabled {
            requesting = true
            MicCapture.request { [weak self] ok in
                guard let self else { return }
                requesting = false
                if !ok { issue = MediaError.microphone.localizedDescription; return }
                if live && page == .studio && micEnabled { beginRecording() }
            }
        } else { beginRecording() }
    }
    private func beginRecording() {
        guard let ledger else { return }
        let id = UUID().uuidString, created = Date()
        do {
            try archive?.ensureRecordingsDirectory()
            if micEnabled { try mic.start(audioURL(id)) }
            recordStart = Timebase.now
            try ledger.begin(id:id,title:Format.date(created,"M月d日  HH:mm:ss"),created:created)
            do { try ledger.saveTempo(id:id,record:TempoRecord(config:liveTempo,points:[])) }
            catch {
                try? ledger.delete(id:id)
                throw error
            }
            resetLiveTrack()
            recordingState = PlayState()
            lastRecorded = 0
            hitCount = 0
            recordingID = id
            for var p in pedals.values {
                p.time = recordStart
                receive(p,physical:false)
            }
        } catch {
            _ = mic.stop()
            issue = error.localizedDescription
        }
    }
    func stopRecording() {
        guard let id = recordingID,let ledger else { return }
        let duration = max(lastRecorded,Timebase.now-recordStart,0.05)
        let audioDuration = mic.stop()
        let audio = (audioDuration ?? 0)>0 && FileManager.default.fileExists(atPath:audioURL(id).path)
        recordingID = nil
        do {
            var tails:[PianoEvent] = []
            for k in recordingState.keys.keys { tails.append(PianoEvent(time:duration,status:128+k/128,data1:k%128,data2:0)) }
            for k in recordingState.pedals.keys { tails.append(PianoEvent(time:duration,status:176+k/128,data1:k%128,data2:0)) }
            if !tails.isEmpty { try ledger.append(tails,to:id) }
            if hitCount == 0 && !audio {
                try ledger.delete(id:id)
                issue = tr("这次没有收到音符。请检查 MIDI 输入，或打开麦克风录制现场声音。","No notes received. Check your MIDI input or enable microphone recording.")
                return
            }
            try ledger.finish(id:id,duration:max(duration,audioDuration ?? 0),hasAudio:audio)
            if hitCount>0 {
                do {
                    let points=TempoTracker.analyze(try ledger.events(for:id),config:liveTempo)
                    try ledger.saveTempo(id:id,record:TempoRecord(config:liveTempo,points:points))
                } catch { issue=tr("演奏已保存，速度轨迹写入失败。","Recording saved. Could not save the tempo track. ")+error.localizedDescription }
            }
            try reloadLibrary()
            if let take = takes.first(where: { $0.id == id }) {
                open(take)
                do { try archive?.materializeMIDI(take) }
                catch { issue=tr("演奏已经存入数据文件，但单独的 MIDI 文件写入失败。","Recording saved to the archive. Could not write the separate MIDI file. ")+error.localizedDescription }
            }
        } catch { issue = tr("保存录音失败。\(error.localizedDescription)","Could not save the recording. \(error.localizedDescription)") }
    }
    func audioURL(_ id:String)->URL { directory.appendingPathComponent(PracticeArchive.recordingsName,isDirectory:true).appendingPathComponent(id+".m4a") }
    func recordingFiles(_ take:Take)->[URL] {
        guard let archive,UUID(uuidString:take.id) != nil else { return [] }
        return [archive.midi(take.id),archive.audio(take.id)].filter(PracticeArchive.regular)
    }
    func open(_ take:Take) {
        guard !recording, take.id == "example" || takes.contains(where: { $0.id == take.id }) else { return }
        do {
            releaseMouse()
            let events = take.id == "example" ? Example.events : try ledger?.events(for:take.id) ?? []
            let record:TempoRecord
            if take.id=="example" {
                let config=TempoConfig(subdivision:2,reference:126)
                record=TempoRecord(config:config,points:TempoTracker.analyze(events,config:config))
            } else {
                guard let archive else { throw ArchiveError(tr("请重新打开存档。","Reopen the archive.")) }
                let saved=archive.performanceTempo(take,events:events)
                record=saved.record
                if saved.recovered { issue=tr("速度轨迹读取失败，已用 MIDI 重新估算。","Could not read the tempo track. Recalculated it from MIDI.") }
            }
            playbackTrack=PerformanceTrack(events:events,tempo:record.points)
            reviewTempo=record.config
            transport.load(take,events:events,audio:take.hasAudio ? audioURL(take.id) : nil)
            review = take
            page = .studio
        } catch { issue = error.localizedDescription }
    }
    func goLive() {
        playbackTrack=PerformanceTrack()
        transport.load(nil)
        review = nil
        page = .studio
    }
    private func reloadLibrary() throws {
        guard let ledger else { return }
        takes = try ledger.takes().filter { $0.id != recordingID }
    }
    func rename(_ take:Take,title:String) {
        guard take.id != recordingID else { return }
        let title = title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !title.isEmpty, let ledger else { return }
        do {
            try ledger.rename(id:take.id,title:title)
            try reloadLibrary()
            if review?.id == take.id, let updated = takes.first(where: {$0.id == take.id}) {
                review = updated
                transport.updateMetadata(updated)
            }
        } catch { issue = error.localizedDescription }
    }
    func delete(_ take:Take) {
        guard let ledger, take.id != recordingID, take.id != "example" else { return }
        do {
            if review?.id == take.id { transport.load(nil); review = nil }
            try archive?.ensureRecordingsDirectory()
            let files=recordingFiles(take)
            try ledger.delete(id:take.id)
            try reloadLibrary()
            for path in files { try FileManager.default.removeItem(at:path) }
        } catch { issue = error.localizedDescription }
    }
    func export(_ take:Take,audio:Bool = false) {
        guard take.id != recordingID else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = take.title.replacingOccurrences(of:"/",with:"-").replacingOccurrences(of:":",with:"-") + (audio ? ".m4a" : ".mid")
        panel.allowedContentTypes = [UTType(filenameExtension:audio ? "m4a" : "mid") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if audio {
                try Data(contentsOf:audioURL(take.id),options:.mappedIfSafe).write(to:url,options:.atomic)
            } else {
                guard let archive else { throw ArchiveError(tr("请重新打开存档。","Reopen the archive.")) }
                try archive.midiData(take).write(to:url,options:.atomic)
            }
        } catch { issue = error.localizedDescription }
    }
    func bounce(_ take:Take) {
        guard take.id != recordingID, !recording, rendering == nil, let ledger else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = take.title.replacingOccurrences(of:"/",with:"-").replacingOccurrences(of:":",with:"-") + ".m4a"
        panel.allowedContentTypes = [UTType(filenameExtension:"m4a") ?? .audio]
        guard panel.runModal() == .OK, let output=panel.url else { return }
        do {
            let events = try ledger.events(for:take.id)
            let task = Progress(totalUnitCount:1000)
            transport.pause()
            renderTask = task
            rendering = 0
            DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                do {
                    let fm=FileManager.default
                    let work=try fm.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:output,create:true)
                    defer { try? fm.removeItem(at:work) }
                    let temp=work.appendingPathComponent("KeyTrace.m4a")
                    var reported = -1
                    try Bounce.render(events:events,duration:take.duration,to:temp) { value in
                        let percent = Int(value*100)
                        if percent != reported {
                            reported = percent
                            DispatchQueue.main.async { [weak self] in self?.rendering=value }
                        }
                        return !task.isCancelled
                    }
                    if task.isCancelled { throw CancellationError() }
                    if fm.fileExists(atPath:output.path) { _ = try fm.replaceItemAt(output,withItemAt:temp) }
                    else { try fm.moveItem(at:temp,to:output) }
                } catch is CancellationError {
                    // The destination is untouched until the complete audio is ready.
                } catch {
                    DispatchQueue.main.async { [weak self] in self?.issue=tr("音频导出失败。","Could not export audio. ")+error.localizedDescription }
                }
                DispatchQueue.main.async { [weak self] in self?.rendering=nil; self?.renderTask=nil }
            }
        } catch { issue=error.localizedDescription }
    }
    func cancelRender() { renderTask?.cancel() }
    func shutdown() {
        cancelRender()
        watcher?.invalidate()
        systemObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        endInput()
        stopRecording()
        transport.pause()
        hub.stop()
    }
}
