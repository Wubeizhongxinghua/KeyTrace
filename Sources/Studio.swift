import SwiftUI

private func noteCountLabel(_ count:Int) -> String {
    let n = count.formatted()
    return tr("\(n) 次击键", count == 1 ? "1 note" : "\(n) notes")
}

struct Studio:View {
    @ObservedObject var s:Session
    @ObservedObject var t:Transport
    @AppStorage("keytrace.style") var style = 0
    @AppStorage("keytrace.horizon") var horizon = 4.0
    @AppStorage("keytrace.fxStrength") private var strength = 0.8
    @State private var choosingStyle = false
    @State private var focus = false
    private var palette:RollStyle { RollStyle(style) }
    @State private var seeking = false
    @State private var resume = false
    var body:some View {
        VStack(spacing:0) {
            if !focus { studioHeader }
            TimelineView(.animation(minimumInterval:1/60.0,paused:s.live ? !s.animating && !s.recording : !t.running)) { _ in
                let now = Timebase.now
                let position = s.live ? now : t.position
                ZStack(alignment:.top) {
                    RollView(notes:s.live ? s.roll.notes:t.notes,time:position,duration:t.duration,live:s.live,style:style,horizon:horizon,onKey:s.mouseKey,intensity:strength)
                    HStack {
                        if s.live {
                            if let n = s.lastHit, now-n.time < 9 {
                                Text(Format.pitch(n.data1) + tr("     力度 ", "     Velocity ") + String(n.data2)).digits(14,.semibold)
                            } else { Label(tr("实时演奏", "Live"),systemImage:"waveform").font(.system(size:13,weight:.medium)) }
                            if s.sustaining { Text(tr("延音", "Sustain")).font(.system(size:12)).padding(.horizontal,8).padding(.vertical,4).background(.white.opacity(0.15),in:Capsule()) }
                        } else if let take = s.review { Text(take.id == "example" ? Example.title : take.title).lineLimit(1).font(.system(size:14,weight:.medium)) }
                        Spacer()
                        if s.recording {
                            Circle().fill(Color(rgb:0xFF6569)).frame(width:8,height:8)
                            Text(Format.clock(now-s.recordStart,tenths:true)).digits(14)
                        } else if !s.live {
                            Text(Format.clock(t.position,tenths:true)).digits(14)
                        }
                        SmallIcon(focus ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right",focus ? tr("显示力度、速度和踏板", "Show velocity, tempo and pedals"):tr("专注琴键", "Focus on keyboard")) { focus.toggle() }
                    }.foregroundStyle(palette.text.opacity(0.89)).padding(.horizontal,18).padding(.top,12)
                    if s.live && s.lastHit==nil && !s.recording {
                        VStack(spacing:10) {
                            Image(systemName:"pianokeys").font(.system(size:36,weight:.light)).foregroundStyle(palette.paper ? Ink.teal : Color(rgb:0x8DE2DF))
                            Text(s.activeID == nil ? tr("连接 MIDI 钢琴，或点击下方琴键", "Connect a MIDI piano or click the keys below") : tr("弹奏钢琴，音符会从琴键升起", "Play your piano to see notes rise from the keys"))
                                .font(.system(size:16,weight:.medium))
                            Button { s.open(Example.take) } label: { Label(tr("预览示例演奏", "Preview Demo"),systemImage:"play.circle.fill") }
                                .buttonStyle(ActionStyle(fill:palette.paper ? Ink.teal:.white.opacity(0.13))).padding(.top,5)
                        }.foregroundStyle(palette.text.opacity(0.92)).frame(maxWidth:.infinity,maxHeight:.infinity).offset(y:-25)
                    }
                }
            }.frame(minHeight:164,maxHeight:.infinity).clipShape(RoundedRectangle(cornerRadius:14))
            if !focus { StudioTracks(s:s,t:t) }
            if s.live { liveControls } else { playback }
        }.padding(.horizontal,26).padding(.bottom,18).padding(.top,focus ? 18:0)
        .onDisappear { t.pause(); s.releaseMouse() }
    }
    var studioHeader:some View {
        HStack(spacing:14) {
            Text(s.live ? tr("实时演奏", "Live"):tr("录音回放", "Playback")).font(.system(size:20,weight:.semibold))
            if !s.live {
                Button { s.goLive() } label: { Label(tr("返回录音", "Back to Live"),systemImage:"arrow.uturn.left") }
                    .buttonStyle(.plain).foregroundStyle(Ink.teal)
                if let take=s.review,take.id != "example" { TakeMenu(s:s,take:take) }
            }
            Spacer()
            HStack(spacing:5) {
                Text(tr("轻", "Soft")).captionInk(11)
                VelocityKey(style:palette).frame(width:78,height:9)
                Text(tr("重", "Loud")).captionInk(11)
            }.help(tr("MIDI 力度 1–127 · 轻弹色浅，重弹色深", "MIDI velocity 1–127 · Darker colors indicate louder notes"))
            Button { choosingStyle.toggle() } label:{
                HStack(spacing:7) {
                    Image(systemName:"sparkles")
                    Text(tr("特效 · ", "Effects · ")+palette.name)
                    Image(systemName:"chevron.down").font(.system(size:10))
                }.font(.system(size:13,weight:.medium)).foregroundStyle(Ink.teal)
                    .padding(.horizontal,11).frame(height:31)
                    .background(.white,in:RoundedRectangle(cornerRadius:9))
                    .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(Ink.line))
            }.buttonStyle(.plain).fixedSize()
                .popover(isPresented:$choosingStyle) { EffectPanel(style:$style,strength:$strength) }
            HStack(spacing:6) {
                Text(tr("可视时长", "Time span")).captionInk().fixedSize()
                Slider(value:$horizon,in:2...8,step:0.5).frame(width:84)
                    .accessibilityLabel(tr("可视时长", "Visible time span"))
                Text(String(format:"%.1f s",horizon)).digits(12).foregroundStyle(Ink.body).frame(width:36)
            }
        }.frame(height:68)
    }
    var liveControls:some View {
        HStack(spacing:20) {
            VStack(alignment:.leading,spacing:5) {
                if s.recording {
                    TimelineView(.periodic(from:.now,by:0.1)) { _ in
                        Text(Format.clock(Timebase.now-s.recordStart,tenths:true) + "   ·   " + noteCountLabel(s.hitCount)).digits(16,.semibold)
                    }
                } else { Text(tr("MIDI 录音", "MIDI Recording")).font(.system(size:15,weight:.semibold)) }
                Text(s.micEnabled ? tr("同时保存系统默认输入的声音", "Also records audio from the default input") : tr("保存音符、力度、踏板和速度", "Records notes, velocity, pedals and tempo")).captionInk()
            }.frame(maxWidth:.infinity,alignment:.leading)
            Button { s.recording ? s.stopRecording():s.startRecording() } label: {
                Label(s.recording ? tr("停止并保存", "Stop & Save"):(s.requesting ? tr("等待授权", "Awaiting Access"):tr("开始录音", "Start Recording")),systemImage:s.recording ? "stop.fill":"record.circle")
                    .frame(minWidth:116)
            }.buttonStyle(ActionStyle(fill:Ink.coral,large:true)).disabled(!s.ready || s.requesting)
            HStack {
                Spacer()
                Toggle(tr("同时录麦克风", "Record Mic"),isOn:$s.micEnabled).toggleStyle(.switch).controlSize(.small).disabled(s.recording || s.requesting)
                SmallIcon("folder",tr("录音库", "Library")) { s.page = .library }
            }.frame(maxWidth:.infinity)
        }.padding(.top,20)
    }
    var playback:some View {
        VStack(spacing:10) {
            TimelineView(.animation(minimumInterval:1.0/30,paused:!t.running)) { _ in
                HStack(spacing:12) {
                    Text(Format.clock(t.position)).digits(12)
                    Slider(value:Binding(get:{ t.position },set:{ val in
                        if !seeking { resume=t.running; seeking=true; t.pause() }
                        t.seek(val)
                    }),in:0...max(0.01,t.duration),onEditingChanged:{ start in
                        if start && !seeking { resume=t.running; seeking=true; t.pause() }
                        if !start {
                            seeking=false
                            if resume && t.position < t.duration { t.play() }
                            resume=false
                        }
                    }).accessibilityLabel(tr("回放进度", "Playback position"))
                    Text(Format.clock(t.duration)).digits(12)
                }.foregroundStyle(Ink.body)
            }
            HStack {
                HStack(spacing:10) {
                    if t.hasAudio && (s.review?.noteCount ?? 0)>0 {
                        Segment(labels:["MIDI",tr("现场声音", "Audio")],index:Binding(get:{t.useAudio ? 1:0},set:{t.setAudio($0==1)}))
                    } else {
                        Label(s.review?.id=="example" ? tr("内置示例", "Demo") : t.hasAudio ? tr("现场声音", "Audio"):tr("MIDI 钢琴", "MIDI Piano"),systemImage:"waveform").captionInk()
                    }
                    Menu {
                        ForEach([0.5,0.75,1.0,1.25,1.5,2.0],id:\.self) { r in
                            Button(String(format:"%g×",r)) { t.setSpeed(r) }
                        }
                    } label:{ Text(String(format:"%g×",t.rate)).digits(13) }.fixedSize()
                        .accessibilityLabel(tr("回放速度", "Playback speed"))
                    Spacer()
                }.frame(maxWidth:.infinity)
                HStack(spacing:18) {
                    SmallIcon("backward.end.fill",tr("回到开头", "Go to beginning")) { t.seek(0) }
                    SmallIcon("gobackward.5",tr("后退 5 秒", "Skip back 5 seconds")) { t.seek(t.position-5) }
                    Button { t.running ? t.pause():t.play() } label: {
                        Image(systemName:t.running ? "pause.fill":"play.fill").font(.system(size:17)).foregroundStyle(.white).frame(width:44,height:44).background(Ink.teal,in:Circle())
                    }.buttonStyle(.plain).keyboardShortcut(.space,modifiers:[]).accessibilityLabel(t.running ? tr("暂停", "Pause"):tr("播放", "Play"))
                    SmallIcon("goforward.5",tr("前进 5 秒", "Skip ahead 5 seconds")) { t.seek(t.position+5) }
                    SmallIcon("stop.fill",tr("停止", "Stop")) { t.pause(); t.seek(0) }
                }
                HStack(spacing:9) {
                    Spacer()
                    Image(systemName:t.volume==0 ? "speaker.slash.fill":"speaker.wave.2.fill").foregroundStyle(Ink.body)
                    Slider(value:$t.volume,in:0...1).frame(width:104).accessibilityLabel(tr("回放音量", "Playback volume"))
                    SmallIcon("folder",tr("录音库", "Library")) { s.page = .library }
                }.frame(maxWidth:.infinity)
            }
        }.padding(.top,12)
    }
}

