import SwiftUI
import AppKit

/// Keys use keyboard-local coordinates. A bar and a click share the same key geometry.
struct RollLayout {
    static let white = (21...108).filter { !black($0) }
    static let sharp = (21...108).filter { black($0) }

    static func black(_ pitch: Int) -> Bool {
        switch pitch % 12 {
        case 1, 3, 6, 8, 10: return true
        default: return false
        }
    }

    let size: CGSize
    let unit: CGFloat
    let height: CGFloat
    var line: CGFloat { size.height - height }

    init(size: CGSize) {
        self.size = size
        unit = size.width / 52
        height = min(124, unit * 4.6, size.height * 0.27)
    }

    func key(_ pitch: Int) -> CGRect {
        // White key index, or the boundary directly underneath a sharp.
        let offset = [0, 1, 1, 2, 2, 3, 4, 4, 5, 5, 6, 6][pitch % 12]
        let x = CGFloat((pitch / 12 - 1) * 7 + offset - 5) * unit
        if Self.black(pitch) {
            return CGRect(x: x - unit * 0.31, y: 0, width: unit * 0.62, height: height * 0.62)
        }
        return CGRect(x: x, y: 0, width: unit, height: height)
    }

    func pitch(at point: CGPoint) -> Int? {
        guard point.x >= 0, point.x < size.width, point.y >= 0, point.y < height else { return nil }
        let white = Self.white[min(51, Int(point.x / unit))]
        for neighbor in [white - 1, white + 1] where (21...108).contains(neighbor) && Self.black(neighbor) {
            if key(neighbor).contains(point) { return neighbor }
        }
        return white
    }

    func bar(_ note: RollNote, time: Double, horizon: Double, live: Bool) -> CGRect {
        let key = key(note.pitch)
        let near = live ? time - note.end : note.start - time
        let far = live ? time - note.start : note.end - time
        let bottom = line * (1 - max(0, near) / horizon)
        let top = line * (1 - min(far, horizon) / horizon)
        let width = key.width * (Self.black(note.pitch) ? 0.87 : 0.77)
        return CGRect(x: key.midX - width / 2, y: min(top, bottom - 3),
                      width: width, height: max(3, bottom - top))
    }
}

/// Keep the recording's immutable storage while indexing. Any edit then gets a new
/// buffer through Array's copy-on-write semantics. Short live buffers need no index.
final class RollIndex {
    private var snapshot: [RollNote] = []
    private var ends: [Double] = []
    private let block = 64

    func visible(in notes: [RollNote], from low: Double, through high: Double) -> [RollNote] {
        guard notes.count > 512 else {
            if !snapshot.isEmpty { snapshot = []; ends = [] }
            return notes.filter { $0.start <= high && $0.end >= low }
        }
        let same = notes.count == snapshot.count && notes.withUnsafeBufferPointer { input in
            snapshot.withUnsafeBufferPointer { $0.baseAddress == input.baseAddress }
        }
        if !same {
            snapshot = notes
            var leaves = 1
            while leaves * block < notes.count { leaves *= 2 }
            ends = [Double](repeating: -.infinity, count: leaves * 2)
            for i in notes.indices {
                let leaf = leaves + i / block
                ends[leaf] = max(ends[leaf], notes[i].end)
            }
            for i in (1..<leaves).reversed() {
                ends[i] = max(ends[i * 2], ends[i * 2 + 1])
            }
        }
        // Each subtree's maximum end preserves sustained notes across arbitrary seeks.
        var result: [RollNote] = []
        func collect(_ node: Int, _ first: Int, _ length: Int) {
            guard first < notes.count, ends[node] >= low, notes[first].start <= high else { return }
            if length == block {
                for i in first..<min(first + block, notes.count) {
                    if notes[i].start > high { break }
                    if notes[i].end >= low { result.append(notes[i]) }
                }
            } else {
                collect(node * 2, first, length / 2)
                collect(node * 2 + 1, first + length / 2, length / 2)
            }
        }
        collect(1, 0, ends.count / 2 * block)
        return result
    }
}

final class RollPointer {
    private var held: Int?

