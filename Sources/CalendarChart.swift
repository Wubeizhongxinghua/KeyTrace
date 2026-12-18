import SwiftUI

struct YearGrid {
    let year:Int
    let start:Date
    let finish:Date
    let origin:Date
    let columns:Int
    let dates:[Date]
    let months:[Int]
    init(_ year:Int) {
        self.year = year
        let cal = Calendar.current
        let first = cal.date(from:DateComponents(year:year,month:1,day:1))!
        let next = cal.date(byAdding:.year,value:1,to:first)!
        let week = cal.date(byAdding:.day,value:-((cal.component(.weekday,from:first)+5)%7),to:first)!
        let count = cal.dateComponents([.day],from:week,to:next).day!
        start=first; finish=next; origin=week; columns=(count+6)/7
        dates=(0..<count).map { cal.date(byAdding:.day,value:$0,to:week)! }
        months=(1...12).map { m in
            let d = cal.date(from:DateComponents(year:year,month:m,day:1))!
            return cal.dateComponents([.day],from:week,to:d).day!/7
        }
    }
    func pick(_ point:CGPoint, in cells:CalendarCells)->Date? {
        guard let i=cells.index(at:point), dates.indices.contains(i), dates[i]>=start else { return nil }
        return dates[i]
    }
}

/// Wrap at the week containing July 1, keeping every Monday–Sunday week intact.
/// The grid has a single pitch. Only the number of rows changes at the breakpoint.
struct CalendarCells {
    static let gutter:CGFloat=28
    static let heading:CGFloat=20
    static let separation:CGFloat=12
    let width:CGFloat
    let columns:Int
    let firstBandCount:Int
    let pitch:CGFloat
    let side:CGFloat
    let scale:CGFloat
    var bands:Int { firstBandCount == columns ? 1:2 }
    var stride:CGFloat { Self.heading+7*pitch+Self.separation }
    var height:CGFloat { ((stride*CGFloat(bands)-Self.separation)*scale).rounded(.up)/scale }

    init(grid:YearGrid,width:CGFloat,scale:CGFloat) {
        self.width=max(0,width)
        self.scale=max(1,scale)
        columns=grid.columns
        let available=max(0,width-Self.gutter)
        firstBandCount=available < CGFloat(columns)*12 ? grid.months[6]:columns
        pitch=available/CGFloat(max(firstBandCount,columns-firstBandCount))
        // Quantize the side once for both axes. Rounding the origins separately
        // distributes any leftover pixels without accumulating column drift.
        let gap=min(4,max(2.5,pitch*0.16))
        side=((max(0,pitch-gap)*self.scale).rounded())/self.scale
    }

    func rect(column:Int,row:Int)->CGRect {
        let second=column>=firstBandCount
        let x=Self.gutter+CGFloat(second ? column-firstBandCount:column)*pitch
        let y=Self.heading+CGFloat(row)*pitch+(second ? stride:0)
        let inset=(pitch-side)/2
        return CGRect(x:((x+inset)*scale).rounded()/scale,y:((y+inset)*scale).rounded()/scale,
                      width:side,height:side)
    }

    func index(at p:CGPoint)->Int? {
        guard side>0,p.x>=Self.gutter,p.x<width,p.y>=0,p.y<height else { return nil }
        let band=p.y>=stride ? 1:0
        let localY=p.y-CGFloat(band)*stride-Self.heading
        guard localY>=0,localY<7*pitch else { return nil }
        let col=Int((p.x-Self.gutter)/pitch)
        let count=band==0 ? firstBandCount:columns-firstBandCount
        guard col<count else { return nil }
        return ((band==0 ? 0:firstBandCount)+col)*7+Int(localY/pitch)
    }
}

/// Compute intrinsic height from the proposed width in the same layout pass.
/// This also works inside the overview's vertical ScrollView.
private struct CalendarSizing:Layout {
    let grid:YearGrid
    let scale:CGFloat
    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ())->CGSize {
        let width=proposal.width.flatMap { $0.isFinite ? $0:nil } ?? 960
        return CGSize(width:width,height:CalendarCells(grid:grid,width:width,scale:scale).height)
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) {
        subviews.first?.place(at:bounds.origin,anchor:.topLeading,proposal:ProposedViewSize(bounds.size))
    }
}

