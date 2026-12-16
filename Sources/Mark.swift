import SwiftUI

struct Mark:View {
    var body:some View {
        Canvas { g,size in
            let side=min(size.width,size.height)
            g.scaleBy(x:side/100,y:side/100)
            let tile = Path(roundedRect:CGRect(x:0,y:0,width:100,height:100),cornerRadius:23)
            g.fill(tile,with:.linearGradient(Gradient(colors:[Color(rgb:0x20998A),Color(rgb:0x0A645F),Color(rgb:0x103B49)]),startPoint:.zero,endPoint:CGPoint(x:88,y:103)))
            for i in 0..<5 {
                let h = [34,48,31,52,63][i]
                g.box(CGRect(x:17+i*14,y:82-h,width:11,height:h),i == 3 ? Color(rgb:0x86E6BF):.white,3)
            }
            for i in [1,2,4] {
                g.box(CGRect(x:13+i*14,y:34,width:6,height:25),Color(rgb:0x134C51),2)
            }
            g.box(CGRect(x:59,y:15,width:11,height:11),Color(rgb:0x86E6BF),3)
        }
    }
}