    func move(to pitch: Int?, send: (Int, Bool) -> Void) {
        guard pitch != held else { return }
        let previous = held
        held = pitch
        if let previous { send(previous, false) }
        if let pitch { send(pitch, true) }
    }
}

/// Stable identifiers preserve the original three user preferences.
enum RollStyle:Int, CaseIterable {
    case aurora, amber, simple, tide, ribbon, ember, neon, ink
    init(_ id:Int) { self = Self(rawValue:id) ?? .aurora }

    var name:String {
        let names = UIStrings.english
            ? ["Aurora","Amber","Minimal","Tide","Ribbon","Ember","Neon","Ink"]
            : ["极光","琥珀","极简","潮汐","流光","星火","霓虹","水墨"]
        return names[rawValue]
    }
    var detail:String {
        let details = UIStrings.english
            ? ["Stardust and glass bars","Golden halos","Solid bars","Ripples and bubbles",
               "Ribbons and light trails","Sparks and embers","Neon outlines","Ink drops on paper"]
            : ["星尘与玻璃音柱","金色光晕","纯色音条","水波与气泡","丝带与光轨","火星与余烬","霓虹线框","宣纸与墨点"]
        return details[rawValue]
    }
    var paper:Bool { self == .ink }
    // Controls over the roll follow its backdrop, even on paper in a dark window.
    var accent:Color { VelocityPalette.rgb(paper ? 0x08796C : 0x8DE2DF) }
    var text:Color { paper ? Color(white:0.12) : .white }
    var background:[Color] {
        let colors:[Int]
        switch self {
        case .aurora: colors=[0x060C1B,0x0D162A,0x091321]
        case .amber: colors=[0x170D1C,0x301B26,0x180E11]
        case .simple: colors=[0x151B25,0x151B25,0x151B25]
        case .tide:   colors=[0x020E1E,0x07354B,0x06444C]
        case .ribbon: colors=[0x120D28,0x201641,0x231736]
        case .ember:  colors=[0x0E090E,0x1C0C0A,0x371607]
        case .neon:   colors=[0x070416,0x140B2A,0x0F0523]
        case .ink:    colors=[0xF9F6EE,0xF3F1E7,0xEEEBDD]
        }
        return colors.map(VelocityPalette.rgb)
    }
}

/// Each pitch has a hue, but the same perceived light-to-dark direction in every
/// preset. No dependence on the current take's range, playback speed or volume.
enum VelocityPalette {
    static func rgb(_ value:Int) -> Color {
        Color(.sRGB,red:Double(value >> 16 & 255)/255,
              green:Double(value >> 8 & 255)/255,blue:Double(value & 255)/255)
    }

    static func components(_ style:RollStyle,_ pitch:Int,_ velocity:Int) -> SIMD3<Double> {
        let t = min(1,max(0,Double(pitch-35)/52))
        let ends:(Int,Int,Int)
        switch style {
        case .aurora: ends=(0x00AB83,0x0087D5,0x8045EE)
        case .amber: ends=(0xE59905,0xEF7022,0xDB3852)
        case .simple: ends=(0x538CDC,0x538CDC,0x538CDC)
        case .tide: ends=(0x036CCB,0x00A3B6,0x009A7E)
        case .ribbon: ends=(0x5650F2,0xBC48CB,0xE74888)
        case .ember: ends=(0xDA3420,0xEB5306,0xE88903)
        case .neon: ends=(0x00B3D1,0x6641EE,0xF51A92)
        case .ink: ends=(0x25494D,0x1F4244,0x333746)
        }
        func triple(_ c:Int) -> SIMD3<Double> {
            SIMD3(Double(c >> 16 & 255),Double(c >> 8 & 255),Double(c & 255))/255
        }
        let u = t < 0.5 ? t*2 : (t-0.5)*2
        let a = t < 0.5 ? triple(ends.0) : triple(ends.1)
        let b = t < 0.5 ? triple(ends.1) : triple(ends.2)
        let hue = a + (b-a)*u
        // Match the luma of saturated pigments before mixing with white/black.
        let level = hue.x*0.2126 + hue.y*0.7152 + hue.z*0.0722
        let target = style.paper ? 0.265 : 0.54
        let white = SIMD3<Double>(repeating:1)
        let base = level > target ? hue*(target/level) : hue+(white-hue)*((target-level)/(1-level))
        let v = Double(min(127,max(1,velocity))-1)/126
        let depth = style.paper ? 0.78-0.71*v : 0.95-0.65*v
        return depth > target ? base+(white-base)*((depth-target)/(1-target)) : base*(depth/target)
    }

