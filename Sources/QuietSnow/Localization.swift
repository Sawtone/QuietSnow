import Foundation

enum AppLanguage: Equatable, Sendable {
    case zh
    case en

    static func detect(preferredLanguages: [String] = Locale.preferredLanguages) -> AppLanguage {
        guard let first = preferredLanguages.first?.lowercased() else { return .en }
        return first.hasPrefix("zh") ? .zh : .en
    }
}

enum L10n {
    static var current: AppLanguage { AppLanguage.detect() }

    private static func pick(_ zh: String, _ en: String, lang: AppLanguage = current) -> String {
        lang == .zh ? zh : en
    }

    static var appName: String { pick("微雪", "QuietSnow") }
    static var statusSnowing: String { pick("静谧落雪中", "Snowing quietly") }
    static var statusPaused: String { pick("已暂停落雪", "Snowfall paused") }
    static var statusLowPower: String { pick("低电量休眠中", "Low Power sleep") }
    static var statusIconActive: String { pick("微雪", "QuietSnow") }
    static var statusIconPaused: String { pick("微雪已暂停", "QuietSnow Paused") }

    static var densityTrace: String { pick("极微", "Trace") }
    static var densityFine: String { pick("微", "Fine") }
    static var densityLight: String { pick("轻", "Light") }
    static var opacityLabel: String { pick("雪意浓度", "Opacity") }
    static var companionHeader: String { pick("清雪小宠", "Companion") }
    static var importTile: String { pick("导入", "Import") }

    static var footerFolder: String { pick("目录", "Folder") }
    static var footerGallery: String { pick("图库", "Gallery") }
    static var footerLogin: String { pick("自启", "Login") }
    static var footerLoginPending: String { pick("待批准", "Pending") }
    static var footerLoginFailed: String { pick("未生效", "Failed") }
    static var footerQuit: String { pick("退出", "Quit") }

    static var updateChecking: String { pick("检查中…", "Checking…") }
    static var updateUpToDate: String { pick("已是最新", "Up to date") }

    static var importPanelTitle: String {
        pick("导入 DIY 或 Codex / Petdex 桌宠包", "Import DIY or Codex / Petdex Pet Pack")
    }
    static var importPanelMessage: String {
        pick("请选择包含 pet.json 和精灵图的文件夹，或 .zip / .snowpet 压缩包",
             "Choose a folder containing pet.json and sprites, or a .zip / .snowpet archive")
    }
    static var importErrorTitle: String {
        pick("导入宠物包失败", "Failed to Import Pet Pack")
    }

    static func petShortName(id: String, displayName: String, lang: AppLanguage = current) -> String {
        if lang == .en {
            switch id {
            case "whale-chan": return "Whale"
            case "oneko": return "Oneko"
            case "ferris": return "Ferris"
            case "capybara": return "Capybara"
            default: break
            }
        }
        if let dot = displayName.firstIndex(of: "·") {
            return String(displayName[..<dot]).trimmingCharacters(in: .whitespaces)
        }
        let limit = lang == .zh ? 5 : 8
        return displayName.count > limit ? String(displayName.prefix(limit)) : displayName
    }
}
