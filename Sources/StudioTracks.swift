import SwiftUI

struct StudioTracks:View {
    @ObservedObject var s:Session
    @ObservedObject var t:Transport
    private let short:Bool
    private static let chartHeight:CGFloat = 125
    private static func padding(short:Bool)->CGFloat { short ? 4:9 }
    private static func gap(short:Bool)->CGFloat { short ? 6:10 }
    static func height(short:Bool)->CGFloat { chartHeight + 2*padding(short:short) + gap(short:short) }
    init(s:Session,t:Transport,full:Bool=false,hover:CGPoint?=nil,short:Bool=false) {
        self.short=short
        self.s=s
        self.t=t
        _full=State(initialValue:full)
        _hover=State(initialValue:hover)
        _hoverWidth=State(initialValue:750)
    }
    @State private var hover:CGPoint?
    @State private var hoverWidth:CGFloat=1
    private let velocityLane:ClosedRange<CGFloat>=29...59
    @State private var settings=false
    @State private var full=false
    private static let shades = [
        Color(rgb:0x287FAB,dark:0x73C5EE),
        Color(rgb:0x835CAF,dark:0xCBA8F7),
        Color(rgb:0xBE7933,dark:0xF2B573)
    ]
    private static let hoverLine = Color(rgb:0xCF7726,dark:0xFFB665)
    var body:some View {
        TimelineView(.animation(minimumInterval:1/24.0,paused:s.live ? !s.animating && !s.recording : !t.running)) { _ in
            let current=s.live ? Timebase.now : t.position
            let performance=s.live ? s.liveTrack:s.playbackTrack
            let span=window(at:current)
            let query:Double=hover.map { span.lowerBound+Double($0.x)*(span.upperBound-span.lowerBound) } ?? current
            let hit:PianoEvent?=hover.flatMap { strike(performance,in:span,at:query,y:$0.y,width:hoverWidth) }
            let selected:Double=hit?.time ?? query
            HStack(spacing:13) {
                readings(performance,at:selected,note:hit ?? performance.lastStrike(at:selected))
                GeometryReader { proxy in
                    Canvas { g,size in
                        draw(g,size,track:performance,range:span,position:current,hit:hit)
                    }.contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active(let point)=phase {
                            hoverWidth=max(1,proxy.size.width)
                            hover=CGPoint(x:max(0,min(1,point.x/hoverWidth)),y:point.y)
                        }
                        else { hover=nil }
                    }
                    .onTapGesture { p in
                        guard !s.live else { return }
                        let width=max(1,proxy.size.width)
                        let time=span.lowerBound+(span.upperBound-span.lowerBound)*p.x/width
                        let note=strike(performance,in:span,at:time,y:p.y,width:width)
                        t.seek(note?.time ?? time)
                    }
                    .accessibilityLabel(tr("估算速度、逐音力度与三踏板记录", "Estimated tempo, note velocities and three pedal tracks"))
                }
                controls(current:current,selected:selected)
            }
        }.frame(height:Self.chartHeight).padding(.horizontal,15).padding(.vertical,Self.padding(short:short))
            .background(Ink.panel,in:RoundedRectangle(cornerRadius:13))
            .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(Ink.line,lineWidth:0.8))
            .padding(.top,Self.gap(short:short))
            .onChange(of:s.review?.id) { hover=nil; full=false }
            .popover(isPresented:$settings) { TempoSettings(s:s,config:s.tempoConfig) }
    }
    private func window(at now:Double)->ClosedRange<Double> {
        if s.live { return (now-12)...now }
        let length=max(0.05,t.duration)
        let width=full ? length:min(length,20)
        let lower=max(0,min(length-width,now-width/2))
        return lower...(lower+width)
    }
    private func strike(_ track:PerformanceTrack,in range:ClosedRange<Double>,at time:Double,y:CGFloat,width:CGFloat)->PianoEvent? {
        guard velocityLane.contains(y) else { return nil }
        let velocity=max(1,min(127,(56-y)*127/23))
        let tolerance=10*(range.upperBound-range.lowerBound)/width
        guard let hit=track.nearestStrike(at:time,velocity:velocity,within:tolerance),
              range.contains(hit.time) else { return nil }
        return hit
    }
    private func readings(_ track:PerformanceTrack,at time:Double,note:PianoEvent?)->some View {
        VStack(spacing:0) {
            HStack {
                Text(tr("估算 BPM", "Est. BPM")).font(.system(size:11,weight:.semibold)).foregroundStyle(Ink.teal)
                Spacer(minLength:3)
                Text(track.bpm(at:time).map { String(Int($0.rounded())) } ?? "—").digits(20,.semibold).foregroundStyle(Ink.teal)
            }.frame(height:29)
            HStack(spacing:5) {
                Text(tr("力度", "Velocity")).font(.system(size:11,weight:.semibold)).foregroundStyle(Ink.rose)
                Spacer(minLength:2)
                if let note {
                    Circle().fill(Ink.level(Double(note.data2)/127,velocity:true)).frame(width:7,height:7)
                    Text(Format.pitch(note.data1)).digits(11).foregroundStyle(Ink.body)
                }
                Text(note.map { String($0.data2) } ?? "—").digits(15,.semibold).foregroundStyle(Ink.rose)
            }.frame(height:30).help(tr("每个音的 MIDI 力度 1–127。悬停在圆点上查看和弦。", "MIDI velocity per note (1–127). Hover over a dot to see the chord."))
            ForEach(0..<3,id:\.self) { i in
                let lane=track.lanes[i], value=lane.value(at:time)
                HStack(spacing:6) {
                    Circle().fill(value>0 ? Self.shades[i] : Ink.line).frame(width:7,height:7)
                    Text(PerformanceTrack.labels[i]).font(.system(size:11,weight:.medium)).foregroundStyle(Ink.body)
                    Spacer()
                    Text(lane.changes.isEmpty ? "—":String(value)).digits(12,.semibold).foregroundStyle(value>0 ? Self.shades[i] : Ink.sub)
                }.frame(height:17).help(tr("CC\(PerformanceTrack.controls[i]) · 原始值 0–127，64 及以上为踩下", "CC\(PerformanceTrack.controls[i]) · Raw value 0–127. Values of 64 and above indicate a pressed pedal."))
            }
            Spacer(minLength:0)
        }.frame(width:UIStrings.english ? 134:108)
    }
    private func controls(current:Double,selected:Double)->some View {
        let config=s.tempoConfig
        return VStack(alignment:.trailing,spacing:6) {
            Button { settings=true } label:{
                HStack(spacing:6) {
                    Image(systemName:"metronome")
                    Text(config.reference>0 ? tr("参考 \(config.reference)", "Ref. \(config.reference)"):tr("BPM 设置", "Tempo")).fixedSize()
                    Image(systemName:"chevron.down").font(.system(size:9))
                }.font(.system(size:12,weight:.semibold)).foregroundStyle(Ink.teal).padding(.horizontal,10)
                    .frame(height:26).background(Ink.mint,in:RoundedRectangle(cornerRadius:7))
            }.buttonStyle(.plain).disabled(s.recording || s.requesting)
                .help(s.recording ? tr("停止录音后可以调整分拍", "Stop recording to change the subdivision"):tr("设置每拍音数和参考速度", "Set notes per beat and reference tempo"))
            Text(config.subdivision > 0
                 ? tr("每拍 \(config.subdivision) 音", config.subdivision == 1 ? "1 note per beat" : "\(config.subdivision) notes per beat")
                 : tr("自动分拍", "Auto subdivision")).captionInk(11)
            if s.live {
                Text(hover==nil ? tr("最近 12 秒", "Last 12 s"):String(format:tr("%.1f 秒前", "%.1f s ago"),max(0,current-selected))).digits(12).foregroundStyle(Ink.body)
            } else {
                Button(full ? tr("查看局部", "Zoom In"):tr("查看全段", "Show All")) { full.toggle() }
                    .buttonStyle(.plain).font(.system(size:11)).foregroundStyle(Ink.teal).disabled(t.duration<=20)
            }
            if s.live { Text(tr("踏板值  0–127", "Pedals  0–127")).captionInk(11) }
            else { Text(hover==nil ? tr("点击轨道定位", "Click track to seek"):Format.clock(selected,tenths:true)).digits(11).foregroundStyle(Ink.sub) }
        }.frame(width:UIStrings.english ? 136:124,alignment:.trailing)
    }
    private func draw(_ g:GraphicsContext,_ size:CGSize,track:PerformanceTrack,range:ClosedRange<Double>,position:Double,hit:PianoEvent?) {
        let low=range.lowerBound, high=range.upperBound
        let width=size.width, scale=width/max(0.001,high-low)
        func x(_ time:Double)->CGFloat { min(width,max(0,(time-low)*scale)) }
        let ref=s.tempoConfig.reference
        // Edge labels are flush with the plot. Allow one and a half clock
        // labels between an edge and its nearest centered tick.
        let clockWidth = CGFloat(Format.clock(high,tenths:high-low<4).count)*7
        let space = (s.live ? 31:clockWidth)*1.5 + 5
        let stride = width >= 4*space ? 1 : width >= 2*space ? 2 : 4
        for i in 0...4 {
            let fraction=CGFloat(i)/4
            let px=fraction*width
            let time=low+(high-low)*fraction
            let label = s.live ? (i==4 ? tr("现在", "Now"):"−\(12-i*3)s") : Format.clock(time,tenths:high-low<4)
            g.box(CGRect(x:px,y:2,width:0.7,height:109),Ink.line)
            guard i.isMultiple(of:stride) else { continue }
            g.label(label,at:CGPoint(x:px,y:120),anchor:i==0 ? .leading:i==4 ? .trailing:.center,size:10)
        }
        let a=max(0,track.tempo.through(low,at:\.time)-1), b=track.tempo.through(high,at:\.time)
        let points=track.tempo[a..<b]
        var lo = ref>0 ? Double(ref):240.0
        var hi = ref>0 ? Double(ref):30.0
        for p in points { hi=max(hi,p.bpm); lo=min(lo,p.bpm) }
        let center=(hi+lo)/2,half=max(10,(hi-lo)*0.65)
        func y(_ v:Double)->CGFloat { 14-(v-center)*12/half }
        g.box(CGRect(x:0,y:2,width:width,height:25),Ink.mint.opacity(0.5),4)
        if ref>0 {
            var reference=Path()
            reference.move(to:CGPoint(x:0,y:y(Double(ref))))
            reference.addLine(to:CGPoint(x:width,y:y(Double(ref))))
            g.stroke(reference,with:.color(Ink.teal.opacity(0.5)),style:StrokeStyle(lineWidth:1,dash:[4,3]))
        }
        var path=Path()
        var previous:TempoPoint?
        var lastX = -1.0
        for p in points {
            let pos=CGPoint(x:x(p.time),y:y(p.bpm))
            let gap=p.time-(previous?.time ?? -1e9)
            if gap>=PerformanceTrack.gap {
                path.move(to:pos)
                if p.time>=low { g.box(CGRect(x:pos.x-1,y:pos.y-1,width:2.4,height:2.4),Ink.teal,1) }
            } else if pos.x-lastX>0.6 { path.addLine(to:pos) }
            previous=p
            lastX=pos.x-lastX>0.6 ? pos.x:lastX
        }
        g.stroke(path,with:.color(Ink.teal),style:StrokeStyle(lineWidth:1.7,lineCap:.round,lineJoin:.round))
        g.box(CGRect(x:0,y:31,width:width,height:27),Ink.rose.opacity(0.055),4)
        let marks=track.velocityMarks(in:range,columns:Int(width))
        let radius:CGFloat=marks.count>Int(width/2) ? 1.35:2.25
        func level(_ note:PianoEvent)->CGFloat { 56-23*CGFloat(note.data2)/127 }
        for note in marks {
            let cx=x(note.time),cy=level(note)
            let color=Ink.level(Double(note.data2)/127,velocity:true)
            g.box(CGRect(x:cx-0.55,y:cy,width:1.1,height:57-cy),color.opacity(0.55))
            g.box(CGRect(x:cx-radius,y:cy-radius,width:radius*2,height:radius*2),color,radius)
        }
        for i in 0..<3 {
            let lane=track.lanes[i]
            let base=CGFloat(74+17*i)
            g.box(CGRect(x:0,y:base-13,width:width,height:13),Ink.empty.opacity(0.78),3)
            let left=max(0,lane.changes.through(low,at:\.time)-1)
            let right=lane.changes.through(high,at:\.time)
            for j in left..<right {
                let change=lane.changes[j]
                guard change.value>0 else { continue }
                let stop=j+1<right ? lane.changes[j+1].time : high
                let height=max(1.5,13*CGFloat(change.value)/127)
                let rect=CGRect(x:x(change.time),y:base-height,width:max(0.9,x(stop)-x(change.time)),height:height)
                g.box(rect,Self.shades[i].opacity(change.value>=64 ? 0.90:0.50))
            }
        }
        let px=x(position)
        g.box(CGRect(x:px-0.75,y:0,width:1.5,height:110),Ink.title,0.75)
        if let hover {
            let h=hit.map { x($0.time) } ?? hover.x*width
            g.box(CGRect(x:h-0.65,y:0,width:1.3,height:110),Self.hoverLine,0.65)
        }
        if let hit {
            let cx=x(hit.time),cy=level(hit)
            g.box(CGRect(x:cx-4,y:cy-4,width:8,height:8),Ink.title,4)
            g.box(CGRect(x:cx-3,y:cy-3,width:6,height:6),Ink.level(Double(hit.data2)/127,velocity:true),3)
            let chord=track.chord(around:hit.time).sorted { $0.data1<$1.data1 }
            let columns=max(1,min(chord.count,4,Int(width/64)))
            let rows=min(3,(chord.count+columns-1)/columns)
            let boxWidth=CGFloat(columns)*64
            let left=max(0,min(width-boxWidth,cx-boxWidth/2))
            g.box(CGRect(x:left,y:61,width:boxWidth,height:CGFloat(5+rows*15)),Ink.title.opacity(0.97),5)
            for (index,note) in chord.prefix(rows*columns).enumerated() {
                let pos=CGPoint(x:left+CGFloat(index%columns*64+32),y:71+CGFloat(index/columns*15))
                let label="\(Format.pitch(note.data1))  \(note.data2)"
                g.label(label,at:pos,size:11,color:Ink.panel.opacity(note==hit ? 1:0.78),weight:note==hit ? .bold:.regular)
            }
        }
    }
}