struct YearCalendar:View {
    let days:[Date:DayStats]
    let today:Date
    let selected:Date?
    var choose:(Date)->Void
    @Environment(\.displayScale) private var scale
    @Environment(\.colorScheme) private var scheme
    @State private var hover:Date?
    @State private var grid = YearGrid(Calendar.current.component(.year,from:Date()))
    private var maximum:Int { Calendar.current.component(.year,from:today) }
    private var earliest:Int { min(maximum-1,Calendar.current.component(.year,from:days.keys.min() ?? today)) }
    private var legend:some View {
        HStack(spacing:4) {
            Text("0").captionInk(11)
            ForEach(Ink.calendar.indices,id:\.self) { i in
                RoundedRectangle(cornerRadius:2.5).fill(Ink.calendar[i]).frame(width:13,height:13)
                    .help([tr("无练习", "No practice"),tr("不足 15 分钟", "Under 15 minutes"),tr("15 至 30 分钟", "15 to 30 minutes"),tr("30 至 45 分钟", "30 to 45 minutes"),tr("45 至 60 分钟", "45 to 60 minutes"),tr("60 分钟及以上", "60 minutes or more")][i])
            }
            Text(tr("60+ 分钟", "60+ min")).captionInk(11)
        }.fixedSize()
    }
    private var yearPicker:some View {
        HStack(spacing:3) {
            SmallIcon("chevron.left",tr("上一年", "Previous year")) { grid = YearGrid(grid.year-1) }.disabled(grid.year<=earliest)
            Text(String(grid.year)).digits(14,.semibold)
            SmallIcon("chevron.right",tr("下一年", "Next year")) { grid = YearGrid(grid.year+1) }.disabled(grid.year>=maximum)
        }.foregroundStyle(Ink.body).fixedSize()
    }
    var body:some View {
        let annual = days.filter { $0.key >= grid.start && $0.key < grid.finish && ($0.value.total>0 || $0.value.seconds>0) }
        let sum = annual.values.reduce(0) { $0+$1.seconds }
        VStack(alignment:.leading,spacing:11) {
            let summary=Text(tr("\(annual.count) 天  ·  \(Format.length(sum))", "\(annual.count) \(annual.count == 1 ? "day" : "days")  ·  \(Format.length(sum))")).captionInk()
            let title=PanelTitle(tr("练习日历", "Practice calendar")).fixedSize()
            ViewThatFits(in:.horizontal) {
                HStack(spacing:14) {
                    title
                    summary.fixedSize()
                    Spacer()
                    legend
                    Divider().overlay(Ink.line).frame(height:15)
                    yearPicker
                }
                VStack(spacing:6) {
                    HStack { title; Spacer(); yearPicker }
                    HStack { summary; Spacer(); legend }
                }
            }
            CalendarSizing(grid:grid,scale:scale) {
                GeometryReader { geo in
                    let cells=CalendarCells(grid:grid,width:geo.size.width,scale:scale)
                    Canvas { g,_ in
                        guard cells.side>0 else { return }
                        let months=["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"]
                        for i in 0..<12 {
                            let first=cells.rect(column:grid.months[i],row:0)
                            let y=grid.months[i]>=cells.firstBandCount ? cells.stride+7:7
                            g.label(tr("\(i+1)月",months[i]),at:CGPoint(x:first.minX,y:y),anchor:.leading)
                        }
                        let labels=[tr("一","Mo"),"",tr("三","We"),"",tr("五","Fr"),"",tr("日","Su")]
                        for band in 0..<cells.bands {
                            for row in [0,2,4,6] {
                                let cell=cells.rect(column:band*cells.firstBandCount,row:row)
                                g.label(labels[row],at:CGPoint(x:11,y:cell.midY))
                            }
                        }
                        let radius=min(3.2,cells.side*0.22)
                        for (i,d) in grid.dates.enumerated() where d>=grid.start {
                            let rect=cells.rect(column:i/7,row:i%7)
                            if d>today {
                                g.stroke(Path(roundedRect:rect,cornerRadius:radius),with:.color(scheme == .dark ? Ink.line:Ink.empty),lineWidth:1)
                                continue
                            }
                            g.box(rect,Ink.day(days[d]),radius)
                            if d==selected || d==hover || d==today {
                                let color=d==hover ? Ink.title:d==selected ? Ink.teal:Ink.sub
                                let outline=rect.insetBy(dx:-0.45,dy:-0.45)
                                let path=Path(roundedRect:outline,cornerRadius:radius+0.45)
                                g.stroke(path,with:.color(Ink.panel),lineWidth:2.6)
                                g.stroke(path,with:.color(color),lineWidth:1.3)
                            }
                        }
                    }.contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active(let p)=phase,let d=grid.pick(p,in:cells),d<=today { hover=d }
                        else { hover=nil }
                    }
                    .onTapGesture { p in if let d=grid.pick(p,in:cells),d<=today { choose(d) } }
                    .onChange(of:geo.size) { hover=nil }
                    .accessibilityLabel(tr("年度练习日历，共 \(annual.count) 天，\(Format.length(sum))", "Annual practice calendar. \(annual.count) \(annual.count == 1 ? "day" : "days"), \(Format.length(sum))."))
                }
            }
            let hint=Text(scheme == .dark
                ? tr("每格代表一天 · 每 15 分钟变亮一档","One square per day · Brighter every 15 min")
                : tr("每格代表一天 · 每 15 分钟加深一档","One square per day · Darker every 15 min")).foregroundStyle(Ink.sub)
            ViewThatFits(in:.horizontal) {
                HStack { readout; Spacer(); hint }
                readout.frame(maxWidth:.infinity,alignment:.leading)
            }.font(.system(size:12)).foregroundStyle(Ink.sub).lineLimit(1).minimumScaleFactor(0.85).frame(height:17)
        }.sheetPanel()
        .onChange(of:selected) { if let selected { grid=YearGrid(Calendar.current.component(.year,from:selected)) } }
        .onChange(of:today) { grid=YearGrid(maximum) }
        .onChange(of:grid.year) { hover=nil }
    }
    private var readout:some View {
        HStack(spacing:6) {
            if let d = hover ?? selected, d>=grid.start,d<grid.finish {
                let s = days[d] ?? DayStats()
                Text(Format.date(d,"M月d日 EEEE")).foregroundStyle(Ink.teal).fontWeight(.semibold)
                Text(tr("  ·  \(Format.length(s.seconds))  ·  \(s.total.formatted()) 次击键  ·  \(s.pitches) 个音", "  ·  \(Format.length(s.seconds))  ·  \(s.total.formatted()) \(s.total == 1 ? "note" : "notes")  ·  \(s.pitches) distinct \(s.pitches == 1 ? "pitch" : "pitches")")).foregroundStyle(Ink.sub)
            } else {
                Image(systemName:"cursorarrow")
                Text(tr("选择日期查看当天的触键分布", "Select a day to see which keys you played"))
            }
        }
    }
}

