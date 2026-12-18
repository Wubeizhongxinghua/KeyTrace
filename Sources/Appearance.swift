import AppKit
import SwiftUI

enum AppAppearance: String, CaseIterable {
    case system, light, dark
    static let key="KeyTrace.appearance"
    static let didChange=Notification.Name("KeyTrace.appearanceChanged")

    var label:String {
        switch self {
        case .system: return tr("跟随系统","System")
        case .light: return tr("白天","Light")
        case .dark: return tr("黑夜","Dark")
        }
    }
    var symbol:String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }
    static func saved(in defaults:UserDefaults = .standard) -> Self {
        Self(rawValue:defaults.string(forKey:key) ?? "") ?? .system
    }
    @MainActor func apply() {
        // A nil override lets AppKit propagate subsequent system changes to all windows.
        switch self {
        case .system: NSApp.appearance=nil
        case .light: NSApp.appearance=NSAppearance(named:.aqua)
        case .dark: NSApp.appearance=NSAppearance(named:.darkAqua)
        }
    }
    @MainActor func choose(in defaults:UserDefaults = .standard) {
        defaults.set(rawValue,forKey:Self.key)
        apply()
        NotificationCenter.default.post(name:Self.didChange,object:nil)
    }
}

struct AppearancePicker:View {
    @AppStorage(AppAppearance.key) private var mode=AppAppearance.system
    var body:some View {
        HStack(spacing:13) {
            PanelTitle(tr("外观","Appearance"))
            Picker(tr("外观","Appearance"),selection:Binding(get:{mode},set:{ $0.choose() })) {
                ForEach(AppAppearance.allCases,id:\.self) { value in
                    Text(value.label).tag(value)
                }
            }.pickerStyle(.segmented).labelsHidden()
        }
    }
}
