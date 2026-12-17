import SwiftUI
@main struct ChartTests {
    static func main() {
        let cal=Calendar.current
        var checks=0
        for year in [2012,2018,2023,2024,2025,2026] {
            let grid=YearGrid(year)
            precondition(grid.columns==(year==2012 ? 54:53))
            let wrap=CGFloat(grid.columns*12+28)
            for scale:CGFloat in [1,2] {
                var previousWidth:CGFloat=0
                var previousBands=2
                for window in stride(from:CGFloat(540),through:1800,by:1/scale) {
                    let innerWidth=OverviewLayout(width:window).contentWidth-40
                    let cells=CalendarCells(grid:grid,width:innerWidth,scale:scale)
                    precondition(innerWidth>=previousWidth && cells.bands<=previousBands)
                    previousWidth=innerWidth
                    previousBands=cells.bands
                }
                precondition(previousBands==1)
                for width:CGFloat in [325,438,452.5,509,622,wrap-0.5,wrap,wrap+0.5,835,961.5,1074,1424,1920,2390] {
                    let cells=CalendarCells(grid:grid,width:width,scale:scale)
                    precondition(cells.bands==(width<wrap ? 2:1))
                    precondition(grid.pick(.zero,in:cells)==nil)
                    precondition(grid.pick(CGPoint(x:width,y:35),in:cells)==nil)
                    precondition(grid.pick(CGPoint(x:52,y:cells.height),in:cells)==nil)
                    precondition(grid.pick(CGPoint(x:29,y:11),in:cells)==nil)
                    if cells.bands==2 {
                        precondition(grid.pick(CGPoint(x:45,y:cells.stride-4),in:cells)==nil)
                        precondition(grid.pick(CGPoint(x:45,y:cells.stride+6),in:cells)==nil)
                    }
                    var seen=Set<Date>()
                    for i in 0..<(grid.columns*7) {
                        let r=cells.rect(column:i/7,row:i%7)
                        precondition(r.width==r.height && r.width==cells.side && r.width>0)
                        precondition(r.minX>=28 && r.minY>=20 && r.maxX<=width && r.maxY<=cells.height)
                        for v in [r.minX,r.maxX,r.minY,r.maxY] { precondition((v*scale).rounded()==v*scale) }
                        let expected=grid.dates.indices.contains(i) && grid.dates[i]>=grid.start ? grid.dates[i]:nil
                        for point in [CGPoint(x:r.midX,y:r.midY),r.origin,CGPoint(x:r.maxX-0.01,y:r.maxY-0.01)] {
                            precondition(grid.pick(point,in:cells)==expected)
                            checks+=1
                        }
                        if let day=expected {
                            precondition(cal.component(.year,from:day)==year && seen.insert(day).inserted)
                        }
                    }
                    precondition(seen.count==(year%4==0 ? 366:365))
                }
            }
        }
        print("PASS square cells at 1×/2×, single and split years, \(checks) hit targets")
        var stats=DayStats()
        stats.counts[60]=2
        stats.sums[60]=128
        stats.histogram[67]=1; stats.histogram[61]=1
        precondition(KeyMeasure(stats,false).maximum==2)
        precondition(KeyMeasure(stats,true).value(60)==64)
        let matrix=OctaveMatrix(m:KeyMeasure(stats,false),hover:.constant(nil),pinned:.constant(nil))
        let size=CGSize(width:510,height:199)
        let chart=KeyChart(m:KeyMeasure(stats,false),hover:.constant(nil),pinned:.constant(nil))
        for width:CGFloat in [472,710,883.5,884,1000,1424] {
            let layout=RollLayout(size:CGSize(width:width,height:307))
            let top:CGFloat=142-layout.height-(layout.unit<17 ? 18:0)
            let size=CGSize(width:width,height:142)
            for k in 21...108 {
                let key=layout.key(k)
                precondition(chart.find(CGPoint(x:key.midX,y:top+key.midY),size)==k)
                precondition(chart.find(CGPoint(x:key.midX,y:8),size)==k)
            }
        }
        for k in 21...108 {
            let p=CGPoint(x:30+40*(k%12)+20,y:19+20*(k/12-1)+10)
            precondition(matrix.find(p,size)==k)
        }
        print("PASS Calendar 365/366 days, 54 columns, key heatmaps 88/88, C4=64")
    }
}
