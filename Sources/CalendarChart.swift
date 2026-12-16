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
    func pick(_ p:CGPoint,_ size:CGSize)->Date? {
        let col = Int(floor((p.x-28)/((size.width-28)/CGFloat(columns))))
        let row = Int(floor((p.y-20)/((size.height-20)/7)))
        let index = col*7+row
        guard col>=0,row>=0,row<7,dates.indices.contains(index),dates[index]>=start else { return nil }
        return dates[index]
    }
}
struct YearCalendar:View {
    let days:[Date:DayStats]
    let today:Date
    let selected:Date?
    var choose:(Date)->Void
    @State private var hover:Date?
    @State private var grid = YearGrid(Calendar.current.component(.year,from:Date()))
    private var maximum:Int { Calendar.current.component(.year,from:today) }
    private var earliest:Int { min(maximum-1,Calendar.current.component(.year,from:days.keys.min() ?? today)) }
    var body:some View {
        let annual = days.filter { $0.key >= grid.start && $0.key < grid.finish && ($0.value.total>0 || $0.value.seconds>0) }
        let sum = annual.values.reduce(0) { $0+$1.seconds }
        VStack(alignment:.leading,spacing:11) {
            HStack(spacing:14) {
                PanelTitle(tr("练习日历", "Practice calendar"))
                Text(tr("\(annual.count) 天  ·  \(Format.length(sum))", "\(annual.count) \(annual.count == 1 ? "day" : "days")  ·  \(Format.length(sum))")).captionInk()
                Spacer()
                HStack(spacing:4) {
                    Text("0").captionInk(11)
                    ForEach(Ink.calendar.indices,id:\.self) { i in
                        RoundedRectangle(cornerRadius:2.5).fill(Ink.calendar[i]).frame(width:13,height:13)
                            .help([tr("无练习", "No practice"),tr("不足 15 分钟", "Under 15 minutes"),tr("15 至 30 分钟", "15 to 30 minutes"),tr("30 至 45 分钟", "30 to 45 minutes"),tr("45 至 60 分钟", "45 to 60 minutes"),tr("60 分钟及以上", "60 minutes or more")][i])
                    }
                    Text(tr("60+ 分钟", "60+ min")).captionInk(11)
                }
                Divider().frame(height:15)
                HStack(spacing:3) {
                    SmallIcon("chevron.left",tr("上一年", "Previous year")) { grid = YearGrid(grid.year-1) }.disabled(grid.year<=earliest)
                    Text(String(grid.year)).digits(14,.semibold)
                    SmallIcon("chevron.right",tr("下一年", "Next year")) { grid = YearGrid(grid.year+1) }.disabled(grid.year>=maximum)
                }.foregroundStyle(Ink.body)
            }
            GeometryReader { geo in
                Canvas { g,size in
                    let w = (size.width-28)/CGFloat(grid.columns), h=(size.height-20)/7
                    for i in 0..<12 {
                        g.label(tr("\(i+1)月", ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][i]),at:CGPoint(x:29+w*CGFloat(grid.months[i]),y:7),anchor:.leading)
                    }
                    for i in [0,2,4,6] {
                        g.label([tr("一", "Mo"),"",tr("三", "We"),"",tr("五", "Fr"),"",tr("日", "Su")][i],at:CGPoint(x:11,y:20+(CGFloat(i)+0.5)*h))
                    }
                    for (i,d) in grid.dates.enumerated() where d >= grid.start {
                        let x = 28+w*CGFloat(i/7), y = 20+h*CGFloat(i%7)
                        let rect = CGRect(x:x+1.45,y:y+1.45,width:w-2.9,height:h-2.9)
                        if d>today {
                            g.stroke(Path(roundedRect:rect,cornerRadius:3.2),with:.color(Ink.empty),lineWidth:1)
                            continue
                        }
                        g.box(rect,Ink.day(days[d]),3.2)
                        if d == selected || d == hover || d == today {
                            let color = d == hover ? Ink.title : d == selected ? Ink.teal : Ink.sub
                            g.stroke(Path(roundedRect:rect.insetBy(dx:-0.65,dy:-0.65),cornerRadius:3.8),with:.color(color),lineWidth:1.5)
                        }
                    }
                }.contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let p) = phase, let d = grid.pick(p,geo.size), d<=today { hover = d }
                    else { hover = nil }
                }
                .onTapGesture { p in if let d = grid.pick(p,geo.size), d<=today { choose(d) } }
                .accessibilityLabel(tr("年度练习日历，共 \(annual.count) 天，\(Format.length(sum))", "Annual practice calendar. \(annual.count) \(annual.count == 1 ? "day" : "days"), \(Format.length(sum))."))
            }.frame(height:143)
            HStack(spacing:6) {
                if let d = hover ?? selected, d>=grid.start,d<grid.finish {
                    let s = days[d] ?? DayStats()
                    Text(Format.date(d,"M月d日 EEEE")).foregroundStyle(Ink.teal).fontWeight(.semibold)
                    Text(tr("  ·  \(Format.length(s.seconds))  ·  \(s.total.formatted()) 次击键  ·  \(s.pitches) 个音", "  ·  \(Format.length(s.seconds))  ·  \(s.total.formatted()) \(s.total == 1 ? "note" : "notes")  ·  \(s.pitches) distinct \(s.pitches == 1 ? "pitch" : "pitches")")).foregroundStyle(Ink.sub)
                } else {
                    Image(systemName:"cursorarrow")
                    Text(tr("选择日期查看当天的触键分布", "Select a day to see which keys you played"))
                }
                Spacer()
                Text(tr("每格代表一天 · 每 15 分钟加深一档", "One square per day · Darker every 15 min")).foregroundStyle(Ink.sub)
            }.font(.system(size:12)).foregroundStyle(Ink.sub).lineLimit(1).minimumScaleFactor(0.85).frame(height:17)
        }.sheetPanel()
        .onChange(of:selected) { if let selected { grid=YearGrid(Calendar.current.component(.year,from:selected)) } }
        .onChange(of:today) { grid=YearGrid(maximum) }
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
