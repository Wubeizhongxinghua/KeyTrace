import Foundation
import AVFAudio

struct ArchiveError: LocalizedError {
    let message:String
    init(_ message:String) { self.message=message }
    var errorDescription:String? { message }
}

/// A movable folder. Only the last opened file is remembered outside it.
final class PracticeArchive {
    static let recordingsName = "录音"
    static let legacyDirectory = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("KeyTrace",isDirectory:true)
    static let initialDirectory = FileManager.default.urls(for:.musicDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("琴迹",isDirectory:true).appendingPathComponent("我的练习",isDirectory:true)

    let file:URL
    let ledger:Ledger
    let inode:UInt64
    var folder:URL { file.deletingLastPathComponent() }
    var recordings:URL { folder.appendingPathComponent(Self.recordingsName,isDirectory:true) }
    private(set) var missingAudio=0
    private static let fm = FileManager.default
    private static func number(_ file:URL) -> UInt64? {
        let info = try? fm.attributesOfItem(atPath:file.path)
        return (info?[.systemFileNumber] as? NSNumber)?.uint64Value
    }
    var available:Bool { Self.number(file) == inode }
    private init(file:URL) throws {
        guard file.pathExtension.lowercased()=="keytrace",
              Self.regular(file), let number=Self.number(file) else {
            throw ArchiveError(tr("找不到有效的琴迹数据文件。请打开存档文件夹里的 .keytrace 文件。", "No valid KeyTrace file found. Open the .keytrace file inside the archive folder."))
        }
        self.file=file
        inode=number
        ledger=try Ledger(file:file,create:false)
        _ = try ledger.allDays()
        let takes=try ledger.takes()
        guard takes.allSatisfy({ UUID(uuidString:$0.id) != nil }) else {
            throw ArchiveError(tr("录音编号无效，请检查存档。", "Invalid recording ID. Check the archive."))
        }
        try ensureRecordingsDirectory()
        for var t in takes {
            let sound=audio(t.id)
            if t.hasAudio && !Self.regular(sound) { missingAudio+=1 }
            // The directory may have moved between recorder.stop() and the metadata update.
            if !t.hasAudio && Self.regular(sound), let track=try? AVAudioFile(forReading:sound),
               track.length>0,track.fileFormat.sampleRate>0 {
                t.duration=max(t.duration,Double(track.length)/track.fileFormat.sampleRate)
                try ledger.finish(id:t.id,duration:t.duration,hasAudio:true)
            }
            if t.noteCount>0 { try materializeMIDI(t) }
        }
    }
    static func regular(_ url:URL)->Bool {
        let props=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
        return props?.isRegularFile==true && props?.isSymbolicLink != true
    }
    func ensureRecordingsDirectory() throws {
        guard available else { throw ArchiveError(tr("存档已移动，请重新打开。", "The archive has moved. Open it again.")) }
        _ = try Self.singleFile(in:folder)
        if !Self.fm.fileExists(atPath:recordings.path) {
            try Self.fm.createDirectory(at:recordings,withIntermediateDirectories:false)
        }
        let props=try recordings.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard props.isDirectory==true,props.isSymbolicLink != true else {
            throw ArchiveError(tr("存档中的「录音」必须是普通文件夹。", "“\(Self.recordingsName)” in the archive must be a regular folder."))
        }
    }
    func audio(_ id:String)->URL { recordings.appendingPathComponent(id+".m4a") }
    func midi(_ id:String)->URL { recordings.appendingPathComponent(id+".mid") }

    /// Tempo is derived, so a damaged or incomplete track must never prevent
    /// opening an otherwise valid recording or rebuilding its sibling MIDI.
    func performanceTempo(_ take:Take, events:[PianoEvent]) -> (record:TempoRecord, recovered:Bool) {
        var config=TempoConfig(), recovered=false
        do {
            if let saved=try ledger.tempo(for:take.id) {
                config=saved.config
                if let last=saved.points.last {
                    if last.time <= take.duration { return (saved,false) }
                    recovered=true
                }
            }
        } catch { recovered=true }
        let points=TempoTracker.analyze(events,config:config)
        return (TempoRecord(config:config,points:points),recovered)
    }

    func midiData(_ take:Take) throws -> Data {
        let events=try ledger.events(for:take.id)
        let record=performanceTempo(take,events:events).record
        return try MIDIFile.encode(events,duration:take.duration,tempo:record.points,reference:record.config.reference)
    }

    func materializeMIDI(_ take:Take) throws {
        guard take.noteCount>0,UUID(uuidString:take.id) != nil else { return }
        let dest=midi(take.id)
        if Self.regular(dest) { return }
        try ensureRecordingsDirectory()
        guard !Self.fm.fileExists(atPath:dest.path) else { throw ArchiveError(tr("录音文件名已被占用。", "A file with this recording name already exists.")) }
        try midiData(take).write(to:dest,options:.atomic)
    }

    /// Only replace an app-generated MIDI. A musician may have edited the
    /// sibling file independently in a sequencer since it was created.
    func updateTempo(_ record:TempoRecord, for take:Take, events:[PianoEvent]) throws -> String? {
        guard available else { throw ArchiveError(tr("请重新打开存档。", "Open the archive again.")) }
        let prior=performanceTempo(take,events:events).record
        try ledger.saveTempo(id:take.id,record:record)
        guard take.noteCount>0 else { return nil }
        do {
            try ensureRecordingsDirectory()
            let dest=midi(take.id)
            if Self.fm.fileExists(atPath:dest.path) {
                guard Self.regular(dest) else { throw ArchiveError(tr("录音文件名已被占用。", "A file with this recording name already exists.")) }
                let data=try Data(contentsOf:dest,options:.mappedIfSafe)
                let expected=try MIDIFile.encode(events,duration:take.duration,tempo:prior.points,reference:prior.config.reference)
                if data != expected {
                    let legacy=try MIDIFile.encode(events,duration:take.duration)
                    if data != legacy { return tr("BPM 已保存。独立 MIDI 文件已被更改，已保留该文件。可在录音菜单导出新版。", "Tempo saved. KeyTrace kept the edited MIDI file. Use the recording menu to export an updated copy.") }
                }
            }
            let data=try MIDIFile.encode(events,duration:take.duration,tempo:record.points,reference:record.config.reference)
            try data.write(to:dest,options:.atomic)
            return nil
        } catch { return tr("BPM 已保存，MIDI 文件更新失败。", "Tempo saved. The MIDI file could not be updated. ")+error.localizedDescription }
    }

    static func open(_ entry:URL) throws -> PracticeArchive {
        var isDir:ObjCBool=false
        let entry = entry.standardizedFileURL
        guard fm.fileExists(atPath:entry.path,isDirectory:&isDir) else {
            throw ArchiveError(tr("未找到「\(entry.path)」。如果存档已移动，请重新打开。", "Could not find “\(entry.path)”. If you moved the archive, open it again."))
        }
        if !isDir.boolValue {
            _ = try singleFile(in:entry.deletingLastPathComponent())
            return try PracticeArchive(file:entry)
        }
        return try PracticeArchive(file:singleFile(in:entry))
    }
    private static func singleFile(in folder:URL) throws -> URL {
        let choices=try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
            .filter { $0.pathExtension.lowercased()=="keytrace" }
        guard choices.count==1 else {
            throw ArchiveError(choices.isEmpty ? tr("文件夹内没有 .keytrace 数据文件。", "This folder contains no .keytrace file.") : tr("同一文件夹内有多个存档。请将每份存档和对应的录音放入独立文件夹。", "This folder contains multiple archives. Put each .keytrace file and its recordings in a separate folder."))
        }
        return choices[0]
    }

    static func startup(remembered:URL?, initial:URL=initialDirectory, legacy:URL=legacyDirectory) throws -> PracticeArchive {
        if let remembered { return try open(remembered) }
        if fm.fileExists(atPath:initial.path) { return try open(initial) }
        let old=legacy.appendingPathComponent("KeyTrace.sqlite3")
        if fm.fileExists(atPath:old.path) {
            return try create(at:initial,copying:old,legacy:true)
        }
        return try create(at:initial)
    }

    /// Stage everything on the destination volume, then publish the complete folder.
    static func create(at folder:URL, copying source:URL?=nil, legacy:Bool=false) throws -> PracticeArchive {
        let target=folder.standardizedFileURL
        guard !fm.fileExists(atPath:target.path) else { throw ArchiveError(tr("此文件夹已存在，请另选一个新名称。", "This folder already exists. Choose another name.")) }
        let parent=target.deletingLastPathComponent()
        try fm.createDirectory(at:parent,withIntermediateDirectories:true)
        let staging=parent.appendingPathComponent(".KeyTrace-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:staging,withIntermediateDirectories:false)
        do {
            try populate(staging,from:source,legacy:legacy)
            try fm.moveItem(at:staging,to:target)
        } catch {
            try? fm.removeItem(at:staging)
            throw error
        }
        return try open(target)
    }
    private static func populate(_ staging:URL,from source:URL?,legacy:Bool) throws {
        let database=staging.appendingPathComponent(Ledger.filename)
        if let source {
            try Ledger.snapshot(from:source,to:database,legacy:legacy)
        } else {
            _ = try Ledger(file:database,create:true)
        }
        let archive=try PracticeArchive(file:database)
        guard let source else { return }
        let parent=source.deletingLastPathComponent()
        let media=legacy ? parent : parent.appendingPathComponent(recordingsName,isDirectory:true)
        for t in try archive.ledger.takes() {
            if !legacy,t.noteCount>0 {
                let midi=media.appendingPathComponent(t.id+".mid")
                if regular(midi) {
                    try Data(contentsOf:midi,options:.mappedIfSafe).write(to:archive.midi(t.id),options:.atomic)
                }
            }
            let original=media.appendingPathComponent(t.id+".m4a")
            guard regular(original) else {
                if legacy || !t.hasAudio { continue }
                throw ArchiveError(tr("「\(t.title)」缺少原始音频，无法完整复制。请检查录音文件夹。", "The original audio for “\(t.title)” is missing. Check the recordings folder before copying the archive."))
            }
            try fm.copyItem(at:original,to:archive.audio(t.id))
        }
    }
}
