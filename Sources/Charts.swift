import SwiftUI

struct KeyMeasure {
    var stats:DayStats
    var velocity:Bool
    let maximum:Int
    init(_ s:DayStats, _ v:Bool) {
        stats = s; velocity = v
        maximum = v ? 127 : max(1,s.counts[21...108].max() ?? 1)
    }
    func value(_ pitch:Int)->Double { velocity ? stats.mean(at:pitch) : Double(stats.counts[pitch]) }
    func level(_ pitch:Int)->Double { value(pitch)/Double(maximum) }
    func color(_ pitch:Int)->Color { Ink.level(level(pitch),velocity:velocity) }
    var accent:Color { velocity ? Ink.rose : Color(rgb:0x206C86,dark:0x7BD6EE) }
    static let selection = Color(rgb:0xDB7B32,dark:0xFFB260)
    static func labelColor(on fill:Color,in environment:EnvironmentValues) -> Color {
        // Keys and cells may stay pale in dark mode. Resolve the actual fill,
        // keeping 4.5:1 contrast through the middle of both gradients.
        let c=fill.resolve(in:environment)
        let luminance=0.2126*c.linearRed + 0.7152*c.linearGreen + 0.0722*c.linearBlue
        if luminance>=0.29 { return Color(rgb:0x192E3A) }
        return luminance>0.179 ? .black:.white
    }
    var legend:some View {
        HStack(spacing:6) {
            Text(velocity ? "1" : "0")
            LinearGradient(colors:(0...4).map { Ink.level(Double($0)/4,velocity:velocity) },startPoint:.leading,endPoint:.trailing)
                .frame(minWidth:36,idealWidth:84,maxWidth:84).frame(height:9).clipShape(Capsule())
            Text(velocity ? tr("\(maximum) 力度", "\(maximum)") : tr("\(maximum) 次", "\(maximum) \(maximum == 1 ? "note" : "notes")"))
        }.captionInk(11)
    }
}

struct KeyChart:View {
    private static let blackKey=Color(rgb:0x192E3A,dark:0x0B1216)
    private static let whiteKey=Color(rgb:0xF5F8F9,dark:0xC4D0D8)
    private static let keyEdge=Color(rgb:0xAFBFC6,dark:0x778D98)
    let m:KeyMeasure
    @Binding var hover:Int?
    @Binding var pinned:Int?
    var pitch:Int? { hover ?? pinned }
    private func keyboard(_ size:CGSize) -> (RollLayout, CGFloat, Bool) {
        let layout = RollLayout(size:CGSize(width:size.width,height:307))
        let labelsBelow = layout.unit < 17
        return (layout,size.height-layout.height-(labelsBelow ? 18 : 0),labelsBelow)
    }
    func find(_ p:CGPoint,_ size:CGSize)->Int? {
        let (layout,top,_) = keyboard(size)
        let y = p.y - top
        if y >= 0 { return layout.pitch(at:CGPoint(x:p.x,y:min(y,layout.height-0.5))) }
        return (21...108).min { abs(layout.key($0).midX-p.x)<abs(layout.key($1).midX-p.x) }
    }
    var body:some View {
        GeometryReader { geo in
            Canvas { g,size in
                let (layout,top,labelsBelow) = keyboard(size)
                let base = top-7
                for j in [0,1,2] {
                    let y = base - (base-2)*CGFloat(j)/2
                    g.box(CGRect(x:0,y:y,width:size.width,height:0.65),Ink.line)
                }
                for i in RollLayout.white + RollLayout.sharp {
                    let key = layout.key(i)
                    let isBlack = RollLayout.black(i)
                    let selected = pitch == i
                    let rect = key.offsetBy(dx:0,dy:top).insetBy(dx:0.55,dy:0.75)
                    let active = m.stats.counts[i] > 0
                    let tone = active ? m.color(i) : (isBlack ? Self.blackKey : Self.whiteKey)
                    let path = Path(roundedRect:rect,cornerRadius:isBlack ? 2.5:3)
                    g.fill(path,with:.color(tone))
                    g.stroke(path,with:.color(isBlack ? Self.blackKey:Self.keyEdge),lineWidth:isBlack ? 1.1:0.6)
                    if active {
                        let height = max(2,m.level(i)*(base-2))
                        let w = min(9,layout.unit*0.37)
                        g.box(CGRect(x:key.midX-w/2,y:base-height,width:w,height:height),tone,min(2,height/2))
                    }
                    if selected {
                        g.box(CGRect(x:key.midX-0.6,y:0,width:1.2,height:base+5),Ink.title.opacity(0.6))
                        g.stroke(path,with:.color(KeyMeasure.selection),lineWidth:2.3)
                    }
                    if i%12==0 || i==21 {
                        let x = labelsBelow ? min(size.width-7,max(i == 24 ? 24 : 7,key.midX)) : key.midX
                        let y = labelsBelow ? size.height-7 : rect.maxY-12
                        let text = labelsBelow ? Ink.body : KeyMeasure.labelColor(on:tone,in:g.environment)
                        g.label(Format.pitch(i),at:CGPoint(x:x,y:y),size:10,color:text,weight:.medium)
                    }
                }
            }.contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active(let p)=phase { hover=find(p,geo.size) } else { hover=nil }
            }
            .onTapGesture { p in let i=find(p,geo.size); pinned = pinned == i ? nil : i }
            .accessibilityLabel(tr("88 键热图，\(m.velocity ? "平均力度" : "击键次数")。共 \(m.stats.pitches) 个不同音高。", "88-key heatmap showing \(m.velocity ? "average velocity" : "note counts"). \(m.stats.pitches) distinct \(m.stats.pitches == 1 ? "pitch" : "pitches")."))
        }.frame(height:142)
    }
}