    static func color(_ style:RollStyle,_ pitch:Int,_ velocity:Int)->Color {
        let c=components(style,pitch,velocity)
        return Color(.sRGB,red:c.x,green:c.y,blue:c.z)
    }
}

struct RollView: View {
    let notes: [RollNote]
    let time: Double
    let duration: Double
    let live: Bool
    let style: Int
    let horizon: Double
    let onKey: (Int, Bool) -> Void
    var intensity:Double = 0.8

    @State private var index = RollIndex()
    @State private var pointer = RollPointer()
    @State private var hover:CGPoint?
    @GestureState private var dragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let now = !live && duration > 0 ? min(time, duration) : time
        let span = min(8, max(2, horizon))
        let strength = reduceMotion ? 0.0 : min(1,max(0,intensity))
        let sparks = style != 2 && strength > 0
        let visible = index.visible(in: notes, from: now - (live ? span : sparks ? 0.7 : 0),
                                    through: now + (live ? 0 : span))
        GeometryReader { proxy in
            let piano = RollLayout(size: proxy.size)
            Canvas(opaque: true) { context, size in
                guard size.width > 0, size.height > 0 else { return }
                RollFrame(piano: piano, time: now, span: span, live: live,
                          style: RollStyle(style), intensity: strength).draw(context, visible)
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active(let p) = phase, p.y < piano.line { hover = p }
                else { hover=nil }
            }
            .overlay(alignment:.topLeading) {
                if let p=hover,let note = visible.last(where:{ note in
                    (21...108).contains(note.pitch) && (live || note.end > now) &&
                    piano.bar(note,time:now,horizon:span,live:live).contains(p)
                }) {
                    Text(Format.pitch(note.pitch) + tr("   ·   力度 ", "   ·   Velocity ") + String(note.velocity))
                        .font(.system(size:12,weight:.medium).monospacedDigit())
                        .foregroundStyle(.white).padding(.horizontal,9).padding(.vertical,6)
                        .background(Color(white:0.08).opacity(0.92),in:RoundedRectangle(cornerRadius:7))
                        .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(.white.opacity(0.3)))
                        .offset(x:max(4,min(p.x+10,piano.size.width-(UIStrings.english ? 158:130))),y:p.y>42 ? p.y-35:p.y+12)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                Color.clear.frame(height: piano.height)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .updating($dragging) { _, state, _ in state = true }
                        .onChanged { pointer.move(to: piano.pitch(at: $0.location), send: onKey) }
                        .onEnded { _ in release() })
                    .allowsHitTesting(live)
                    .accessibilityLabel(tr("钢琴键盘，A0 到 C8", "Piano keyboard, A0 to C8"))
            }
        }
        .onChange(of: dragging) { if !dragging { release() } }
        .onChange(of: live) { hover=nil; release() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in release() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in release() }
        .onDisappear(perform: release)
    }

    private func release() { pointer.move(to: nil, send: onKey) }
}

private extension GraphicsContext {
    func wash(_ path: Path, in rect: CGRect, _ colors: [Color], across: Bool = false) {
        let end = across ? CGPoint(x: rect.maxX, y: rect.minY) : CGPoint(x: rect.minX, y: rect.maxY)
        fill(path, with: .linearGradient(Gradient(colors: colors), startPoint: rect.origin, endPoint: end))
    }

    func light(_ color: Color, at center: CGPoint, radius: CGFloat, aspect: CGFloat = 1) {
        var g = self
        g.translateBy(x: center.x, y: center.y)
        g.scaleBy(x: 1, y: aspect)
        let rect = CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)
        g.fill(Path(rect), with: .radialGradient(Gradient(colors: [color, color.opacity(0.32), color.opacity(0)]),
                                                center: .zero, startRadius: 0, endRadius: radius))
    }
}

