import AppKit
import SwiftUI
@main struct Preview {
    @MainActor static func main() throws {
        UIStrings.english=CommandLine.arguments.contains("--en")
        let dark=CommandLine.arguments.contains("--dark")
        let folder="Preview/"+(dark ? "dark/":"")+(UIStrings.english ? "en/":"")
        try FileManager.default.createDirectory(atPath:folder,withIntermediateDirectories:true)
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        (dark ? AppAppearance.dark:AppAppearance.light).apply()
        let base=FileManager.default.temporaryDirectory.appendingPathComponent("KeyTracePreview-"+UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:base) }
        let session=Session(directory:base.appendingPathComponent(tr("我的练习","My Practice")),isolated:true)
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:1170,height:1060),styleMask:[.borderless],backing:.buffered,defer:false)
        let view=NSHostingView(rootView:LocalizedRoot(s:session))
        view.sizingOptions=[]
        window.contentView=view
        window.setFrameOrigin(NSPoint(x:-4000,y:0))
        window.orderFrontRegardless()
        func capture(_ name:String,_ w:Int,_ h:Int) throws {
            window.setContentSize(NSSize(width:w,height:h))
            RunLoop.main.run(until:Date().addingTimeInterval(0.42))
            view.layoutSubtreeIfNeeded()
            view.displayIfNeeded()
            let rect=view.bounds
            let rep=view.bitmapImageRepForCachingDisplay(in:rect)!
            view.cacheDisplay(in:rect,to:rep)
            let image=rep.representation(using:.png,properties:[:])!
            try image.write(to:URL(fileURLWithPath:folder+name+".png"))
            print(name,rect,image.count)
        }
        if CommandLine.arguments.contains("--sizes") {
            let sample=base.appendingPathComponent(tr("古典曲目示例","Classical piano collection"))
            try FileManager.default.copyItem(at:URL(fileURLWithPath:"Examples/Classical"),to:sample)
            try session.openArchive(sample)
            if let latest=session.days.keys.max() { session.today=latest }
            for (w,h) in [(540,460),(640,790),(750,560),(785,800),(935,580),(1170,860),(1800,1140)] {
                session.goLive()
                session.page = .overview
                try capture("Overview-\(w)",w,h)
                if w==540 || w==750 || w==785 || w==1170 {
                    try capture("Full-\(w)",w,w<785 ? 1600:1150)
                }
                session.page = .library
                try capture("Library-\(w)",w,h)
                session.goLive()
                try capture("Live-\(w)",w,h)
                if let take=session.takes.first {
                    session.open(take)
                    session.transport.seek(18.68)
                    try capture("Playback-\(w)",w,h)
                }
            }
            session.shutdown()
            window.orderOut(nil)
            return
        }
        try capture("Empty",1060,788)
        session.showDemo=true
        try capture("Overview",1170,1060)
        try capture("Small",935,580)
        session.heatMode=1
        try capture("Velocity",1170,1060)
        session.open(Example.take)
        session.transport.seek(6.32)
        try capture("Studio",1170,790)
        try capture("Compact",935,580)
        session.goLive()
        try capture("Live",935,580)
        session.setTempo(TempoConfig(subdivision:2,reference:126))
        let origin=Timebase.now-9.78
        for var event in Example.events where event.time<=9.78 {
            event.time += origin
            session.receive(event,physical:false)
        }
        try capture("Performing",1170,790)
        session.startRecording()
        for var event in Example.events {
            event.time += session.recordStart
            session.receive(event,physical:false)
        }
        session.stopRecording()
        if let take=session.review { session.rename(take,title:tr("浮光 · 模拟录音","Glimmer · Sample")) }
        session.page = .library
        try capture("Library",1060,680)
        let panel=EffectPanel(style:.constant(0),strength:.constant(0.8))
        let fx=ImageRenderer(content:panel.environment(\.colorScheme,dark ? .dark:.light))
        fx.scale=2
        if let cg=fx.cgImage {
            let image=NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])!
            try image.write(to:URL(fileURLWithPath:folder+"Effects.png"))
        } else { preconditionFailure("Missing effects") }
        session.shutdown()
        window.orderOut(nil)
    }
}