struct OctaveMatrix:View {
    let m:KeyMeasure
    @Binding var hover:Int?
    @Binding var pinned:Int?
    func find(_ p:CGPoint, _ size:CGSize)->Int? {
        guard size.width>30,size.height>19 else { return nil }
        let col = Int(floor((p.x-30)/((size.width-30)/12))), row = Int(floor((p.y-19)/((size.height-19)/9)))
        let i = (row+1)*12+col
        guard col>=0,col<12,(21...108).contains(i) else { return nil }
        return i
    }
    var body:some View {
        GeometryReader { geo in
            Canvas { g,size in
                let w=(size.width-30)/12, h=(size.height-19)/9
                for i in 0...11 {
                    g.label(["C","C♯","D","D♯","E","F","F♯","G","G♯","A","A♯","B"][i],at:CGPoint(x:30+w*(CGFloat(i)+0.5),y:7))
                }
                for r in 0...8 {
                    g.label(String(r),at:CGPoint(x:10,y:19+h*(CGFloat(r)+0.5)))
                    for c in 0...11 {
                        let i=(r+1)*12+c
                        guard (21...108).contains(i) else { continue }
                        let rect=CGRect(x:30+w*CGFloat(c)+1.5,y:19+h*CGFloat(r)+1.5,width:w-3,height:h-3)
                        let active = m.stats.counts[i]>0
                        let fill = active ? m.color(i):Ink.empty
                        g.box(rect,fill,3)
                        if (hover ?? pinned) == i { g.stroke(Path(roundedRect:rect,cornerRadius:3),with:.color(KeyMeasure.selection),lineWidth:2) }
                        let value = active ? String(max(1,Int(m.value(i).rounded()))) : ""
                        if active && CGFloat(value.count)*6.6 < rect.width-3 {
                            g.label(value,at:CGPoint(x:rect.midX,y:rect.midY),size:10,color:KeyMeasure.labelColor(on:fill,in:g.environment))
                        }
                    }
                }
            }.contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active(let p)=phase { hover=find(p,geo.size) } else { hover=nil }
            }
            .onTapGesture { p in let i=find(p,geo.size); pinned=pinned==i ? nil:i }
        }.frame(height:194)
    }
}
struct VelocityChart:View {
    let stats:DayStats
    @State private var hover:Int?
    @State private var pinned:Int?
    var body:some View {
        let bins = (0..<16).map { i in stats.histogram[(8*i)...(8*i+7)].reduce(0,+) }
        let top = max(1,bins.max() ?? 1)
        let active = hover ?? pinned
        let x0 = max(48,CGFloat(String(top).count)*6.5+8)
        VStack(alignment:.leading,spacing:10) {
            HStack {
                PanelTitle(tr("力度分布", "Velocity distribution"))
                Spacer()
                if let i = active {
                    Text(tr("力度 \(max(1,i*8))–\(i*8+7)  ·  \(bins[i].formatted()) 次", "\(max(1,i*8))–\(i*8+7)  ·  \(bins[i].formatted()) \(bins[i] == 1 ? "note" : "notes")")).digits(12).foregroundStyle(Ink.rose)
                } else { Text("MIDI  1–127").captionInk() }
            }.lineLimit(1).minimumScaleFactor(0.8).frame(minHeight:25)
            GeometryReader { geo in
                Canvas { g,size in
                    let w=(size.width-x0)/16, h=size.height-38
                    guard w>3.2 else { return }
                    for j in 0...2 {
                        let y = 12+h*CGFloat(2-j)/2
                        g.box(CGRect(x:x0,y:y,width:size.width-x0,height:0.7),Ink.line)
                        if j == 0 || stats.total > 0 && (j != 1 || top > 1) {
                            g.label(String(Int((Double(top)*Double(j)/2).rounded())),at:CGPoint(x:x0-6,y:y),anchor:.trailing,size:10)
                        }
                    }
                    for i in 0...15 {
                        let x=x0+CGFloat(i)*w
                        let v=h*CGFloat(bins[i])/CGFloat(top)
                        if bins[i]>0 {
                            let c = Ink.level(Double(i)/15,velocity:true)
                            let bar = CGRect(x:x+1.6,y:12+h-max(1,v),width:w-3.2,height:max(1,v))
                            g.box(bar,c,2)
                            if active==i { g.stroke(Path(roundedRect:bar,cornerRadius:2),with:.color(Ink.title),lineWidth:1.3) }
                        }
                        if i%4==0 { g.label(String(max(1,i*8)),at:CGPoint(x:x,y:h+28)) }
                    }
                    g.label("127",at:CGPoint(x:size.width,y:h+28),anchor:.trailing)
                    if stats.total>0 {
                        let x = x0+(size.width-x0)*stats.mean/128
                        var path=Path()
                        path.move(to:CGPoint(x:x,y:6)); path.addLine(to:CGPoint(x:x,y:h+12))
                        g.stroke(path,with:.color(Ink.panel),style:StrokeStyle(lineWidth:2.7,dash:[3,3]))
                        g.stroke(path,with:.color(Ink.title),style:StrokeStyle(lineWidth:1.3,dash:[3,3]))
                    }
                }.contentShape(Rectangle()).onContinuousHover { phase in
                    if case .active(let p) = phase, p.x>=x0,geo.size.width>x0 {
                        hover=min(15,Int((p.x-x0)/(geo.size.width-x0)*16))
                    } else { hover=nil }
                }.onTapGesture { p in
                    guard p.x>=x0,geo.size.width>x0 else { return }
                    let i=min(15,Int((p.x-x0)/(geo.size.width-x0)*16))
                    pinned=pinned==i ? nil:i
                }
            }.frame(height:164)
            HStack {
                Text(tr("纵轴为击键次数", "Notes on Y axis"))
                Spacer()
                if stats.total>0 { Text(tr("虚线为均值  \(String(format:"%.1f",stats.mean))", "Mean (dashed)  \(String(format:"%.1f",stats.mean))")) }
            }.captionInk().lineLimit(1).minimumScaleFactor(0.85).frame(height:20)
        }.sheetPanel()
    }
}
