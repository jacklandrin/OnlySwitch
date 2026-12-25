//
//  LocalizedStringKey++.swift
//  QRAssistant
//
//  Created by jack on 2021/10/21.
//

import SwiftUI

public extension Bundle {
    static var appIdentifier: String {
        guard let appIdentifier = Bundle.main.infoDictionary?["AppIdentifierPrefix"] as? String else {
            return ""
        }
        return appIdentifier
    }

    private static var languageUserDefaults: UserDefaults? {
        UserDefaults(suiteName: "\(appIdentifier)OnlySwitch.shared")
    }
    private static let supportLangs = ["en", "zh", "de", "hr", "tr", "pl", "fil", "nl", "it", "ru", "es", "ja", "so", "kr", "fr", "uk", "sk", "pt-BR", "cs"]

    static func localizedBundle() -> Bundle {
        let appLang = languageUserDefaults?.string(forKey: UserDefaults.Key.AppLanguage) ?? "en"
        if let path = Bundle.main.path(forResource: appLang, ofType: "lproj"),
           let localized = Bundle(path: path) {
            return localized
        }
        if let fallbackPath = Bundle.main.path(forResource: "en", ofType: "lproj"),
           let fallback = Bundle(path: fallbackPath) {
            return fallback
        }
        return .main
    }

    /// The English strings whatever the app language is; cached because searching reads many keys.
    static let english: Bundle = Bundle.main.path(forResource: "en", ofType: "lproj")
        .flatMap(Bundle.init(path:)) ?? .main

    static func setLanguage(lang: String) {
        languageUserDefaults?.set(lang, forKey: UserDefaults.Key.AppLanguage)
    }

    static func currentLanguage() -> String {
        guard let lang = languageUserDefaults?.string(forKey: UserDefaults.Key.AppLanguage) else {
            return systemLanguage()
        }
        return lang
    }

    static func systemLanguage() -> String {
        guard let sysLang = Locale.current.language.languageCode?.identifier else { return "en"}
        if supportLangs.contains(sysLang) {
            if sysLang == "zh" {
                return "zh-Hans"
            }
            return sysLang
        }
        return "en"
    }
}

public extension String {
    func localized() -> String {
        return NSLocalizedString(self, tableName: nil, bundle: Bundle.localizedBundle(), value: "", comment: "")
    }

    /// For looking up many keys at once: `localized()` resolves the app language's bundle on every call.
    func localized(in bundle: Bundle) -> String {
        NSLocalizedString(self, tableName: nil, bundle: bundle, value: "", comment: "")
    }

    func localizeWithFormat(arguments: CVarArg...) -> String{
        return String(format: self.localized(), arguments: arguments)
    }
}

func regulayExpression(regularExpress: String, validateString: String) -> [String] {
    do {
        let regex = try NSRegularExpression.init(pattern: regularExpress, options: [])
        let matches = regex.matches(in: validateString, options: [], range: NSRange(location: 0, length: validateString.count))
        var res: [String] = []
        for item in matches {
            let str = (validateString as NSString).substring(with: item.range)
            res.append(str)
        }
        return res
    } catch {
        return []
    }
}
func replace(validateStr: String, regularExpress: String, contentStr: String) -> String {
    do {
        let regrex = try NSRegularExpression.init(pattern: regularExpress, options: [])
        let modified = regrex.stringByReplacingMatches(in: validateStr, options: [], range: NSRange(location: 0, length: validateStr.count), withTemplate: contentStr)
        return modified
    } catch {
        return validateStr
    }
}
