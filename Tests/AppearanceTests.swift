import AppKit
import SwiftUI
@main struct AppearanceTests {
    @MainActor static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let suite="KeyTrace.AppearanceTests."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        precondition(AppAppearance.saved(in:defaults) == .system)
        defaults.set("invalid",forKey:AppAppearance.key)
        precondition(AppAppearance.saved(in:defaults) == .system)
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:540,height:460),styleMask:[.titled],backing:.buffered,defer:false)
        let view=NSHostingView(rootView:AppearancePicker().defaultAppStorage(defaults))
        window.contentView=view
        for mode in [AppAppearance.dark,.light,.dark,.system] {
            mode.choose(in:defaults)
            RunLoop.main.run(until:Date().addingTimeInterval(0.04))
            precondition(AppAppearance.saved(in:UserDefaults(suiteName:suite)!) == mode)
            if mode == .system {
                precondition(app.appearance == nil)
            } else {
                precondition(view.effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == (mode == .light ? .aqua:.darkAqua))
            }
        }
        print("PASS appearance defaults, saved settings, window updates and system inheritance")
    }
}
