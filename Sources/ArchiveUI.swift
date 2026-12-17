import SwiftUI
import UniformTypeIdentifiers

extension Session {
    func chooseArchive() {
        guard canSwitchArchive else { issue=tr("请先停止录音或完成当前操作，再切换存档。", "Stop recording or finish the current task before switching archives."); return }
        let panel = NSOpenPanel()
        panel.title=tr("打开琴迹存档", "Open KeyTrace Archive")
        panel.message=tr("选择存档文件夹，或里面的 .keytrace 数据文件。之后的练习将直接保存到该存档。", "Select an archive folder or the .keytrace file inside it. Future practice will be saved to this archive.")
        panel.prompt=tr("打开存档", "Open Archive")
        panel.canChooseDirectories=true
        panel.canChooseFiles=true
        panel.allowsMultipleSelection=false
        panel.allowedContentTypes=[.folder,UTType(filenameExtension:"keytrace") ?? .data]
        panel.directoryURL=directory.deletingLastPathComponent()
        if panel.runModal() == .OK, let url=panel.url { _=loadFile(url) }
    }
    func chooseDestination(copy:Bool) {
        guard canSwitchArchive else { issue=tr("请先停止录音或完成当前操作，再切换存档。", "Stop recording or finish the current task before switching archives."); return }
        let panel = NSSavePanel()
        panel.title=copy ? tr("存档另存为", "Save Archive As") : tr("新建琴迹存档", "New KeyTrace Archive")
        panel.message=copy ? tr("复制当前的练习数据和录音，之后的练习写入副本。", "Copy practice data and recordings to a new folder. Future practice will be saved to the copy.") : tr("输入新文件夹的名称，练习数据和录音将保存在里面。", "Name the new folder for your practice data and recordings.")
        panel.nameFieldLabel=tr("文件夹名称：", "Folder Name:")
        panel.nameFieldStringValue=copy ? archiveName+tr(" 副本", " Copy") : tr("新练习存档", "New Practice Archive")
        panel.directoryURL=directory.deletingLastPathComponent()
        panel.prompt=copy ? tr("复制并打开", "Copy and Open") : tr("新建并打开", "Create and Open")
        panel.canCreateDirectories=true
        guard panel.runModal() == .OK, let target=panel.url else { return }
        do {
            if copy { try saveArchiveAs(at:target) }
            else { try newArchive(at:target) }
        } catch { issue=error.localizedDescription }
    }
    func showArchiveInFinder() {
        guard let file=archiveFile else { return }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }
}

struct ArchivePicker:View {
    @ObservedObject var s:Session
    @State private var expanded=false
    private func perform(_ action:@escaping ()->Void) {
        expanded=false
        DispatchQueue.main.async { action() }
    }
    var body:some View {
        Button { expanded.toggle() } label:{
            HStack(spacing:6) {
                Image(systemName:"folder.fill").foregroundStyle(s.ready ? Ink.teal:Ink.coral)
                Text(s.archiveName).lineLimit(1).truncationMode(.middle)
                Image(systemName:"chevron.down").font(.system(size:10,weight:.semibold))
            }.font(.system(size:13,weight:.medium)).foregroundStyle(Ink.body).padding(.horizontal,8)
                .frame(maxWidth:166,minHeight:31,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(.plain).help(s.archiveFile?.path ?? tr("打开或新建存档", "Open or create an archive"))
            .popover(isPresented:$expanded,arrowEdge:.bottom) {
                archiveMenu()
            }
    }
    func archiveMenu(path:@escaping (URL)->String = { $0.path })->some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                PanelTitle(s.ready ? tr("当前存档", "Current archive"):tr("未打开存档", "No archive open"))
                Spacer()
                if s.ready { Label(tr("自动保存", "Autosave on"),systemImage:"checkmark.circle.fill").font(.system(size:12)).foregroundStyle(Ink.teal) }
            }
            if let file=s.archiveFile {
                Text(path(file)).font(.system(size:12)).foregroundStyle(Ink.sub)
                    .textSelection(.enabled).lineLimit(3).truncationMode(.middle).help(path(file))
                Button(tr("在访达中显示", "Show in Finder")) { perform(s.showArchiveInFinder) }.buttonStyle(.plain).foregroundStyle(Ink.teal)
            }
            Divider()
            VStack(spacing:7) {
                item(tr("打开存档…", "Open Archive…"),"folder","⌘O") { s.chooseArchive() }
                item(tr("新建存档…", "New Archive…"),"folder.badge.plus","⌘N") { s.chooseDestination(copy:false) }
                item(tr("存档另存为…", "Save Archive As…"),"doc.on.doc","⇧⌘S") { s.chooseDestination(copy:true) }.disabled(!s.ready)
            }.disabled(!s.canSwitchArchive)
            if !s.canSwitchArchive {
                Text(tr("请先停止录音或完成当前操作，再切换存档。", "Stop recording or finish the current task before switching archives.")).captionInk()
            }
            let other=s.recentFiles.filter { $0.path != s.archiveFile?.path }
            if !other.isEmpty {
                Divider()
                Text(tr("最近打开", "Recent archives")).captionInk()
                ScrollView {
                    VStack(alignment:.leading,spacing:8) {
                        ForEach(other,id:\.path) { file in
                            Button { perform { _ = s.loadFile(file) } } label:{
                                VStack(alignment:.leading,spacing:2) {
                                    Text(file.deletingLastPathComponent().lastPathComponent).fontWeight(.medium)
                                    Text(path(file)).captionInk(11)
                                }.lineLimit(1).truncationMode(.middle).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(!s.canSwitchArchive).help(file.path)
                        }
                    }
                }.frame(height:min(174,CGFloat(other.count)*42))
            }
        }.padding(18).frame(width:326)
    }
    func item(_ title:String,_ icon:String,_ shortcut:String,action:@escaping ()->Void) -> some View {
        Button { perform(action) } label:{
            HStack {
                Image(systemName:icon).frame(width:18)
                Text(title)
                Spacer()
                Text(shortcut).captionInk()
            }.frame(height:21).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