struct RollFrame {
    let piano: RollLayout
    let time: Double
    let span: Double
    let live: Bool
    let style: RollStyle
    let intensity: Double
    var sparks:Bool { style != .simple && intensity > 0 }

    private var line: CGFloat { piano.line }
    private var width: CGFloat { piano.size.width }
    private var unit: CGFloat { piano.unit }

    private func tint(_ pitch: Int) -> Color {
        VelocityPalette.color(style,pitch,74)
    }
    private func pigment(_ n:RollNote)->Color {
        VelocityPalette.color(style,n.pitch,n.velocity)
    }

    func draw(_ g: GraphicsContext, _ notes: [RollNote]) {
        backdrop(g)
        var active: [Int: RollNote] = [:]
        var field = g
        field.clip(to: Path(CGRect(x: 0, y: 0, width: width, height: line)))
        for sharp in [false, true] {
            for n in notes where (21...108).contains(n.pitch) && RollLayout.black(n.pitch) == sharp {
                guard live || n.end > time else { continue }
                if n.start <= time, n.end > time { active[n.pitch] = n }
                crystal(field, n)
            }
        }
        if sparks { ornament(field, notes) }
        keys(g, active)
        rail(g, active)
        if sparks && style != .amber && style != .ribbon {
            for n in notes where (21...108).contains(n.pitch) && n.start <= time && time - n.end < 0.7 {
                particles(field, n)
            }
        }
    }

    private func backdrop(_ g: GraphicsContext) {
        let bounds = CGRect(origin: .zero, size: piano.size)
        g.wash(Path(bounds), in: bounds, style.background)
        if sparks && !style.paper {
            g.light(tint(41).opacity(0.12*intensity), at: CGPoint(x: width * 0.28, y: line),
                    radius: width * 0.48, aspect: line / width)
            g.light(tint(82).opacity(0.18*intensity), at: CGPoint(x: width * 0.72, y: line * 0.88),
                    radius: width * 0.47, aspect: line * 1.6 / width)
        }
        if style.paper {
            let sun=CGRect(x:width*0.795,y:line*0.22,width:line*0.16,height:line*0.16)
            g.fill(Path(ellipseIn:sun),with:.color(VelocityPalette.rgb(0xC6513A).opacity(0.77)))
            for layer in 0...2 {
                var mountains=Path()
                mountains.move(to:CGPoint(x:0,y:line))
                for i in 0...145 {
                    let x=Double(i)/145, l=Double(layer)
                    let crest = abs(2*x-1)*(0.48+0.14*sin(15*x+3*l)+0.052*cos(51*x+4*l)+0.012*sin(179*x))
                    mountains.addLine(to:CGPoint(x:x*width,y:line*(0.84+0.075*l-crest*(1-0.18*l))))
                }
                mountains.addLine(to:CGPoint(x:width,y:line))
                g.wash(mountains,in:CGRect(x:0,y:line*0.27,width:width,height:line*0.74),
                       [tint(42).opacity(0.24),tint(64).opacity(0.025)])
            }
        }
        var fine = Path()
        var strong = Path()
        for p in RollLayout.white {
            let x = piano.key(p).minX
            let rect = CGRect(x: x - 0.4, y: 0, width: 0.8, height: line)
            if p % 12 == 0 {
                strong.addRect(rect)
            } else {
                fine.addRect(rect)
            }
        }
        let step = line / span > 76 ? 0.5 : 1.0
        let phase = (live ? time : -time).truncatingRemainder(dividingBy: step * 2)
        for i in -2...Int(span / step) + 2 {
            let y = line * (1 - (phase + Double(i) * step) / span)
            guard y > 0 && y < line else { continue }
            let rect = CGRect(x: 0, y: y, width: width, height: 0.85)
            if i.isMultiple(of: 2) { strong.addRect(rect) } else { fine.addRect(rect) }
        }
        if style != .ink { g.fill(fine, with: .color(.white.opacity(style == .neon ? 0.075 : 0.043))) }
        g.fill(strong, with: .color(style.text.opacity(style.paper ? 0.045 : 0.10)))
        if sparks && [.aurora,.ember,.ribbon].contains(style) {
            // Fixed locations and a clock-based twinkle keep pause and seek deterministic.
            for i in 1...Int(max(1, width / 12)) {
                let a = Double(i)
                let x = width * (a * 0.618034).truncatingRemainder(dividingBy: 1)
                let y = line * (1 - pow(abs(sin(a * 31.671)), 4) * 0.9)
                let r = 0.8 + abs(cos(a * 53)) * 1.3
                let point = CGRect(x: x, y: y, width: r, height: r)
                let alpha = intensity*(0.24 + 0.16 * sin(time * 1.6 + a))
                g.fill(Path(ellipseIn: point), with: .color(tint(38 + Int(x / width * 46)).opacity(alpha)))
            }
        }
    }

