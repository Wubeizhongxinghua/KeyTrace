import SwiftUI

struct Overview:View {
    @ObservedObject var s:Session
    @State private var span = 0
    @State private var chosen:Date?
    init(s:Session,span:Int=0,chosen:Date?=nil,pinned:Int?=nil) {
        self.s=s
        _span=State(initialValue:span)
        _chosen=State(initialValue:chosen)
        _pinned=State(initialValue:pinned)
    }
    private var mode:Int { s.heatMode }
    @State private var hover:Int?
    @State private var pinned:Int?
    @State private var showInfo = false
    var days:[Date:DayStats] { s.showDemo ? s.demoDays : s.days }
    var focus:Date? { chosen ?? (span==0 ? s.today : nil) }
    private func select(_ day:Date) {
        span=0
        chosen=day==s.today ? nil : day
    }
    private var aggregate:DayStats {
        if let d=focus { return days[d] ?? DayStats() }
        let start = Calendar.current.date(byAdding:.day,value:span==1 ? -6 : -29,to:s.today)!
        var total = DayStats()
        for (date,stats) in days where span==3 || (start...s.today).contains(date) { total.merge(stats) }
        return total
    }
    private var period:String {
        if let d = focus { return Format.date(d,"yyyy年M月d日  EEEE") }
        if span == 3 { return tr("全部练习记录", "All practice") }
        let start = Calendar.current.date(byAdding:.day,value:span==1 ? -6:-29,to:s.today)!
        return Format.date(start)+" – "+Format.date(s.today)
    }
    var body:some View {
        let stats = aggregate
        let m = KeyMeasure(stats,mode==1)
        GeometryReader { geo in
            let layout = OverviewLayout(width:geo.size.width)
            let width = layout.contentWidth
            ScrollView {
                VStack(spacing:15) {
                    periodControls(stacked:width < 740)
                    statistics(stats,stacked:width < 800)
                    YearCalendar(days:days,today:s.today,selected:focus,choose:select)
                    heatmap(m,stacked:width < 810)
                    distributions(m,stacked:width < 830)
                    HStack(alignment:.firstTextBaseline) {
                        Image(systemName:s.showDemo ? "sparkles" : "internaldrive")
                        Text(s.showDemo ? tr("示例仅供查看，琴键输入仍计入个人记录。", "The demo is read-only. Your playing still counts toward your own practice.") : tr("相邻触键间隔超过 \(Int(s.idle)) 秒时，整段间隔不计时。", "Gaps longer than \(Int(s.idle)) seconds are excluded from practice time."))
                        Spacer(minLength:0)
                    }.captionInk()
                }.padding(.horizontal,layout.inset).padding(.top,min(20,layout.inset-2)).padding(.bottom,24)
                    .frame(maxWidth:OverviewLayout.maximumWidth).frame(maxWidth:.infinity)
            }
        }
    }
    private func periodControls(stacked:Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment:.leading,spacing:7)) : AnyLayout(HStackLayout(spacing:13))
        return layout {
            HStack(spacing:13) {
                if s.showDemo {
                    Text(tr("模拟数据", "Demo")).font(.system(size:12,weight:.semibold)).foregroundStyle(Ink.rose).padding(.horizontal,10).padding(.vertical,5).background(Ink.rose.opacity(0.1),in:Capsule())
                }
                Text(period).font(.system(size:18,weight:.semibold)).foregroundStyle(Ink.title)
                SmallIcon("info.circle",tr("统计规则", "How practice is counted")) { showInfo = true }
                    .foregroundStyle(Ink.sub)
                    .popover(isPresented:$showInfo) { RulesView(s:s) }
                Spacer(minLength:0)
            }
            HStack(spacing:13) {
                Button(s.showDemo ? tr("返回我的数据", "My data"):tr("查看示例", "View demo")) { s.showDemo.toggle(); chosen=nil; span=0; pinned=nil }
                    .buttonStyle(.plain).foregroundStyle(Ink.teal).font(.system(size:12,weight:.medium))
                if stacked { Spacer(minLength:0) }
                Segment(labels:[tr("今天", "Today"),tr("近 7 天", "7 days"),tr("近 30 天", "30 days"),tr("全部", "All time")],index:Binding(get:{chosen==nil ? span : -1},set:{span=$0;chosen=nil}))
            }.fixedSize(horizontal:!stacked,vertical:false)
        }
    }
    private func statistics(_ stats:DayStats,stacked:Bool) -> some View {
        let gap:CGFloat = stacked ? 9 : 16
        let layout = stacked ? AnyLayout(VStackLayout(spacing:10)) : AnyLayout(HStackLayout(spacing:gap))
        return HStack(spacing:gap) {
            layout {
                HStack(spacing:gap) {
                    metric(tr("练习时长", "Practice time"),Format.clock(stats.seconds),stats.seconds>=3600 ? tr("时:分:秒", "h:mm:ss") : tr("分:秒", "mm:ss"),stacked,true)
                    Divider().frame(height:42)
                    metric(tr("击键次数", "Notes played"),stats.total.formatted(),tr("次", ""),stacked)
                }
                if !stacked { Divider().frame(height:42) }
                HStack(spacing:gap) {
                    metric(tr("弹过的音", "Distinct pitches"),String(stats.pitches),tr("个", ""),stacked)
                    Divider().frame(height:42)
                    metric(tr("平均力度", "Avg. velocity"),stats.total>0 ? String(format:"%.1f",stats.mean) : "—","/ 127",stacked)
                }
            }
            Divider().frame(height:stacked ? 85 : 42)
            RecentBars(today:s.today,days:days,choose:select)
        }.padding(.horizontal,4).padding(.bottom,3)
    }
    private func heatmap(_ m:KeyMeasure,stacked:Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment:.leading,spacing:9)) : AnyLayout(HStackLayout(spacing:12))
        return VStack(alignment:.leading,spacing:13) {
            layout {
                HStack(spacing:12) {
                    PanelTitle(tr("琴键热图", "Keyboard heatmap"))
                    Text("A0 – C8  ·  " + (focus.map { Format.date($0) } ?? period)).captionInk()
                    Spacer(minLength:0)
                }
                HStack(spacing:12) {
                    if m.stats.total > 0 { m.legend }
                    if stacked { Spacer(minLength:0) }
                    Segment(labels:[tr("击键次数", "Notes played"),tr("平均力度", "Avg. velocity")],index:$s.heatMode)
                        .fixedSize()
                }.fixedSize(horizontal:!stacked,vertical:false)
            }
            KeyChart(m:m,hover:$hover,pinned:$pinned)
            layout {
                keyReadout(m).frame(maxWidth:.infinity,alignment:.leading)
                if let k=pinned {
                    Button { pinned=nil } label: { Label(tr("\(Format.pitch(k)) · 取消固定", "\(Format.pitch(k)) · Unpin"),systemImage:"pin.slash") }.buttonStyle(.plain).foregroundStyle(Ink.teal)
                } else { Text(tr("悬停查看  ·  点按固定", "Hover to inspect  ·  Click to pin")).foregroundStyle(Ink.sub) }
            }.frame(minHeight:17).font(.system(size:12))
        }.sheetPanel()
    }
    private func distributions(_ m:KeyMeasure,stacked:Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(spacing:15)) : AnyLayout(HStackLayout(alignment:.top,spacing:15))
        return layout {
            VStack(alignment:.leading,spacing:10) {
                HStack {
                    PanelTitle(tr("八度与音名", "Notes by octave")).fixedSize()
                    Spacer(minLength:0)
                    if (hover ?? pinned) != nil { keyReadout(m) }
                    else { Text(mode == 0 ? tr("击键次数", "Notes played") : tr("平均力度", "Avg. velocity")).captionInk() }
                }.frame(minHeight:25)
                OctaveMatrix(m:m,hover:$hover,pinned:$pinned)
            }.sheetPanel().frame(minWidth:stacked ? 0 : 465,maxWidth:.infinity)
            VelocityChart(stats:m.stats).frame(maxWidth:.infinity)
        }
    }
    private func metric(_ label:String,_ value:String,_ unit:String,_ stacked:Bool,_ accent:Bool=false)->some View {
        let title = Text(label).font(.system(size:13,weight:.medium)).foregroundStyle(Ink.sub)
        let number = Text(value).digits(stacked ? 26 : 32,.semibold).foregroundStyle(accent ? Ink.teal:Ink.title)
        let gap:CGFloat = stacked ? 3 : 7
        return ViewThatFits(in:.horizontal) {
            if !unit.isEmpty {
                VStack(alignment:.leading,spacing:gap) {
                    title
                    HStack(alignment:.firstTextBaseline,spacing:6) { number; Text(unit).captionInk(11) }
                }.fixedSize()
            }
            VStack(alignment:.leading,spacing:gap) {
                HStack(alignment:.firstTextBaseline,spacing:5) {
                    title
                    if !unit.isEmpty { Text(unit).captionInk(11) }
                }.lineLimit(1).minimumScaleFactor(0.8)
                number.lineLimit(1).minimumScaleFactor(0.55)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    @ViewBuilder func keyReadout(_ m:KeyMeasure)->some View {
        if let k = hover ?? pinned {
            let count = m.stats.counts[k]
            let strength = count>0 ? String(format:"%.1f",m.stats.mean(at:k)):"—"
            HStack(spacing:9) {
                Text(Format.pitch(k)).digits(13,.bold).foregroundStyle(m.accent)
                Text(tr("MIDI \(k)  ·  \(count.formatted()) 次  ·  平均力度 \(strength)", "MIDI \(k)  ·  \(count.formatted()) \(count == 1 ? "note" : "notes")  ·  Avg. vel. \(strength)")).monospacedDigit().foregroundStyle(Ink.body)
            }.font(.system(size:12)).lineLimit(1).minimumScaleFactor(0.82)
        } else if m.stats.total > 0 {
            let k = (21...108).max { m.stats.counts[$0]<m.stats.counts[$1] }!
            if m.stats.counts[k]>0 {
                Text(tr("最常弹  \(Format.pitch(k))  ·  \(m.stats.counts[k].formatted()) 次", "Most played  \(Format.pitch(k))  ·  \(m.stats.counts[k].formatted()) \(m.stats.counts[k] == 1 ? "time" : "times")")).foregroundStyle(Ink.body)
            } else { Text(tr("所选音符超出 A0 – C8 音域", "All notes fall outside A0 – C8")).foregroundStyle(Ink.sub) }
        } else {
            Text(!s.ready ? tr("请打开或新建练习存档。", "Open or create a practice archive.") : focus == s.today ? (s.name == nil ? tr("连接 MIDI 钢琴后，弹奏会自动记录在这里。", "Connect a MIDI piano to track your practice here.") : tr("已连接钢琴，弹下第一个音开始统计。", "Piano connected. Play a note to start tracking.")) : tr("所选日期没有击键记录。", "No notes played during this period.")).foregroundStyle(Ink.sub)
        }
    }
}
struct RulesView:View {
    @ObservedObject var s:Session
    var body:some View {
        ViewThatFits(in:.vertical) {
            rules.fixedSize(horizontal:false,vertical:true)
            ScrollView { rules }
        }.frame(width:400).frame(maxHeight:350)
    }
    private var rules:some View {
        VStack(alignment:.leading,spacing:12) {
            PanelTitle(tr("练习如何计时", "How practice time is counted"))
            Text(tr("从第一个音开始，累计相邻按键与松键之间的时间。和弦同时按下的每个音各计一次，时间只算一遍。长于下方阈值的间隔整段扣除。", "Timing starts with the first note and adds up the gaps between key presses and releases. Each note in a chord counts separately, but the time counts once. Gaps longer than the limit below are excluded in full."))
            Picker(tr("停顿阈值", "Pause limit"),selection:$s.idle) {
                ForEach([15.0,30,60,120],id:\.self) { Text(tr("\(Int($0)) 秒", "\(Int($0)) s")).tag($0) }
            }.pickerStyle(.segmented)
            Text(tr("设置对新输入生效。力度是 MIDI 触键速度，范围 1–127。灰色表示没有击键。点击屏幕键盘可试音和录制，不计入练习。", "The limit applies to new input. MIDI velocity ranges from 1 to 127. Gray keys were not played. You can play and record the onscreen keyboard without adding practice time or notes to your stats."))
            Divider()
            Text(tr("关闭窗口后继续统计，退出应用后停止。只有开启录音时才会保存可回放的演奏。", "Tracking continues when you close the window and stops when you quit. To play back a performance later, start a recording before you play."))
            Button(tr("在访达中显示当前存档", "Show Current Archive in Finder")) { s.showArchiveInFinder() }.disabled(!s.ready)
        }.foregroundStyle(Ink.body).lineSpacing(3).padding(20)
    }
}
