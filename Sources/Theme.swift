import SwiftUI

extension Color {
    init(rgb:Int) {
        self.init(.sRGB,red:Double(rgb>>16&255)/255,green:Double(rgb>>8&255)/255,blue:Double(rgb&255)/255)
    }
}
enum Ink {
    static let title = Color(rgb:0x192E3A)
    static let body = Color(rgb:0x435866)
    static let sub = Color(rgb:0x60737E)
    static let teal = Color(rgb:0x08796C)
    static let mint = Color(rgb:0xE3F4EE)
    static let line = Color(rgb:0xDEE6E8)
    static let empty = Color(rgb:0xEDF2F3)
    static let paper = Color(rgb:0xF5F8F8)
    static let rose = Color(rgb:0xAD4468)
    static let coral = Color(rgb:0xCF4848)
    static let calendar = [0xEAF0F1,0xCBECDD,0x91D7BE,0x47B397,0x138473,0x07554F].map(Color.init(rgb:))
    static func day(_ d:DayStats?) -> Color {
        guard let d, d.seconds > 0 || d.total > 0 else { return calendar[0] }
        return calendar[1+min(4,Int(d.seconds/900))]
    }
    static func level(_ t:Double, velocity:Bool)->Color {
        let ramp = velocity ? [0xF9E5DC,0xEBB4AC,0xD47D89,0xAC456A,0x712044] : [0xD7EFEF,0x93D4D3,0x4BAFB9,0x277C97,0x184862]
        let u = min(1,max(0,t))*4
        let i = min(3,Int(u)), f = u - Double(i)
        func ch(_ offset:Int)->Double {
            let a = Double(ramp[i] >> offset & 255), b = Double(ramp[i+1] >> offset & 255)
            return (a+(b-a)*f)/255
        }
        return Color(.sRGB,red:ch(16),green:ch(8),blue:ch(0))
    }
}
struct OverviewLayout {
    static let maximumWidth:CGFloat=1520
    let inset:CGFloat
    let contentWidth:CGFloat

    init(width:CGFloat) {
        // Avoid pushing the calendar back to two bands as the window grows.
        inset=min(28,max(14,(width-620)/5))
        contentWidth=min(width,Self.maximumWidth)-2*inset
    }
}
extension View {
    func sheetPanel(pad:CGFloat = 20) -> some View {
        padding(pad).background(.white,in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(Ink.line,lineWidth:0.85))
    }
    func digits(_ size:CGFloat = 13, _ weight:Font.Weight = .medium) -> some View {
        font(.system(size:size,weight:weight,design:.rounded).monospacedDigit())
    }
    func captionInk(_ size:CGFloat = 12) -> some View {
        font(.system(size:size)).foregroundStyle(Ink.sub)
    }
}
struct ActionStyle:ButtonStyle {
    var fill:Color = Ink.teal
    var foreground:Color = .white
    var large = false
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:large ? 14:13,weight:.semibold))
            .padding(.horizontal,large ? 21:14).frame(height:large ? 40:32)
            .foregroundStyle(foreground)
            .background(fill,in:RoundedRectangle(cornerRadius:large ? 11:9))
            .opacity(!enabled ? 0.42 : configuration.isPressed ? 0.73 : 1)
            .contentShape(Rectangle())
    }
}
struct Segment:View {
    let labels:[String]
    @Binding var index:Int
    var body:some View {
        HStack(spacing:2) {
            ForEach(labels.indices,id:\.self) { i in
                Button {
                    index = i
                } label: {
                    Text(labels[i]).lineLimit(1).minimumScaleFactor(0.85).font(.system(size:12,weight:i == index ? .semibold:.medium))
                        .foregroundStyle(i == index ? Ink.title:Ink.sub)
                        .padding(.horizontal,UIStrings.english ? 9 : 12).frame(height:25).contentShape(Rectangle())
                        .background {
                            if i == index { RoundedRectangle(cornerRadius:6).fill(.white).shadow(color:.black.opacity(0.09),radius:1.5,y:1) }
                        }
                }.buttonStyle(.plain).accessibilityAddTraits(i == index ? .isSelected:[])
            }
        }.padding(3).background(Ink.empty,in:RoundedRectangle(cornerRadius:9))
    }
}
struct PanelTitle:View {
    let text:String
    init(_ t:String) { text = t }
    var body:some View { Text(text).font(.system(size:16,weight:.semibold)).foregroundStyle(Ink.title) }
}
struct SmallIcon:View {
    let icon:String
    let tip:String
    let action:()->Void
    init(_ icon:String, _ tip:String,action:@escaping ()->Void) { self.icon=icon; self.tip=tip; self.action=action }
    var body:some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:14,weight:.medium)).frame(width:29,height:29).contentShape(Rectangle())
        }.buttonStyle(.plain).help(tip).accessibilityLabel(tip)
    }
}
extension GraphicsContext {
    func box(_ rect:CGRect,_ color:Color,_ radius:CGFloat=0) {
        fill(Path(roundedRect:rect,cornerRadius:radius),with:.color(color))
    }
    func label(_ string:String,at point:CGPoint, anchor:UnitPoint = .center, size:CGFloat=11, color:Color = Ink.sub, weight:Font.Weight = .regular) {
        draw(Text(string).font(.system(size:size,weight:weight).monospacedDigit()).foregroundColor(color),at:point,anchor:anchor)
    }
}