    private func crystal(_ g: GraphicsContext, _ note: RollNote) {
        var rect = piano.bar(note, time: time, horizon: span, live: live)
        let contact = note.start <= time && note.end > time
        if rect.height > 5 {
            rect.origin.y += 0.8
            rect.size.height -= contact ? 0.8 : 1.6
        }
        let r = min(4.4, rect.width * 0.29, rect.height / 2)
        let glass = Path(roundedRect: rect, cornerRadius: r)
        let color = pigment(note)
        let power = Double(note.velocity) / 127
        if sparks && !style.paper {
            let extra:CGFloat = style == .neon ? 0.95 : 0.55
            let halo = rect.insetBy(dx: -unit * extra, dy: -2)
            let glow = tint(note.pitch).opacity(intensity * (0.14 + power * 0.23))
            g.wash(Path(roundedRect: halo, cornerRadius: 6), in: halo,
                   [color.opacity(0), glow, color.opacity(0)], across: true)
        }
        let edge = style.paper ? Color.black : Color.white
        switch style {
        case .simple, .ink:
            let bar = Path(roundedRect:rect,cornerRadius:style.paper ? r : 1)
            g.fill(bar,with:.color(color))
            if style.paper {
                let vein=CGRect(x:rect.minX+rect.width*0.23,y:rect.minY,width:0.7,height:rect.height)
                g.fill(Path(vein),with:.color(.white.opacity(0.26)))
            }
            g.stroke(bar,with:.color(edge.opacity(0.24)),lineWidth:0.6)
        case .neon:
            let bar=Path(roundedRect:rect,cornerRadius:1.4)
            g.fill(bar,with:.color(color))
            g.stroke(bar,with:.color(.white.opacity(0.86)),lineWidth:1.1)
            if rect.height>9 {
                let core=Path(roundedRect:rect.insetBy(dx:2.0,dy:2.1),cornerRadius:0.8)
                g.stroke(core,with:.color(.black.opacity(0.36)),lineWidth:0.9)
            }
        case .ribbon, .tide:
            let bar=Path(roundedRect:rect,cornerRadius:min(rect.width,rect.height)/2)
            g.fill(bar,with:.color(color))
            g.wash(bar,in:rect,[edge.opacity(0.30),edge.opacity(0.02),.black.opacity(0.08)],across:true)
            g.stroke(bar,with:.color(.white.opacity(0.66)),lineWidth:0.85)
            if rect.height>12 {
                let bead=CGRect(x:rect.midX-1.35,y:rect.maxY-5.4,width:2.7,height:2.7)
                g.fill(Path(ellipseIn:bead),with:.color(.white.opacity(0.77)))
            }
        default:
            g.fill(glass, with: .color(color))
            g.wash(glass, in: rect, [.white.opacity(0.25), .white.opacity(0.02),
                                     .black.opacity(0.07), .white.opacity(0.16)], across: true)
            g.wash(glass, in: rect, [.white.opacity(0.16), .white.opacity(0),
                                     .white.opacity(0.12)])
            g.stroke(glass, with: .color(.white.opacity(0.53)), lineWidth: 0.8)
            if rect.height > 8 {
                let cap = CGRect(x: rect.minX + r * 0.67, y: rect.minY + 1,
                                 width: rect.width - 1.34 * r, height: 1.1)
                g.fill(Path(roundedRect: cap, cornerRadius: 0.55), with: .color(.white.opacity(0.54)))
            }
        }
    }