struct TakeMenu:View {
    @ObservedObject var s:Session
    let take:Take
    @ViewBuilder var actions:some View {
        Button(tr("在访达中显示录音文件", "Show in Finder")) {
            NSWorkspace.shared.activateFileViewerSelecting(s.recordingFiles(take))
        }.disabled(s.recordingFiles(take).isEmpty)
        Button(tr("重命名…", "Rename…")) { s.editing = take }
        if take.noteCount > 0 {
            Button(tr("导出 MIDI…", "Export MIDI…")) { s.export(take) }
            Button(tr("导出钢琴音频（M4A）…", "Export Piano Audio (M4A)…")) { s.bounce(take) }.disabled(s.recording)
        }
        if take.hasAudio { Button(tr("导出现场音频…", "Export Recorded Audio…")) { s.export(take,audio:true) } }
        Divider()
        Button(tr("删除录音…", "Delete Recording…"),role:.destructive) { s.removing=take }
    }
    var body:some View {
        Menu { actions } label:{ Image(systemName:"ellipsis.circle").font(.system(size:18)) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(tr("管理录音", "Manage recording")).accessibilityLabel(tr("管理录音", "Manage recording"))
    }
}
struct Library:View {
    @ObservedObject var s:Session
    @State private var search=""
    init(s:Session,search:String="") {
        self.s=s
        _search=State(initialValue:search)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:17) {
            HStack {
                Text(tr("录音库", "Library")).font(.system(size:22,weight:.semibold))
                Text(tr("\(s.takes.count) 个录音", s.takes.count == 1 ? "1 recording" : "\(s.takes.count) recordings")).captionInk()
                Spacer()
                HStack {
                    Image(systemName:"magnifyingglass").foregroundStyle(Ink.sub)
                    TextField(tr("按名称查找", "Search by name"),text:$search).textFieldStyle(.plain)
                    if !search.isEmpty { Button { search="" } label: { Image(systemName:"xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel(tr("清除搜索", "Clear search")) }
                }.padding(.horizontal,10).frame(width:203,height:32).background(.white,in:RoundedRectangle(cornerRadius:9))
                Button { s.goLive() } label:{ Label(s.recording ? tr("正在录音", "Recording"):tr("新建录音", "New Recording"),systemImage:"record.circle") }.buttonStyle(ActionStyle(fill:Ink.coral))
            }
            ScrollView {
                LazyVStack(spacing:9) {
                    ForEach(s.takes.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }) { take in
                        HStack(spacing:14) {
                            Button { s.open(take); s.transport.play() } label: {
                                Image(systemName:"play.fill").font(.system(size:14)).frame(width:39,height:39).foregroundStyle(Ink.teal).background(Ink.mint,in:Circle())
                            }.buttonStyle(.plain).disabled(s.recording).help(tr("播放", "Play"))
                                .accessibilityLabel(tr("播放", "Play") + " " + take.title)
                            Button { s.open(take) } label:{
                                HStack(spacing:23) {
                                    VStack(alignment:.leading,spacing:5) {
                                        Text(take.title).font(.system(size:15,weight:.semibold)).lineLimit(1)
                                        Text(Format.date(take.created,"yyyy年M月d日  HH:mm")).captionInk()
                                    }
                                    Spacer()
                                    Text(take.hasAudio ? (take.noteCount > 0 ? tr("MIDI + 音频", "MIDI + Audio"):tr("音频", "Audio")):"MIDI").font(.system(size:11,weight:.semibold)).foregroundStyle(Ink.teal).padding(.horizontal,9).padding(.vertical,4).background(Ink.mint,in:Capsule())
                                    Text(noteCountLabel(take.noteCount)).captionInk().frame(width:110,alignment:.trailing)
                                    Text(Format.clock(take.duration,tenths:true)).digits(14).frame(width:105,alignment:.trailing)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(s.recording)
                            TakeMenu(s:s,take:take)
                        }.sheetPanel(pad:17)
                    }
                    if s.takes.isEmpty || !search.isEmpty && !s.takes.contains(where:{ $0.title.localizedCaseInsensitiveContains(search) }) {
                        VStack(spacing:14) {
                            Image(systemName:"waveform").font(.system(size:43,weight:.light)).foregroundStyle(Ink.teal)
                            Text(search.isEmpty ? tr("还没有保存的录音", "No recordings yet"):tr("没有匹配的录音", "No matching recordings")).font(.system(size:20,weight:.semibold))
                            if search.isEmpty {
                                Text(tr("在录音室点「开始录音」，演奏结束后点「停止并保存」。", "In Studio, click “Start Recording” to begin, then “Stop & Save” when you finish.")).captionInk(14)
                                Button { s.open(Example.take) } label: { Label(tr("预览示例演奏", "Preview Demo"),systemImage:"play.circle.fill") }.buttonStyle(ActionStyle()).disabled(s.recording)
                            }
                        }.padding(.top,116)
                    }
                }
            }
        }.padding(28)
    }
}
