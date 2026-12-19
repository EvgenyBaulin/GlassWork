import GlassWorkCore
import SwiftUI

enum UpdatesText {
    static func queued(_ position: Int) -> String { loc("In queue · \(position)") }
    static func progress(_ current: Int, total: Int) -> String { loc("Updating \(current) of \(total)…") }
    static func terminal(_ count: Int) -> String { loc("Update in Terminal (\(count))") }
    static func manual(_ count: Int) -> String { loc("\(count) need to be opened manually") }

    static func checked(_ date: Date?, now: Date) -> String {
        guard let date else { return loc("Not checked yet") }
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<60: return loc("Checked just now")
        case ..<3600: return loc("Checked \(Int(seconds / 60)) min ago")
        case ..<86400: return loc("Checked \(Int(seconds / 3600)) h ago")
        default: return loc("Checked \(Int(seconds / 86400)) d ago")
        }
    }
}

extension UpdateGroup {
    var title: String {
        switch self {
        case .macOS: loc("macOS")
        case .appStore: loc("App Store")
        case .homebrew: loc("Homebrew")
        case .apps: loc("Apps (Sparkle)")
        case .developer: loc("Developer tools")
        case .tools: loc("AI tools")
        }
    }
}

extension UpdateSourceID {
    var title: String {
        switch self {
        case .macOS: loc("macOS")
        case .appStore: loc("App Store")
        case .homebrew: loc("Homebrew")
        case .sparkle: loc("Apps (Sparkle)")
        case .npm: loc("npm")
        case .pipx: loc("pipx")
        case .rustup: loc("Rustup")
        case .gems: loc("RubyGems")
        case .codingTools: loc("AI tools")
        }
    }

    var symbol: String {
        switch self {
        case .macOS: "desktopcomputer"
        case .appStore: "bag"
        case .homebrew: "shippingbox"
        case .sparkle: "app"
        case .codingTools: "sparkles"
        default: "terminal"
        }
    }
}

extension ItemContent {
    static func updates(
        count: Int,
        checked: Date?,
        now: Date = Date(),
        options: [String: String] = [:]
    ) -> ItemContent {
        var item = ItemContent(figure: count > 0 ? "\(count)" : "", template: count > 0 ? "888" : "")
        item.glyph = .symbol
        item.note = UpdatesText.checked(checked, now: now)
        item.detail = item.note
        item.isHidden = count == 0 && options.flag(ModuleOption.hideWhenIdle, default: false)
        return item
    }
}