    private func keys(_ context: GraphicsContext, _ active: [Int: RollNote]) {
        var g = context
        g.translateBy(x: 0, y: line)
        let bed = CGRect(x: 0, y: 0, width: width, height: piano.height)
        g.fill(Path(bed), with: .color(Color(white: 0.045)))
        let lip = max(2.5, unit * 0.19)
        var bases = Path()
        var faces = Path()
        for p in RollLayout.white {
            let key = piano.key(p).insetBy(dx: 0.57, dy: 0)
            bases.addRoundedRect(in: key, cornerSize: CGSize(width: 2.7, height: 2.7))
            var face = key
            face.size.height -= lip
            faces.addRoundedRect(in: face, cornerSize: CGSize(width: 2.4, height: 2.4))
        }
        g.fill(bases, with: .color(Color(red: 0.55, green: 0.58, blue: 0.66)))
        g.wash(faces, in: bed, [Color(white: 0.61), Color(white: 0.88),
                                 Color(red: 0.93, green: 0.94, blue: 0.97), .white])
        g.stroke(faces, with: .color(.white.opacity(0.65)), lineWidth: 0.48)
        for (p, note) in active where !RollLayout.black(p) {
            let key = piano.key(p).insetBy(dx: 0.53, dy: 0)
            let color = pigment(note)
            let face = Path(roundedRect: key, cornerRadius: 2.4)
            g.wash(face, in: key, [color, color.opacity(0.86), color])
            g.stroke(face, with: .color(.white.opacity(0.66)), lineWidth: 0.9)
        }
        var shadow = Path()
        var blacks = Path()
        var tops = Path()
        var glints = Path()
        for p in RollLayout.sharp {
            let key = piano.key(p)
            shadow.addRoundedRect(in: key.insetBy(dx: -1.4, dy: -1.5).offsetBy(dx: 0.46, dy: 0.7),
                                  cornerSize: CGSize(width: 2.7, height: 2.7))
            blacks.addRoundedRect(in: key, cornerSize: CGSize(width: 2.1, height: 2.1))
            let top = CGRect(x: key.minX + 1, y: 0, width: max(0, key.width - 2), height: key.height - lip * 1.7)
            tops.addRoundedRect(in: top, cornerSize: CGSize(width: 1.5, height: 1.5))
            glints.addRect(CGRect(x: top.minX + 1, y: top.maxY - 1.1, width: top.width - 2, height: 0.7))
        }
        let blackHeight = piano.key(22).height
        let blackBed = CGRect(x: 0, y: 0, width: width, height: blackHeight)
        g.fill(shadow, with: .color(.black.opacity(0.22)))
        g.fill(blacks, with: .color(Color(white: 0.019)))
        g.wash(tops, in: blackBed, [Color(white: 0.026), Color(white: 0.12),
                                     Color(red: 0.09, green: 0.1, blue: 0.13), Color(white: 0.24)])
        g.stroke(tops, with: .color(.white.opacity(0.15)), lineWidth: 0.64)
        g.fill(glints, with: .color(.white.opacity(0.38)))
        for (p, note) in active where RollLayout.black(p) {
            let key = piano.key(p)
            let color = pigment(note)
            let top = Path(roundedRect: key.insetBy(dx: 0.87, dy: 0.42), cornerRadius: 2)
            g.wash(top, in: key, [color, color.opacity(0.96), color])
            g.stroke(top, with: .color(.white.opacity(0.72)), lineWidth: 0.88)
        }
        let labelY = piano.height - min(piano.height * 0.19, max(10, unit * 0.77))
        for octave in 1...8 {
            let p = 12 * (octave + 1)
            let color = (active[p]?.velocity ?? 0) > (style.paper ? 48:84) ? Color.white : Color(red: 0.10, green: 0.16, blue: 0.26)
            let label = Text("C\(octave)").font(.system(size: min(11, unit * 0.65, piano.height * 0.23), weight: .medium))
                .foregroundColor(color.opacity(octave == 4 ? 0.97 : 0.64))
            g.draw(label, at: CGPoint(x: piano.key(p).midX, y: labelY))
        }
    }

