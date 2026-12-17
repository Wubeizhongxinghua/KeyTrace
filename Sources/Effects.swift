import SwiftUI

struct VelocityKey:View {
    let style:RollStyle
    var body:some View {
        HStack(spacing:2) {
            ForEach([1,22,43,64,85,106,127],id:\.self) { velocity in
                RoundedRectangle(cornerRadius:1.6)
                    .fill(VelocityPalette.color(style,60,velocity))
                    .overlay(RoundedRectangle(cornerRadius:1.6).strokeBorder(Color.black.opacity(0.11),lineWidth:0.65))
                    .help(tr("力度 \(velocity)", "Velocity \(velocity)"))
            }
        }.accessibilityElement(children:.ignore).accessibilityLabel(tr("力度从 1 至 127，颜色由浅到深", "Velocity from 1 to 127, shown from light to dark"))
    }
}

/// A small, stable passage in all eight thumbnails makes the note shapes comparable.
struct EffectSwatch:View {
    let style:RollStyle
    static let passage:[RollNote] = {
        let pitches=[48,55,60,64,67,71,74,77]
        return (0..<16).map { i in
            let start = Double([0,4,0,5,1,6,0,4][i%8])*0.12-0.21+Double(i/8)*1.11
            let duration = [0.90,0.45,0.59,0.42,0.7,0.51,0.88,0.56][i%8]
            return RollNote(pitch:pitches[i%8],velocity:22+i*31%100,start:start,end:start+duration)
        }
    }()
    var body:some View {
        Canvas(opaque:true) { g,size in
            let w = size.width*2.44
            let piano=RollLayout(size:CGSize(width:w,height:size.height))
            g.translateBy(x:size.width/2-piano.key(62).midX,y:0)
            RollFrame(piano:piano,time:0,span:1.85,live:false,style:style,intensity:1).draw(g,Self.passage)
        }.clipped().accessibilityHidden(true)
    }
}

struct EffectPanel:View {
    @Binding var style:Int
    @Binding var strength:Double
    var compact = false
    private var tileWidth:CGFloat { compact ? 98:119 }
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var current:RollStyle { RollStyle(style) }

    var body:some View {
        VStack(alignment:.leading,spacing:compact ? 8:13) {
            HStack(spacing:7) {
                PanelTitle(tr("钢琴特效", "Piano Effects"))
                Spacer()
                Text(tr("轻  1", "Soft  1")).captionInk()
                VelocityKey(style:current).frame(width:101,height:10)
                Text(tr("127  重", "127  Loud")).captionInk()
            }
            Grid(horizontalSpacing:9,verticalSpacing:9) {
                ForEach(0..<2,id:\.self) { row in
                    GridRow {
                        ForEach(0..<4,id:\.self) { col in
                            tile(RollStyle(row*4+col))
                        }
                    }
                }
            }
            HStack(spacing:11) {
                Text(tr("动效强度", "Effect intensity")).font(.system(size:12,weight:.medium))
                Slider(value:$strength,in:0...1,step:0.05).accessibilityLabel(tr("动效强度", "Effect intensity"))
                Text("\(Int((strength*100).rounded()))%").digits(12).frame(width:38,alignment:.trailing)
                Button(tr("还原", "Reset")) { strength=0.8 }.buttonStyle(.plain).foregroundStyle(Ink.teal)
            }.disabled(current == .simple || reduce)
            Text(reduce ? tr("系统已启用减少动态效果，附加动效已关闭。", "Reduce Motion is on in System Settings. Extra effects are off.") :
                    current == .simple ? tr("极简仅保留音条与按键。所有风格都按原始力度着色。", "Minimal shows only bars and keys. All styles use the original MIDI velocity for color.") :
                    tr("轻弹色浅，重弹色深。动效强度只调节光晕、粒子和轨迹。", "Louder notes appear darker. Intensity controls the glow, particles and trails.")).captionInk(12).fixedSize(horizontal:false,vertical:true)
        }.padding(compact ? 12:18).frame(width:compact ? 448:548).foregroundStyle(Ink.title).tint(Ink.teal).background(Ink.paper)
            .preferredColorScheme(.light)
    }
    private func tile(_ item:RollStyle)->some View {
        let selected=current == item
        return Button { style=item.rawValue } label:{
            VStack(spacing:0) {
                EffectSwatch(style:item).frame(width:tileWidth,height:compact ? 51:71)
                HStack {
                    Text(item.name).font(.system(size:12,weight:.semibold))
                    Spacer()
                    if selected { Image(systemName:"checkmark.circle.fill").font(.system(size:13)).foregroundStyle(Ink.teal) }
                }.padding(.horizontal,compact ? 6:9).frame(height:compact ? 24:27)
            }.frame(width:tileWidth).background(selected ? Ink.mint:.white)
                .clipShape(RoundedRectangle(cornerRadius:9))
                .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(selected ? Ink.teal:Ink.line,lineWidth:selected ? 1.8:0.8))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[]).help(item.detail)
    }
}
