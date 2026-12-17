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
                }.padding(.horizontal,24).padding(.vertical,4).foregroundStyle(Color(rgb:0x923E30)).background(Color(rgb:0xFFF1E7))
            }
            Group {
                switch s.page {
                case .overview: Overview(s:s).id(s.archiveFile)
                case .studio: Studio(s:s,t:s.transport)
                case .library: Library(s:s)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.foregroundStyle(Ink.title).tint(Ink.teal).background(Ink.paper)
            .preferredColorScheme(.light)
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
        }.frame(height:56).background(.white)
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
            SmallIcon("slider.horizontal.3",tr("计时与数据设置","Timing & data settings")) { rules = true }
                .foregroundStyle(Ink.body).popover(isPresented:$rules) { RulesView(s:s) }
        }.padding(.horizontal,wide ? 27:14)
    }
}
struct DevicePanel:View {
    @ObservedObject var s:Session
    var body:some View {
        VStack(alignment:.leading,spacing:13) {
            PanelTitle(tr("MIDI 输入","MIDI Input"))
            if s.hub.sources.isEmpty {
                Text(tr("还没有可用的 MIDI 输入。用 USB 连接钢琴，或在蓝牙 MIDI 配置里配对。","No MIDI sources. Connect a USB keyboard or pair your piano in Bluetooth MIDI Setup.")).captionInk(13).lineSpacing(3)
            } else {
                ScrollView {
                    VStack(spacing:8) {
                        ForEach(s.hub.sources,id:\.id) { item in
                            Button {
                                s.hub.select(item.id)
                                s.showOptions=false
                            } label:{
                                HStack {
                                    Image(systemName:"pianokeys")
                                    Text(item.name).lineLimit(1).truncationMode(.middle).help(item.name)
                                    Spacer()
                                    if s.activeID==item.id { Image(systemName:"checkmark").foregroundStyle(Ink.teal) }
                                }.frame(height:23).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(height:min(CGFloat(s.hub.sources.count)*31,217))
                if s.activeID != nil {
                    Button(tr("暂停接收 MIDI","Pause MIDI input")) { s.hub.select(nil); s.showOptions=false }.buttonStyle(.plain).foregroundStyle(Ink.sub)
                }
            }
            Divider()
            HStack {
                Button { s.showOptions=false; s.pair() } label:{ Label(tr("蓝牙 MIDI 配置","Bluetooth MIDI Setup"),systemImage:"antenna.radiowaves.left.and.right") }.buttonStyle(ActionStyle())
                Spacer()
                SmallIcon("arrow.clockwise",tr("重新扫描","Rescan")) { s.hub.start() }
            }
        }.padding(19).frame(width:307)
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