    private func rail(_ g: GraphicsContext, _ active: [Int: RollNote]) {
        let strip = CGRect(x: 0, y: line - 2.2, width: width, height: 2.2)
        let spectrum = [tint(38), tint(53), tint(68), tint(83)]
        g.wash(Path(strip), in: strip, spectrum, across: true)
        guard sparks,!style.paper else { return }
        var light = g
        light.blendMode = .plusLighter
        for (p, note) in active {
            let key = piano.key(p)
            let point = CGPoint(x: key.midX, y: line - 1)
            let power = Double(note.velocity) / 127
            let attack = max(0, 1 - (time - note.start) / 0.22)
            let energy = intensity*(0.32 + power * 0.31 + attack * 0.18)
            let color = tint(p)
            if style != .simple {
                light.light(color.opacity(energy * 0.54), at: point, radius: unit * (2.8 + power), aspect: 0.78)
                light.light(color.opacity(energy), at: point, radius: unit * 2, aspect: 0.19)
            }
            light.light(.white.opacity(energy), at: point, radius: key.width * 0.97, aspect: 0.29)
        }
    }

    /// All secondary motion is a function of the musical clock. Pausing freezes
    /// the frame and seeking to the same note reproduces its wave/particle phase.
    private func ornament(_ g:GraphicsContext,_ notes:[RollNote]) {
        guard [.tide,.ribbon,.neon,.ember,.amber].contains(style) else { return }
        let recent = notes.filter { $0.start <= time && time-$0.end<0.70 && (21...108).contains($0.pitch) }
        if style == .tide || style == .ribbon {
            for i in 0..<3 {
                let n=Double(i)
                var wave=Path()
                let base = line-unit*(0.22+n*0.29)
                for k in 0...96 {
                    let x=width*Double(k)/96
                    var y = base+unit*0.22*sin(17*x/width+n*3.7+time*1.6)
                    for note in recent.suffix(16) {
                        let age=time-note.start
                        let d=(x-piano.key(note.pitch).midX)/unit
                        let w=style == .tide ? 3.2:1.8
                        let fade = 1.0-min(1.0,max(0.0,time-note.end)/0.70)
                        let a = fade*(Double(note.velocity)/127.0)
                        let phase = style == .tide ? cos(abs(d)*1.3-age*6+n*0.6):1
                        y -= unit*1.1*a*phase*exp(-d*d/(w*w))
                    }
                    if k==0 { wave.move(to:CGPoint(x:x,y:y)) }
                    else { wave.addLine(to:CGPoint(x:x,y:y)) }
                }
                let shade=VelocityPalette.color(style,40+i*22,42)
                g.stroke(wave,with:.color(shade.opacity(0.54*intensity)),lineWidth:0.95)
                wave.addLine(to:CGPoint(x:width,y:line))
                wave.addLine(to:CGPoint(x:0,y:line))
                g.fill(wave,with:.color(shade.opacity(0.06*intensity)))
            }
        }
        for note in recent {
            let x=piano.key(note.pitch).midX
            let age=time-note.start, power=Double(note.velocity)/127
            let fade=1-min(1,max(0,time-note.end)/0.70)
            let energy=(0.45+0.55*power)*intensity*fade
            let color=VelocityPalette.color(style,note.pitch,46)
            switch style {
            case .tide,.neon:
                for i in 0..<2 {
                    let t=(age-Double(i)*0.12)/0.62
                    guard t>=0 && t<1 else { continue }
                    let r=unit*(0.25+(1-pow(1-t,2))*(2+2.5*power))
                    let h=r*(style == .tide ? 0.29:1.0)
                    let y=line-(style == .tide ? h*0.7 : 0)
                    let ring = Path(ellipseIn:CGRect(x:x-r,y:y-h,width:2*r,height:2*h))
                    g.stroke(ring,with:.color(color.opacity((1-t)*energy)),lineWidth:1.6)
                }
            case .ribbon:
                for i in 0...2 {
                    let sign=i==1 ? -1.0:1.0
                    let height=unit*min(8,(age+0.03)*11)*(0.5+0.6*power)
                    let drift=sin(Double(note.pitch)+time*2.1+Double(i)*0.74)*unit*2.5
                    var curl=Path()
                    curl.move(to:CGPoint(x:x,y:line))
                    let end=CGPoint(x:x+drift,y:line-height)
                    curl.addCurve(to:end,control1:CGPoint(x:x+sign*unit*3.5,y:line-height*0.28),
                                  control2:CGPoint(x:x-sign*unit*3.0,y:line-height*0.73))
                    let wash=Gradient(colors:[color.opacity(0.86*energy),color.opacity(0)])
                    g.stroke(curl,with:.linearGradient(wash,startPoint:CGPoint(x:x,y:line),endPoint:end),
                             style:StrokeStyle(lineWidth:i==2 ? 4.1:1.25,lineCap:.round))
                }
            case .amber,.ember:
                let radius=unit*(1.2+power)*max(0.3,1-age*1.3)
                g.light(color.opacity(energy*0.5),at:CGPoint(x:x,y:line),radius:radius,aspect:style == .amber ? 2.6:1.4)
                if style == .amber {
                    let y=line-2
                    g.light(.white.opacity(energy),at:CGPoint(x:x,y:y),radius:unit*4,aspect:0.04)
                    g.light(.white.opacity(energy),at:CGPoint(x:x,y:y),radius:unit*2,aspect:0.085)
                }
            default: break
            }
        }
    }