struct RecentBars:View {
    var today:Date
    var days:[Date:DayStats]
    var choose:(Date)->Void
    @State private var hover:Int?
    var body:some View {
        let list = (-6...0).map { Calendar.current.date(byAdding:.day,value:$0,to:today)! }
        let top = max(60,list.compactMap { days[$0]?.seconds }.max() ?? 0)
        VStack(alignment:.leading,spacing:5) {
            if let i=hover {
                Text("\(Format.date(list[i]))  ·  \(Format.length(days[list[i]]?.seconds ?? 0))").captionInk(11)
            } else { Text(tr("近 7 天练习时长", "Practice over the last 7 days")).captionInk(12) }
            GeometryReader { geo in
                Canvas { g,size in
                    let w=size.width/7
                    for i in list.indices {
                        let t = days[list[i]]?.seconds ?? 0
                        let h=(size.height-17)*t/top
                        let x = (CGFloat(i)+0.5)*w
                        let width = min(15,w-6)
                        g.box(CGRect(x:x-width/2,y:0,width:width,height:size.height-17),Ink.empty,3)
                        if h>0 { g.box(CGRect(x:x-width/2,y:size.height-17-max(2,h),width:width,height:max(2,h)),i==6 || i==hover ? Ink.teal : Ink.calendar[3],3) }
                        let label = i==6 ? tr("今", "Today") : String(Calendar.current.component(.day,from:list[i]))
                        let alignRight = i==6 && UIStrings.english
                        g.label(label,at:CGPoint(x:alignRight ? size.width : x,y:size.height-6),
                                anchor:alignRight ? .trailing : .center,size:alignRight ? 9 : 10,color:i==6 ? Ink.teal:Ink.sub)
                    }
                }.contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let p)=phase { hover=max(0,min(6,Int(p.x/geo.size.width*7))) } else { hover=nil }
                }
                .onTapGesture { p in choose(list[max(0,min(6,Int(p.x/geo.size.width*7)))]) }
            }
        }.frame(width:176,height:70)
    }
}
