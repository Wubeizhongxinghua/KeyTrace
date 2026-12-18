import AppKit
import SwiftUI

/// Capture the app's views using a scratch copy of the distributed archive.
/// Captions and the positioning of popovers belong to this documentation tool.
@main @MainActor struct Demo {
    static let fm = FileManager.default
    static let width=1144
    static let out=URL(fileURLWithPath:CommandLine.arguments[2])
    static let enabled=Set(CommandLine.arguments.dropFirst(3))
    static let window=NSWindow(contentRect:NSRect(x:0,y:0,width:width,height:806),
                               styleMask:[.borderless],backing:.buffered,defer:false)
    static let view=NSHostingView(rootView:AnyView(EmptyView()))
    static var title=""
    static var index=0
    static var list=""
    static var height=806
    static var context=0
    static func start(_ name:String,_ h:Int=806)->Bool {
        guard enabled.isEmpty || enabled.contains(name) else { return false }
        title=name
        height=h
        index=0
        list="ffconcat version 1.0\n"
        window.setContentSize(NSSize(width:width,height:height))
        return true
    }
    static func done() throws {
        try list.write(to:out.appendingPathComponent(title+".ffconcat"),atomically:true,encoding:.utf8)
        print(title,index)
    }
    static func frame<V:View>(_ page:V,_ caption:String,_ seconds:Double=1.4,
                              overlay:AnyView?=nil,anchor:Alignment = .center,
                              refresh:Bool=true) throws {
        if refresh { context+=1 }
        let screen = VStack(spacing:0) {
            page.frame(maxWidth:.infinity,maxHeight:.infinity).background(Ink.paper)
                .overlay(alignment:anchor) {
                    if let overlay {
                        ZStack(alignment:anchor) {
                            Color.black.opacity(0.16)
                            overlay.fixedSize().background(Ink.panel,in:RoundedRectangle(cornerRadius:14))
                            .shadow(color:.black.opacity(0.18),radius:15,y:5)
                                .padding(.horizontal,32).padding(.top,anchor == .center ? 0:54)
                        }
                    }
                }
            HStack(spacing:13) {
                Image(systemName:"pianokeys").foregroundStyle(Color(rgb:0x8DE4CB))
                Text(caption).lineLimit(1).minimumScaleFactor(0.78)
                Spacer()
                Text("KeyTrace").opacity(0.70)
            }.padding(.horizontal,26).frame(height:46)
                .font(.system(size:16,weight:.medium)).foregroundStyle(.white)
                .background(Color(rgb:0x102F36))
        }.frame(width:CGFloat(width),height:CGFloat(height))
            .foregroundStyle(Ink.title).tint(Ink.teal).environment(\.locale,UIStrings.locale)
            // The GIF bitmap stores one pixel per point, including on Retina Macs.
            .environment(\.displayScale,1)
            .id(context)
        view.rootView=AnyView(screen)
        RunLoop.main.run(until:Date().addingTimeInterval(refresh ? 0.09:0.024))
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        try autoreleasepool {
            let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,
                                        bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,
                                        colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            view.cacheDisplay(in:view.bounds,to:bitmap)
            let file="\(title)-\(index).png"
            try bitmap.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(file))
            list+="file '\(file)'\nduration \(seconds)\n"
            index+=1
        }
    }
    static func page<V:View>(_ s:Session,_ body:V)->some View {
        VStack(spacing:0) {
            Root(s:s).header
            Divider()
            body.frame(maxWidth:.infinity,maxHeight:.infinity)
        }
    }
    // Keep the GIF canvas fixed. Lay the native views out again at each size.
    static func resize(_ s:Session,from:(Int,Int),to:(Int,Int),caption:String,
                       playbackStart:Double?=nil) throws {
        let steps=12
        for i in 0...steps {
            let x=Double(i)/Double(steps)
            let u=x*x*(3-2*x)
            func dimension(_ a:Int,_ b:Int)->CGFloat {
                CGFloat(a)+CGFloat((Double(b-a)*u/2).rounded()*2)
            }
            if let playbackStart { s.transport.seek(playbackStart+Double(i)*0.12) }
            let window=Root(s:s)
                .frame(width:dimension(from.0,to.0),height:dimension(from.1,to.1))
                .clipShape(RoundedRectangle(cornerRadius:12))
                .shadow(color:Ink.title.opacity(0.18),radius:10,y:3)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .background(Color(rgb:0xE1EAE9))
            try frame(window,caption,i==0 ? 1.24 : i==steps ? 1.96:0.12,refresh:i==0)
        }
    }
    static func main() throws {
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.appearance=NSAppearance(named:.aqua)
        let english=CommandLine.arguments[1]=="en"
        UIStrings.english=english
        let base=fm.temporaryDirectory.appendingPathComponent("KeyTrace-Demo-"+UUID().uuidString)
        try fm.createDirectory(at:base,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:base) }
        let sample=base.appendingPathComponent("Classical")
        try fm.copyItem(at:URL(fileURLWithPath:"Examples/Classical"),to:sample)
        let s=Session(directory:sample,isolated:true)
        defer { s.shutdown() }
        guard let bach=s.takes.first(where:{$0.title.contains("846") && $0.hasAudio}),
              let winter=s.takes.first(where:{$0.title.contains("Winter Wind") && $0.hasAudio}),
              let fast=s.takes.first(where:{$0.title.contains("10/1")}),
              let moon=s.takes.first(where:{$0.title.contains("27/2")}) else { fatalError("Invalid sample archive") }
        let t=s.transport
        view.sizingOptions=[]
        window.contentView=view
        window.setFrameOrigin(NSPoint(x:-5000,y:0))
        window.orderFrontRegardless()
        let original=s.days
        if let latest=original.keys.max() { s.today=latest }
        if start("effects",866) {
            s.open(fast)
            let suite="KeyTrace.Effects."+UUID().uuidString
            let settings=UserDefaults(suiteName:suite)!
            defer { settings.removePersistentDomain(forName:suite) }
            for style in RollStyle.allCases {
                settings.set(style.rawValue,forKey:"keytrace.style")
                for k in 0..<10 {
                    t.seek(1.83+Double(k)*0.12)
                    let scene=Root(s:s).defaultAppStorage(settings)
                    try frame(scene,style.name+"    /    "+style.detail,0.12,refresh:k==0)
                }
            }
            try done()
        }
        s.goLive()
        s.page = .overview
        if enabled.contains("resize") && start("resize",862) {
            let wide=(1096,776)
            try resize(s,from:wide,to:(640,776),caption:tr("练习日历 · 窄窗分成上下两组，每一天都保持正方形","Calendar · Days stay square as the year wraps into two rows"))
            s.open(winter)
            t.setAudio(false)
            try resize(s,from:(540,460),to:wide,caption:tr("录音室 · 小窗口里仍可定位、变速和切换音源","Studio · Seek, change speed and switch audio even at the smallest size"),playbackStart:18.68)
            s.goLive()
            s.page = .library
            try resize(s,from:wide,to:(640,776),caption:tr("录音库 · 窄窗把录音信息移到曲名下方","Library · Recording details move below the title in a narrow window"))
            s.page = .overview
            try done()
        }
        if start("overview",1144) {
            let past=original.keys.sorted(by:>).dropFirst(4).first
            for (i,label) in [tr("从每一天的练习时长开始","Start with daily practice time"),
                              tr("点选一天，联动查看每个琴键","Select a day to update every chart"),
                              tr("最近 7 天 · 固定中央 C","Last 7 days · Pin middle C"),
                              tr("切换到平均力度","Switch to average velocity"),
                              tr("最近 30 天 · 比较八度和力度分布","Last 30 days · Compare octaves and the velocity histogram"),
                              tr("查看存档里的全部练习","See all practice in the archive")].enumerated() {
                s.heatMode=i==3 || i==4 ? 1:0
                let body=Overview(s:s,span:[0,0,1,1,2,3][i],chosen:i==1 ? past:nil,pinned:[2,3,4].contains(i) ? 60:nil)
                try frame(page(s,body),label,1.75)
            }
            s.heatMode=0
            try done()
        }
        if start("setup") {
            try frame(Root(s:s),tr("点击右上角地球图标切换语言","Use the globe to switch languages"))
            UIStrings.english = !english
            try frame(Root(s:s),tr("简体中文","English"),1.2)
            UIStrings.english=english
            try frame(Root(s:s),tr("打开 MIDI 输入菜单和蓝牙配置入口","Find Bluetooth setup in the MIDI input menu"),2,
                      overlay:AnyView(DevicePanel(s:s)),anchor:.topTrailing)
            let ports=[MIDIHub.Source(id:1,name:"Digital Piano",transport:.usb),
                       MIDIHub.Source(id:2,name:"MIDI Interface",transport:.usb),
                       MIDIHub.Source(id:3,name:"Piano BT",transport:.bluetooth)]
            let panel=DevicePanel(s:s).panel(sources:ports,selected:nil,automatic:true)
            try frame(Root(s:s),tr("模拟端口 · 一台 USB 琴自动连接，多个输入可手动选择","Simulated ports · Choose the piano when several USB inputs are available"),2.6,
                      overlay:AnyView(panel),anchor:.topTrailing)
            for seconds in [30,60] {
                s.idle=Double(seconds)
                try frame(Root(s:s),tr("按练习习惯调整停顿阈值","Set the pause limit for practice tracking"),1.65,
                          overlay:AnyView(AppSettings(s:s)),anchor:.topTrailing)
            }
            try done()
        }
        if start("appearance",866) {
            let suite="KeyTrace.DemoAppearance."+UUID().uuidString
            let settings=UserDefaults(suiteName:suite)!
            defer { settings.removePersistentDomain(forName:suite) }
            for mode in [AppAppearance.system,.light,.dark] {
                mode.choose(in:settings)
                try frame(Root(s:s),tr("外观","Appearance")+"  /  "+mode.label,1.65,
                          overlay:AnyView(AppSettings(s:s).defaultAppStorage(settings)),anchor:.topTrailing)
            }
            try frame(Root(s:s),tr("黑夜 · 查看日历和琴键热图","Dark · Calendar and keyboard heatmap"),1.8)
            s.open(winter)
            t.seek(18.68)
            try frame(Root(s:s),tr("黑夜 · 录音室","Dark · Studio"),1.7)
            s.goLive()
            s.page = .library
            try frame(Root(s:s),tr("黑夜 · 录音库","Dark · Library"),1.7)
            AppAppearance.light.apply()
            s.page = .overview
            try done()
        }
        if start("archives") {
            func archives(_ caption:String) throws {
                let menu=ArchivePicker(s:s).archiveMenu { url in
                    "…/"+url.deletingLastPathComponent().lastPathComponent+"/"+url.lastPathComponent
                }
                try frame(Root(s:s),caption,2.0,overlay:AnyView(menu),anchor:.topLeading)
            }
            try archives(tr("左上角文件夹 · 当前存档自动保存","The top-left folder shows the active archive"))
            try s.newArchive(at:base.appendingPathComponent(tr("我的练习","My Practice")))
            try archives(tr("⌘N    新建空白存档","⌘N    Create an empty practice archive"))
            try s.openArchive(sample)
            try archives(tr("⌘O    打开古典曲目示例存档","⌘O    Open the Classical archive"))
            try s.saveArchiveAs(at:base.appendingPathComponent(tr("古典曲目 副本","Classical Copy")))
            try archives(tr("⇧⌘S    复制数据与录音，切换到新副本","⇧⌘S    Copy data and recordings, then switch to the copy"))
            try s.openArchive(sample)
            precondition(s.takes.count==7 && s.days==original)
            try done()
        }
        if start("recording") {
            s.goLive()
            s.setTempo(.init(subdivision:2,reference:126))
            try frame(Root(s:s),tr("点击虚拟琴键试音，或连接 MIDI 钢琴","Try the onscreen keys or connect a MIDI piano"))
            s.micEnabled=true
            try frame(Root(s:s),tr("可选用麦克风同时录制现场声音","Optionally capture the microphone alongside MIDI"))
            s.micEnabled=false
            s.startRecording()
            let events=Example.events
            var cursor=0
            for i in 0..<38 {
                let time=s.recordStart+Double(i)*0.16
                if Timebase.now<time { RunLoop.main.run(until:Date().addingTimeInterval(time-Timebase.now)) }
                while cursor<events.count && events[cursor].time<=Timebase.now-s.recordStart {
                    var e=events[cursor]
                    e.time+=s.recordStart
                    s.receive(e,physical:false)
                    cursor+=1
                }
                try frame(Root(s:s),tr("⌘R    正在录制示例 MIDI · 音符、力度、速度与踏板","⌘R    Recording simulated MIDI · Notes, velocity, tempo and pedals"),0.16,refresh:i==0)
            }
            s.stopRecording()
            if let recorded=s.review {
                s.rename(recorded,title:tr("浮光 · 录音示例","Glimmer · Demo take"))
                try frame(Root(s:s),tr("停止并保存后，直接进入回放","Stop & Save opens playback"))
                s.goLive()
                s.delete(recorded)
            }
            try done()
        }
        if start("playback") {
            s.open(bach)
            t.setAudio(false)
            for k in 0..<20 {
                if k==9 { t.setSpeed(0.5) }
                if k==14 { t.setAudio(true); t.volume=0.4 }
                t.seek(2.2+Double(min(k,9))*0.16+Double(max(0,k-9))*0.08)
                let caption=k<9 ? tr("回放 MIDI · 钢琴卷帘与力度同步","Play MIDI · Notes and velocity share one timeline"):
                    k<14 ? tr("半速回听","Listen at half speed"):tr("切换到音频 · 调整音量","Switch to audio and adjust the volume")
                try frame(Root(s:s),caption,0.16,refresh:k==0)
            }
            t.seek(t.position+5)
            try frame(Root(s:s),tr("向前跳 5 秒或拖动播放位置","Skip 5 seconds or drag the playhead"))
            let config=s.tempoConfig
            try frame(Root(s:s),tr("参考速度与分拍 · 点按测速或手动调整","Reference tempo · Tap the beat or choose a subdivision"),2.2,
                      overlay:AnyView(TempoSettings(s:s,config:config)))
            s.open(winter)
            t.setAudio(false)
            t.setSpeed(1)
            let fastStart=s.playbackTrack.tempo.first(where:{$0.bpm>120})?.time ?? 18
            for step in 0..<16 {
                t.seek(fastStart+Double(step)*0.12)
                try frame(Root(s:s),tr("肖邦 · 冬风练习曲     /     从慢引子跳到快板","Chopin · Winter Wind     /     Seek from the introduction to the Allegro"),0.12,refresh:step==0)
            }
            s.open(moon)
            t.seek(4.2)
            let panel=EffectPanel(style:.constant(0),strength:.constant(0.8))
            try frame(Root(s:s),tr("调整特效强度与可视时长","Adjust effect intensity and time span"),1.7,overlay:AnyView(panel))
            for full in [true,false] {
                let at=s.playbackTrack.strikes.first(where:{$0.time>5}) ?? s.playbackTrack.strikes[0]
                t.seek(at.time)
                let span=full ? t.duration:min(t.duration,20)
                let left=max(0,min(t.duration-span,at.time-span/2))
                let x=(at.time-left)/span
                let y=56-23*Double(at.data2)/127
                let studio=Studio(s:s,t:t,initialFull:full,initialHover:CGPoint(x:x,y:y))
                try frame(page(s,studio),full ? tr("全段 · 悬停查看力度","Show all · Hover to inspect velocity"):
                            tr("局部 · 点击任意轨道跳转","Zoom in · Click a track to seek"),1.6)
            }
            try done()
        }
        if start("library",786) {
            s.goLive()
            s.page = .library
            try frame(Root(s:s),tr("录音库 · 打开演奏或直接播放","Library · Open a take or play it instantly"))
            for text in ["B","BW","BWV"] {
                try frame(page(s,Library(s:s,search:text)),tr("输入曲名筛选录音","Filter recordings by title"),text=="BWV" ? 1.3:0.28)
            }
            let menu=VStack(alignment:.leading,spacing:14) {
                TakeMenu(s:s,take:bach).actions
            }.buttonStyle(.plain).padding(20)
            try frame(Root(s:s),tr("导出 MIDI、合成钢琴音频或原始音频","Export MIDI, rendered piano audio or the original audio"),2.1,
                      overlay:AnyView(menu),anchor:.topTrailing)
            let name=tr("巴赫 · C 大调前奏曲","Bach · Prelude in C")
            try frame(Root(s:s),tr("重命名录音","Rename a recording"),1.5,overlay:AnyView(EditTitle(s:s,take:bach,title:name)))
            s.rename(bach,title:name)
            try frame(Root(s:s),tr("仅更改显示名称，保留原始文件","The title changes while the files keep their names"))
            s.delete(fast)
            try frame(Root(s:s),tr("从副本删除一段录音，练习统计保留","Delete a take from the copy and keep practice statistics"))
            precondition(s.days==original)
            try done()
        }
        window.orderOut(nil)
    }
}
