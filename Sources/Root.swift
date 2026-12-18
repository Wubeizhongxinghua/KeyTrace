import SwiftUI

struct LocalizedRoot:View {
    @ObservedObject var s:Session
    @State private var english=UIStrings.english
    var body:some View {
        Root(s:s).id(english).environment(\.locale,UIStrings.locale)
            .onReceive(NotificationCenter.default.publisher(for:UIStrings.didChange)) { _ in
                english=UIStrings.english
            }
    }
}

struct Root:View {
    @ObservedObject var s:Session
    @State private var rules=false
    var body:some View {
        VStack(spacing:0) {
            header
            Divider().overlay(Ink.line)
            if !s.ready {
                let warning=Text(tr("当前没有可写存档，练习统计已暂停。","No writable archive. Tracking paused."))
                let buttons=HStack(spacing:10) {
                    Button(tr("打开存档…","Open Archive…")) { s.chooseArchive() }
                    Button(tr("新建存档…","New Archive…")) { s.chooseDestination(copy:false) }
                }
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:14) { warning; buttons }
                    VStack(spacing:5) { warning; buttons }
                }.padding(.vertical,8).padding(.horizontal,12)
            }
            if let msg=s.issue {
                HStack {
                    Image(systemName:"exclamationmark.circle.fill")
                    Text(msg).lineLimit(3)
                    Spacer()
                    SmallIcon("xmark",tr("关闭提示","Dismiss")) { s.issue=nil }
                }.padding(.horizontal,24).padding(.vertical,4).foregroundStyle(Color(rgb:0x923E30,dark:0xFFCAB4)).background(Color(rgb:0xFFF1E7,dark:0x452F2C))
            }
            Group {
                switch s.page {
                case .overview: Overview(s:s).id(s.archiveFile)
                case .studio: Studio(s:s,t:s.transport)
                case .library: Library(s:s)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.foregroundStyle(Ink.title).tint(Ink.teal).background(Ink.paper)
            .sheet(isPresented:Binding(get:{s.rendering != nil},set:{_ in})) {
                VStack(alignment:.leading,spacing:14) {
                    PanelTitle(tr("正在导出钢琴音频","Rendering piano audio"))
                    ProgressView(value:s.rendering ?? 0)
                    HStack {
                        Text("\(Int((s.rendering ?? 0)*100))%").digits(12)
                        Spacer()
                        Button(tr("取消","Cancel")) { s.cancelRender() }
                    }
                }.frame(width:320).padding(23).interactiveDismissDisabled()
            }
            .sheet(item:$s.editing) { item in EditTitle(s:s,take:item,title:item.title) }
            .alert(tr("删除这段录音？","Delete this recording?"),isPresented:Binding(get:{ s.removing != nil },set:{ if !$0 { s.removing=nil } }),presenting:s.removing) { take in
                Button(tr("取消","Cancel"),role:.cancel) {}
                Button(tr("删除","Delete"),role:.destructive) { s.delete(take) }
            } message: { take in Text(tr("「\(take.title)」的录音将永久删除。每天的练习统计会保留。","“\(take.title)” will be permanently deleted. Your daily practice statistics will be kept.")) }
    }
    var header:some View {
        GeometryReader { geo in
            navigation(width:geo.size.width)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
        }.frame(height:56).background(Ink.panel)
    }
    private func navigation(width:CGFloat)->some View {
        let narrow=width<752
        let wide=width>=960
        let mark:CGFloat=wide ? 34:28
        return HStack(spacing:wide ? 10:7) {
            HStack(spacing:10) {
                Mark().frame(width:mark,height:mark).accessibilityLabel(tr("琴迹","KeyTrace"))
                if wide {
                    Text(tr("琴迹","KeyTrace")).fixedSize().font(.system(size:19,weight:.bold))
                    Divider().frame(height:20)
                }
                ArchivePicker(s:s).frame(maxWidth:wide ? 166:144,alignment:.leading)
            }
            Spacer(minLength:1)
            HStack(spacing:4) {
                ForEach(Page.allCases,id:\.self) { p in
                    let chosen = s.page==p
                    Button { s.page=p } label: {
                        HStack(spacing:7) {
                            Image(systemName:p.symbol).font(.system(size:14,weight:.medium))
                            if !narrow {
                                Text(p.label).lineLimit(1).font(.system(size:14,weight:chosen ? .semibold:.medium))
                            }
                            if p == .studio && s.recording { Circle().fill(Ink.coral).frame(width:7,height:7) }
                        }.foregroundStyle(chosen ? Ink.teal:Ink.body)
                            .padding(.horizontal,wide && !UIStrings.english ? 15:10).frame(minWidth:38,minHeight:35).contentShape(Rectangle())
                            .background(chosen ? Ink.mint:.clear,in:RoundedRectangle(cornerRadius:10))
                    }.buttonStyle(.plain).help(p.label).accessibilityLabel(p.label).accessibilityAddTraits(chosen ? .isSelected:[])
                }
            }.fixedSize(horizontal:true,vertical:false)
            Spacer(minLength:1)
            Button { s.showOptions.toggle() } label:{
                HStack(spacing:7) {
                    Circle().fill(s.name == nil ? Color(rgb:0xC78E46) : Color(rgb:0x149F74)).frame(width:8,height:8)
                    Text(s.name ?? (narrow ? "MIDI":tr("连接 MIDI","Connect MIDI")))
                        .lineLimit(1).truncationMode(.middle).font(.system(size:12,weight:.medium))
                        .frame(maxWidth:wide ? 143 : narrow ? 70:105)
                        .fixedSize(horizontal:true,vertical:false)
                    Image(systemName:"chevron.down").font(.system(size:10,weight:.medium))
                }.foregroundStyle(Ink.body).padding(.horizontal,11).frame(height:31).overlay(Capsule().strokeBorder(Ink.line))
            }.buttonStyle(.plain).help(s.name ?? tr("连接 MIDI","Connect MIDI")).popover(isPresented:$s.showOptions,arrowEdge:.bottom) { DevicePanel(s:s) }
            Button { UIStrings.choose(english:!UIStrings.english) } label: {
                HStack(spacing:4) {
                    Image(systemName:"globe")
                    Text(tr("EN","中")).font(.system(size:12,weight:.medium))
                }.frame(height:31).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(Ink.body).help(tr("Switch to English","切换为简体中文"))
            SmallIcon("slider.horizontal.3",tr("外观、计时与数据设置","Appearance, timing & data settings")) { rules = true }
                .foregroundStyle(Ink.body).popover(isPresented:$rules) { AppSettings(s:s) }
        }.padding(.horizontal,wide ? 27:14)
    }
}
struct AppSettings:View {
    @ObservedObject var s:Session
    var body:some View {
        VStack(spacing:0) {
            AppearancePicker().padding(.horizontal,20).padding(.vertical,14)
            Divider()
            RulesView(s:s)
        }.frame(width:400).foregroundStyle(Ink.title)
    }
}

struct DevicePanel:View {
    @ObservedObject var s:Session
    var body:some View {
        panel(sources:s.hub.sources,selected:s.activeID,automatic:s.hub.isAutomatic)
    }
    func panel(sources:[MIDIHub.Source],selected:Int32?,automatic:Bool)->some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                PanelTitle(tr("MIDI 输入","MIDI Input"))
                Spacer()
                Button { s.hub.start() } label:{
                    Label(tr("重新扫描","Rescan"),systemImage:"arrow.clockwise")
                }.buttonStyle(.plain).foregroundStyle(Ink.teal)
            }
            Button { s.hub.selectAutomatic() } label: {
                HStack {
                    Image(systemName:"cable.connector")
                    Text(tr("自动连接 · USB 优先","Auto-connect · Prefer USB"))
                    Spacer()
                    if automatic { Image(systemName:"checkmark") }
                }.padding(.horizontal,10).frame(height:33)
                    .background(automatic ? Ink.mint:Ink.empty,in:RoundedRectangle(cornerRadius:8))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(automatic ? Ink.teal:Ink.body)
                .accessibilityAddTraits(automatic ? .isSelected:[])
            if selected == nil {
                if s.hub.isPaused {
                    Text(tr("已暂停接收。选择输入端口或恢复自动连接。","Input paused. Select a port or resume auto-connect.")).captionInk(13)
                } else if !automatic {
                    Text(tr("等待所选设备重新连接，也可选择其他输入。","Waiting for your device to reconnect. You can also choose another input.")).captionInk(13)
                } else if !sources.isEmpty {
                    Text(tr("请选择钢琴使用的 MIDI 输入端口。","Choose the MIDI input for your piano.")).captionInk(13)
                }
            }
            if sources.isEmpty {
                Text(tr("用 USB 数据线把钢琴的 USB TO HOST 口接到 Mac。使用 USB MIDI 接口时，把钢琴的 MIDI OUT 接到接口的 MIDI IN。","Connect USB TO HOST to your Mac with a USB data cable. For a USB MIDI interface, connect the piano’s MIDI OUT to the interface’s MIDI IN."))
                    .captionInk(13).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            } else {
                ScrollView {
                    VStack(spacing:4) {
                        ForEach(sources,id:\.id) { item in
                            Button {
                                s.hub.select(item.id)
                                s.showOptions=false
                            } label:{
                                HStack(spacing:8) {
                                    Image(systemName:"pianokeys")
                                    Text(item.name).lineLimit(1).truncationMode(.middle).help(item.name)
                                    Spacer(minLength:1)
                                    Text(item.transport == .usb ? "USB" : item.transport == .bluetooth ? tr("蓝牙","Bluetooth") : "MIDI")
                                        .font(.system(size:11,weight:.semibold))
                                        .padding(.horizontal,7).padding(.vertical,3).background(Ink.empty,in:Capsule())
                                    if selected==item.id { Image(systemName:"checkmark.circle.fill").foregroundStyle(Ink.teal) }
                                }.frame(height:30).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityAddTraits(selected==item.id ? .isSelected:[])
                        }
                    }
                }.frame(height:min(CGFloat(sources.count)*34,136))
                if selected != nil {
                    Button(tr("暂停接收 MIDI","Pause MIDI input")) { s.hub.select(nil); s.showOptions=false }
                        .buttonStyle(.plain).foregroundStyle(Ink.sub)
                }
            }
            Divider()
            Button { s.showOptions=false; s.pair() } label:{
                Label(tr("蓝牙 MIDI 配置","Bluetooth MIDI Setup"),systemImage:"antenna.radiowaves.left.and.right")
            }.buttonStyle(ActionStyle())
        }.padding(18).frame(width:344).foregroundStyle(Ink.title)
    }
}
struct EditTitle:View {
    @ObservedObject var s:Session
    let take:Take
    @State var title:String
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            PanelTitle(tr("录音名称","Recording name"))
            TextField(tr("名称","Name"),text:$title).textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(tr("取消","Cancel")) { s.editing=nil }.keyboardShortcut(.cancelAction)
                Button(tr("保存","Save")) { s.rename(take,title:title); s.editing=nil }
                    .keyboardShortcut(.defaultAction).disabled(title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(23).frame(width:380)
    }
}
