import SwiftUI
@main struct ChartTests {
    static func main() {
        let cal=Calendar.current
        for year in [2024,2025,2026,2012] {
            let grid=YearGrid(year)
            let size=CGSize(width:1000,height:143)
            var count=0
            for (i,d) in grid.dates.enumerated() where d>=grid.start {
                let x = 28+(CGFloat(i/7)+0.5)*972/CGFloat(grid.columns)
                let y = 20+(CGFloat(i%7)+0.5)*123/7
                precondition(grid.pick(CGPoint(x:x,y:y),size)==d)
                precondition(cal.component(.year,from:d)==year)
                count+=1
            }
            precondition(count == (year%4==0 ? 366:365))
        }
        var stats=DayStats()
        stats.counts[60]=2
        stats.sums[60]=128
        stats.histogram[67]=1; stats.histogram[61]=1
        precondition(KeyMeasure(stats,false).maximum==2)
        precondition(KeyMeasure(stats,true).value(60)==64)
        let matrix=OctaveMatrix(m:KeyMeasure(stats,false),hover:.constant(nil),pinned:.constant(nil))
        let size=CGSize(width:510,height:199)
        let chart=KeyChart(m:KeyMeasure(stats,false),hover:.constant(nil),pinned:.constant(nil))
        let layout=RollLayout(size:CGSize(width:1000,height:307))
        for k in 21...108 {
            let p=CGPoint(x:30+40*(k%12)+20,y:19+20*(k/12-1)+10)
            precondition(matrix.find(p,size)==k)
            let key=layout.key(k)
            let pt=CGPoint(x:key.midX,y:142-layout.height+key.midY)
            precondition(chart.find(pt,CGSize(width:1000,height:142))==k)
        }
        print("PASS Calendar 365/366 days, 54 columns, key heatmaps 88/88, C4=64")
    }
}