    private func particles(_ g: GraphicsContext, _ note: RollNote) {
        let key = piano.key(note.pitch)
        let color = tint(note.pitch)
        let energy = Double(note.velocity) / 127
        let elapsed = time - note.start
        let count = Int(ceil(intensity*(style == .ember ? 13+energy*18 : 6+energy*8)))
        let seed = Double(note.pitch) * 73.5 + note.start
        for i in 0..<count {
            let a = Double(i) * 17.871 + seed
            let period = 0.4 + 0.28 * abs(sin(a * 2.17))
            let offset = i < 4 ? 0 : (cos(a) + 1) * period / 2
            guard elapsed >= offset else { continue }
            let age = (elapsed - offset).truncatingRemainder(dividingBy: period)
            guard time - age <= note.end else { continue }
            let t = age / period
            let x = key.midX + sin(a * 13.1) * unit * (0.25 + t * 1.48)
            let progress = t * (2 - t)
            let rise = progress * (1.4 + Double(energy) * 3.7) * (0.62 + sin(a) * 0.41)
            let y = line - 2 - unit * CGFloat(rise)
            let point = CGPoint(x: x, y: y)
            let r = (1 + abs(cos(a * 5.3)) * 1.8) * (1 - t * 0.75)
            let shape = CGRect(x: x - r / 2, y: y - r, width: r, height: r * 1.6)
            let alpha = intensity*(1-t)
            switch style {
            case .ink:
                let dot=CGRect(x:x,y:y,width:r,height:r)
                g.fill(Path(ellipseIn:dot),with:.color(pigment(note).opacity(alpha)))
            case .ember:
                let glow=VelocityPalette.rgb(i%3==0 ? 0xFFE8A1:0xFF772B)
                let tail=CGPoint(x:x+sin(a+t*3)*unit*0.65,y:y-rise*unit*0.52)
                var path=Path()
                path.move(to:tail)
                path.addLine(to:CGPoint(x:tail.x-2*sin(a),y:tail.y+r*3.1))
                g.light(color.opacity(alpha*0.62),at:tail,radius:r*3.6)
                g.stroke(path,with:.color(glow.opacity(alpha)),style:StrokeStyle(lineWidth:r*0.76,lineCap:.round))
            case .tide:
                let circle=CGRect(x:x,y:y,width:r*2.2,height:r*2.2)
                g.stroke(Path(ellipseIn:circle),with:.color(.white.opacity(alpha*0.87)),lineWidth:0.75)
            case .neon:
                g.stroke(Path(shape),with:.color(color.opacity(alpha)),lineWidth:0.9)
            default:
                g.light(color.opacity(0.46 * alpha), at: point, radius: r * 3)
                g.fill(Path(ellipseIn: shape), with: .color((i % 3 == 0 ? Color.white : color).opacity(alpha)))
            }
        }
    }
}
