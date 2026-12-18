import SwiftUI
import AppKit

@main final class KeyTraceApp:NSObject,NSApplicationDelegate,NSWindowDelegate {
    private var window:NSWindow!
    private var session:Session!
    private var opening:URL?
    @MainActor static func main() {
        if let id = Bundle.main.bundleIdentifier, let existing = NSRunningApplication.runningApplications(withBundleIdentifier:id).first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated }) {
            NSWorkspace.shared.openApplication(at:existing.bundleURL ?? Bundle.main.bundleURL,configuration:.init())
            return
        }
        let app = NSApplication.shared
        let delegate=KeyTraceApp()
        app.setActivationPolicy(.regular)
        app.delegate=delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        AppAppearance.saved().apply()
        session=Session(opening:opening)
        installMenu()
        NotificationCenter.default.addObserver(self,selector:#selector(refreshLanguage),name:UIStrings.didChange,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(refreshAppearanceMenu),name:AppAppearance.didChange,object:nil)
        let visible=NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1200,height:840)
        let size=NSSize(width:min(1170,visible.width-36),height:min(860,visible.height-60))
        window=NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled,.resizable,.closable,.miniaturizable],backing:.buffered,defer:false)
        window.title="琴迹 · KeyTrace"
        window.titlebarAppearsTransparent=true
        window.titleVisibility = .hidden
        window.backgroundColor = .windowBackgroundColor
        window.isReleasedWhenClosed=false
        window.delegate=self
        let hosted=NSHostingView(rootView:LocalizedRoot(s:session))
        hosted.sizingOptions=[]
        window.contentView=hosted
        window.contentMinSize=NSSize(width:540,height:460)
        window.center()
        window.setFrameAutosaveName("KeyTrace.Main")
        showMain()
    }
    func application(_ application:NSApplication, open urls:[URL]) {
        guard let url=urls.first else { return }
        guard let session, window != nil else { opening=url; return }
        showMain()
        _=session.loadFile(url)
    }
    @objc func newArchive() { showMain(); session.chooseDestination(copy:false) }
    @objc func openArchive() { showMain(); session.chooseArchive() }
    @objc func copyArchive() {
        showMain()
        if session.ready { session.chooseDestination(copy:true) } else { session.chooseArchive() }
    }
    @objc func revealArchive() { session.showArchiveInFinder() }
    @objc func showMain() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        showMain()
        return true
    }
    func windowWillClose(_ notification:Notification) {
        session.transport.pause()
        session.releaseMouse()
        session.stopRecording()
        session.page = .overview
    }
    func applicationWillTerminate(_ notification:Notification) { session.shutdown() }
    @objc func overview() { showMain(); session.page = .overview }
    @objc func studio() { showMain(); session.page = .studio }
    @objc func library() { showMain(); session.page = .library }
    @objc func record() { showMain(); session.recording ? session.stopRecording() : session.startRecording() }
    @objc func bluetooth() { session.pair() }
    @objc private func refreshLanguage() {
        DispatchQueue.main.async { [weak self] in self?.installMenu() }
    }
    @objc private func useChinese() { UIStrings.choose(english:false) }
    @objc private func useEnglish() { UIStrings.choose(english:true) }
    private var appearanceItems:[NSMenuItem]=[]
    @MainActor @objc private func chooseAppearance(_ sender:NSMenuItem) {
        (sender.representedObject as? AppAppearance)?.choose()
    }
    @objc private func refreshAppearanceMenu() {
        let current=AppAppearance.saved()
        for item in appearanceItems {
            item.state=(item.representedObject as? AppAppearance)==current ? .on:.off
        }
    }
    private func installMenu() {
        let bar=NSMenu()
        func submenu(_ title:String)->NSMenu {
            let item=bar.addItem(withTitle:title,action:nil,keyEquivalent:"")
            let menu=NSMenu(title:title)
            item.submenu=menu
            return menu
        }
        let app=submenu(tr("琴迹","KeyTrace"))
        app.addItem(withTitle:tr("关于琴迹","About KeyTrace"),action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        app.addItem(.separator())
        app.addItem(withTitle:tr("隐藏琴迹","Hide KeyTrace"),action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:tr("退出琴迹","Quit KeyTrace"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let files=submenu(tr("文件","File"))
        files.addItem(withTitle:tr("新建存档…","New Archive…"),action:#selector(newArchive),keyEquivalent:"n").target=self
        files.addItem(withTitle:tr("打开存档…","Open Archive…"),action:#selector(openArchive),keyEquivalent:"o").target=self
        files.addItem(withTitle:tr("存档另存为…","Save Archive As…"),action:#selector(copyArchive),keyEquivalent:"S").target=self
        files.addItem(.separator())
        files.addItem(withTitle:tr("在访达中显示当前存档","Show Archive in Finder"),action:#selector(revealArchive),keyEquivalent:"").target=self
        let edit=submenu(tr("编辑","Edit"))
        for (title,command,key) in [(tr("撤销","Undo"),"undo:","z"),(tr("重做","Redo"),"redo:","Z"),(tr("剪切","Cut"),"cut:","x"),(tr("拷贝","Copy"),"copy:","c"),(tr("粘贴","Paste"),"paste:","v"),(tr("全选","Select All"),"selectAll:","a")] {
            edit.addItem(withTitle:title,action:Selector(command),keyEquivalent:key)
        }
        let menu=submenu(tr("练琴","Practice"))
        for (title,action,key) in [(tr("练习概览","Overview"),#selector(overview),"1"),(tr("录音室","Studio"),#selector(studio),"2"),(tr("录音库","Library"),#selector(library),"3"),(tr("开始录音或停止并保存","Start Recording or Stop & Save"),#selector(record),"r"),(tr("蓝牙 MIDI 配置…","Bluetooth MIDI Setup…"),#selector(bluetooth),"b")] {
            menu.addItem(withTitle:title,action:action,keyEquivalent:key).target=self
        }
        let appearance=submenu(tr("外观","Appearance"))
        appearanceItems=AppAppearance.allCases.map { mode in
            let item=appearance.addItem(withTitle:mode.label,action:#selector(chooseAppearance(_:)),keyEquivalent:"")
            item.representedObject=mode
            item.image=NSImage(systemSymbolName:mode.symbol,accessibilityDescription:nil)
            item.target=self
            return item
        }
        refreshAppearanceMenu()
        let language=submenu("语言 / Language")
        let chinese=language.addItem(withTitle:"简体中文",action:#selector(useChinese),keyEquivalent:"")
        let english=language.addItem(withTitle:"English",action:#selector(useEnglish),keyEquivalent:"")
        english.target=self
        chinese.target=self
        english.state=UIStrings.english ? .on:.off
        chinese.state=UIStrings.english ? .off:.on
        let win=submenu(tr("窗口","Window"))
        win.addItem(withTitle:tr("显示琴迹","Show KeyTrace"),action:#selector(showMain),keyEquivalent:"0").target=self
        win.addItem(withTitle:tr("最小化","Minimize"),action:#selector(NSWindow.miniaturize(_:)),keyEquivalent:"m")
        win.addItem(withTitle:tr("关闭窗口并继续统计","Close Window and Keep Tracking"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        NSApp.windowsMenu=win
        NSApp.mainMenu=bar
    }
}