struct TempoSettings:View {
    @ObservedObject var s:Session
    @State var config:TempoConfig
    @State private var taps:[Double]=[]
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:13) {
            PanelTitle(tr("速度与分拍", "Tempo and Subdivision"))
            Text(tr("每拍弹几个音", "Notes per beat")).font(.system(size:13,weight:.medium))
            Segment(labels:[tr("自动", "Auto"),"1","2","3","4"],index:$config.subdivision)
            Text(tr("以四分音符为一拍时，连续八分音符选 2，十六分音符选 4。和弦按一次起音计算。", "For a quarter-note beat, choose 2 for eighth notes or 4 for sixteenth notes. Each chord counts as one note.")).captionInk(12).fixedSize(horizontal:false,vertical:true)
            Divider()
            HStack {
                Toggle(tr("参考 BPM", "Reference BPM"),isOn:Binding(get:{config.reference>0},set:{config.reference=$0 ? 100:0})).toggleStyle(.switch).controlSize(.small)
                Spacer()
                Button(tr("点按测速", "Tap Tempo")) { tap() }.help(tr("按四分音符的节拍连续点至少 3 下", "Tap on at least three quarter-note beats"))
            }
            if config.reference>0 {
                HStack {
                    Slider(value:Binding(get:{Double(config.reference)},set:{config.reference=Int($0.rounded())}),in:30...240,step:1)
                        .accessibilityLabel(tr("参考 BPM", "Reference BPM"))
                    Text(String(config.reference)).digits(16,.semibold).frame(width:38)
                    Stepper(tr("参考 BPM", "Reference BPM"),value:$config.reference,in:30...240).labelsHidden()
                }
            }
            Text(tapHint).captionInk(12).fixedSize(horizontal:false,vertical:true)
            HStack {
                Button(tr("重置", "Reset")) { config=TempoConfig(); taps=[] }.buttonStyle(.plain).foregroundStyle(Ink.sub)
                Spacer()
                Button(tr("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(s.live || s.review?.id=="example" ? tr("应用", "Apply"):tr("重新估算并保存", "Recalculate & Save")) {
                    s.setTempo(config)
                    dismiss()
                }.keyboardShortcut(.defaultAction)
            }
        }.foregroundStyle(Ink.title).padding(19).frame(width:UIStrings.english ? 376:332)
    }
    private var tapHint:String {
        if taps.isEmpty {
            return tr("参考线帮助判断拍速。实际速度由 MIDI 起音估算，节奏复杂时可能出现倍速或半速。",
                      "Compare your tempo with the reference line. Complex rhythms can make the MIDI estimate twice or half the actual tempo.")
        }
        if taps.count < 3 {
            return tr("再按节拍点 \(3-taps.count) 次", taps.count == 1 ? "Tap twice more" : "Tap once more")
        }
        return tr("点按结果  ·  \(config.reference) BPM", "Tapped tempo  ·  \(config.reference) BPM")
    }
    func tap() {
        let now=Timebase.now
        if let last=taps.last,now-last>2.1 { taps=[] }
        if let last=taps.last,now-last<0.20 { return }
        taps.append(now)
        if taps.count>7 { taps.removeFirst() }
        if taps.count>=3 {
            let rate=60*Double(taps.count-1)/(now-taps[0])
            config.reference=min(240,max(30,Int(rate.rounded())))
        }
    }
}
