import SwiftUI
@main struct Icon {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let dir = URL(fileURLWithPath:CommandLine.arguments[1])
        for side in [16,32,128,256,512] {
            for scale in [1,2] {
                let size = CGFloat(side)
                let view = Mark().frame(width:size*0.80,height:size*0.80)
                    .shadow(color:.black.opacity(0.22),radius:size*0.029,y:size*0.021).frame(width:size,height:size)
                let r = ImageRenderer(content:view)
                r.scale=CGFloat(scale)
                guard let image=r.cgImage else { fatalError("Icon rendering failed") }
                let png=NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!
                try png.write(to:dir.appendingPathComponent("icon_\(side)x\(side)\(scale==1 ? "" : "@2x").png"))
            }
        }
    }
}
