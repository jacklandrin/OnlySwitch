import Extensions
import Foundation
import Testing
@testable import AppFeature

struct SettingsSearchTests {
    // MARK: - Query

    @Test("An empty or whitespace-only query keeps every page in order", arguments: ["", " ", " \n\t "])
    func blankQueryReturnsEveryPage(query: String) {
        let results = search(SettingsItem.allCases, query)

        #expect(results.map(\.item) == SettingsItem.allCases)
        #expect(results.allSatisfy { $0.matchedKeys.isEmpty })
    }

    @Test("A query without a match returns nothing")
    func unmatchedQueryReturnsNothing() {
        #expect(search(SettingsItem.allCases, "not-a-setting").isEmpty)
    }

    @Test("A title matches in the current language and in English", arguments: ["番茄", "pomodoro", "  Pomodoro\n"])
    func titleMatchesInBothLanguages(query: String) {
        let results = search(
            [.General, .PomodoroTimer, .Radio],
            query,
            language: "zh-Hans",
            localize: { $0 == "Pomodoro Timer" ? "番茄钟" : "文本" }
        )

        #expect(results.map(\.item) == [.PomodoroTimer])
    }

    @Test("A displayed title that differs from the page identifier is searchable", arguments: [
        (item: SettingsItem.Customize, query: "Built-In"),
        (item: SettingsItem.Customize, query: "Customize"),
        (item: SettingsItem.DimScreen, query: "Display"),
        (item: SettingsItem.Screenshots, query: "Record")
    ])
    func displayedTitleAndIdentifierMatch(example: (item: SettingsItem, query: String)) {
        #expect(search([.AirPods, example.item], example.query).map(\.item) == [example.item])
    }

    @Test("A setting name returns its page with only the matching keys", arguments: ["强度", "strength"])
    func keywordMatchReturnsMatchedKeys(query: String) {
        let translations = ["Strength": "强度", "Night Shift Strength": "夜览强度"]
        let results = search(
            [.Radio, .NightShift],
            query,
            language: "zh-Hans",
            localize: { translations[$0] ?? "文本" }
        )

        #expect(results == [
            SettingsSearchResult(item: .NightShift, matchedKeys: ["Strength", "Night Shift Strength"])
        ])
    }

    @Test("Identifier-like keys are found by their real English value, not by the identifier", arguments: [
        (item: SettingsItem.ScreenGuide, query: "Change Switches", key: "Screen Guide Switch Control"),
        (item: SettingsItem.Radio, query: "Genre", key: "Radio Tag"),
        (item: SettingsItem.XcodeCleaner, query: "Swift Package Manager", key: "Xcode Cleaner SPM Caches"),
        (item: SettingsItem.Schedules, query: "Notify When Run", key: "Schedule Notification")
    ])
    func internalKeysMatchTheirEnglishValue(example: (item: SettingsItem, query: String, key: String)) throws {
        let catalog = try localizationCatalog()
        let german: SettingsSearch.Localize = { localizedText(for: $0, language: "de", in: catalog) }
        let english: SettingsSearch.Localize = { localizedText(for: $0, language: "en", in: catalog) }

        let byValue = search(
            [example.item], example.query, language: "de", localize: german, localizeEnglish: english
        )
        let byIdentifier = search(
            [example.item], example.key, language: "de", localize: german, localizeEnglish: english
        )

        #expect(byValue == [SettingsSearchResult(item: example.item, matchedKeys: [example.key])])
        #expect(byIdentifier.contains { $0.matchedKeys.contains(example.key) } == false)
    }

    @Test("Matching ignores case, diacritics and character width", arguments: [
        (text: "Réglages Été", query: "reglages ETE"),
        (text: "Ｍｕｔｅ", query: "mute"),
        (text: "mute", query: "ＭＵＴＥ")
    ])
    func matchingFoldsText(example: (text: String, query: String)) {
        let results = search(
            [.AirPods, .About],
            example.query,
            language: "fr",
            localize: { $0 == "About" ? example.text : "-" }
        )

        #expect(results.map(\.item) == [.About])
    }

    @Test("English texts use English casing rules when the app is in Turkish")
    func englishTextUsesEnglishCasing() {
        let results = search(
            [.Radio, .SystemMonitor],
            "indicators",
            language: "tr",
            localize: { _ in "-" },
            localizeEnglish: { $0 == "Menu Bar Indicators" ? "MENU BAR INDICATORS" : "-" }
        )

        #expect(results == [SettingsSearchResult(item: .SystemMonitor, matchedKeys: ["Menu Bar Indicators"])])
        #expect("INDICATORS".containsSearchTerm("indicators", locale: Locale(identifier: "tr")) == false)
    }

    @Test("Every term has to appear in the same text, in any order")
    func termsMatchWithinOneText() {
        #expect(search([.KeyLight], "light   keyboard adjust") == [
            SettingsSearchResult(item: .KeyLight, matchedKeys: ["Adjust keyboard brightness in low light"])
        ])
        // Both words exist on the page, but in different settings.
        #expect(search([.NightShift], "strength daily").isEmpty)
        // One word is in the title and the other in a setting.
        #expect(search([.PomodoroTimer], "pomodoro alerts").isEmpty)
    }

    // MARK: - Ranking

    @Test("Title matches come first and both groups keep the sidebar order")
    func titleMatchesComeFirst() {
        let items: [SettingsItem] = [.Tabs, .Schedules, .KeepAwake, .NightShift]

        #expect(search(items, "schedule").map(\.item) == [.Schedules, .Tabs, .KeepAwake, .NightShift])
        #expect(search(items.reversed(), "schedule").map(\.item) == [.Schedules, .NightShift, .KeepAwake, .Tabs])
        #expect(search([.Screenshots, .DimScreen, .ScreenGuide], "screen").map(\.item)
            == [.Screenshots, .DimScreen, .ScreenGuide])
    }

    @Test("A title match still reports the settings that match")
    func titleMatchKeepsMatchedKeys() {
        #expect(search([.HideMenubarIcons], "icons") == [
            SettingsSearchResult(
                item: .HideMenubarIcons,
                matchedKeys: [
                    "Show hidden icons in a second row", "Use original menu bar icons",
                    "Automatically hide icons after:"
                ]
            )
        ])
        #expect(search([.PomodoroTimer], "pomodoro") == [
            SettingsSearchResult(item: .PomodoroTimer, matchedKeys: [])
        ])
    }

    @Test("Menu Bar Spacing leads to the menu bar page and to the tab list")
    func menuBarSpacingIsFound() {
        #expect(search([.Radio, .HideMenubarIcons, .Tabs], "menu bar spacing") == [
            SettingsSearchResult(item: .HideMenubarIcons, matchedKeys: ["Menu Bar Spacing"]),
            SettingsSearchResult(item: .Tabs, matchedKeys: ["Menu Bar Spacing"])
        ])
    }

    @Test("Home Assistant leads to its page before the tab list")
    func homeAssistantIsFound() {
        #expect(search([.Radio, .Tabs, .HomeAssistant], "home assistant") == [
            SettingsSearchResult(item: .HomeAssistant, matchedKeys: ["Home Assistant Address"]),
            SettingsSearchResult(item: .Tabs, matchedKeys: ["Home Assistant"])
        ])
    }

    @Test("The settings of the Home Assistant page are found", arguments: [
        (query: "token", key: "Access Token"),
        (query: "hidden entities", key: "Show hidden and diagnostic entities"),
        (query: "remove server", key: "Remove Server")
    ])
    func homeAssistantSettingsAreFound(example: (query: String, key: String)) {
        #expect(search([.Radio, .HomeAssistant], example.query) == [
            SettingsSearchResult(item: .HomeAssistant, matchedKeys: [example.key])
        ])
    }

    // MARK: - Displayed names

    @Test("Settings that read the same are listed once, whatever their trailing colon")
    func matchedKeysAreUniqueByDisplayText() {
        let translations = ["Volume": "Audio", "Stop After:": "Audio :"]
        let results = search([.BackNoises], "audio", localize: { translations[$0] ?? "-" })

        #expect(results == [SettingsSearchResult(item: .BackNoises, matchedKeys: ["Volume"])])
    }

    @Test("Displayed setting names lose trailing colons only", arguments: [
        (text: "Language:", expected: "Language"),
        (text: "语言：", expected: "语言"),
        (text: "Langue : ", expected: "Langue"),
        (text: "Ratio 1:2", expected: "Ratio 1:2"),
        (text: "Volume", expected: "Volume"),
        (text: ":", expected: "")
    ])
    func displayTextStripsTrailingColons(example: (text: String, expected: String)) {
        #expect(SettingsSearch.displayText(for: "key", localize: { _ in example.text }) == example.expected)
    }

    // MARK: - Hidden pages

    @Test("Pages hidden without model support never surface", arguments: [
        "Model Providers", "Ollama", "Screen Guide", "Screen Guide Microphone"
    ])
    func hiddenPagesDoNotSurface(query: String) {
        let hidden: Set<SettingsItem> = [.ModelProviders, .ScreenGuide]
        let available = SettingsItem.available(supportsModels: false)

        #expect(hidden.isDisjoint(with: search(available, query).map(\.item)))
        #expect(hidden.isDisjoint(with: search(SettingsItem.allCases, query).map(\.item)) == false)
    }

    // MARK: - Keywords and translations

    @Test("A page lists each keyword once", arguments: SettingsItem.allCases)
    func keywordsAreUnique(item: SettingsItem) {
        let repeated = Dictionary(grouping: item.searchKeywordKeys, by: \.self).filter { $1.count > 1 }.keys

        #expect(repeated.isEmpty, "\(item.rawValue) repeats \(repeated.sorted())")
    }

    @Test("Every title and keyword is in the string catalog, except names shown untranslated")
    func keywordsExistInCatalog() throws {
        let literals: Set<String> = [
            "Ollama", "Open AI", "Gemini", "Apple Music", "FKey", "Spotify", "API Host:", "Privacy Policy"
        ]
        let catalog = try localizationCatalog()
        let keys = Set(SettingsItem.allCases.flatMap { [$0.titleLocalizationKey] + $0.searchKeywordKeys })
        let missing = keys.subtracting(catalog.keys).subtracting(literals)

        #expect(missing.isEmpty, "Not in Localizable.xcstrings: \(missing.sorted())")
    }

    @Test("The search field's texts are translated into every language", arguments: [
        "Search Settings", "No Settings Found"
    ])
    func searchTextsAreTranslated(key: String) throws {
        let supportedLanguages: Set<String> = [
            "cs", "de", "en", "es", "fil", "fr", "hr", "it", "ja", "ko",
            "nl", "pl", "pt-BR", "ru", "sk", "so", "tr", "uk", "zh-Hans", "zh-Hant"
        ]
        let entry = try #require(try localizationCatalog()[key] as? [String: Any])
        let localizations = try #require(entry["localizations"] as? [String: Any])

        #expect(Set(localizations.keys) == supportedLanguages)
        for language in supportedLanguages.sorted() {
            let unit = (localizations[language] as? [String: Any])?["stringUnit"] as? [String: Any]
            let value = try #require(unit?["value"] as? String, "No \(language) value")
            #expect(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false, "Empty in \(language)")
            #expect(unit?["state"] as? String == "translated", "Not translated in \(language)")
            #expect((value == key) == (language == "en"), "Unexpected \(language) value: \(value)")
        }
    }
}

/// The view model localizes through `Bundle.main`, which has no strings here, so texts equal their keys.
@MainActor
struct SettingsSearchViewModelTests {
    @Test("Typing a query neither changes the page nor marks new pages as seen")
    func searchingHasNoSideEffects() {
        withUnseenPages {
            let viewModel = SettingsVM()

            for query in ["d", "desktop", "desktop pet"] {
                viewModel.searchQuery = query
                #expect(viewModel.searchResults.contains { $0.item == .DesktopPet })
            }

            #expect(viewModel.selection == .General)
            #expect(viewModel.seenNewItems.isEmpty)
            #expect(viewModel.showsNewBadge(.DesktopPet))
            #expect(UserDefaults.standard.object(forKey: UserDefaults.Key.seenNewSettingsItems) == nil)
        }
    }

    @Test("While searching, the sidebar can't clear the open page")
    func nilSidebarSelectionIsIgnoredDuringSearch() {
        withUnseenPages {
            let viewModel = SettingsVM()
            viewModel.selection = .Radio
            viewModel.searchQuery = "tailscale"

            viewModel.sidebarSelection = nil
            #expect(viewModel.selection == .Radio)
            #expect(viewModel.searchQuery == "tailscale")

            viewModel.sidebarSelection = .Tailscale
            #expect(viewModel.selection == .Tailscale)
            #expect(viewModel.searchQuery == "tailscale")

            viewModel.searchQuery = " "
            viewModel.sidebarSelection = nil
            #expect(viewModel.selection == nil)
        }
    }

    @Test("Opening a page outside the results from elsewhere clears the query")
    func externalSelectionOutsideResultsClearsQuery() {
        withUnseenPages {
            let viewModel = SettingsVM()
            viewModel.searchQuery = "tailscale"

            viewModel.selection = .Tailscale
            #expect(viewModel.searchQuery == "tailscale")

            viewModel.selection = .Radio
            #expect(viewModel.selection == .Radio)
            #expect(viewModel.searchQuery.isEmpty)
            #expect(viewModel.searchResults.map(\.item) == viewModel.settingItems)
        }
    }

    @Test("Return opens the first result, keeps the query and marks the page as seen")
    func openingTheFirstResult() {
        withUnseenPages {
            let viewModel = SettingsVM()
            viewModel.searchQuery = "desktop pet"
            #expect(viewModel.searchResults.first?.item == .DesktopPet)

            viewModel.openFirstSearchResult()

            #expect(viewModel.selection == .DesktopPet)
            #expect(viewModel.searchQuery == "desktop pet")
            #expect(viewModel.seenNewItems == [.DesktopPet])
        }
    }

    @Test("Return does nothing without a query or a result", arguments: ["", "  ", "not-a-setting"])
    func openingWithoutResultsKeepsThePage(query: String) {
        withUnseenPages {
            let viewModel = SettingsVM()
            viewModel.selection = .Radio
            viewModel.searchQuery = query

            viewModel.openFirstSearchResult()

            #expect(viewModel.selection == .Radio)
            #expect(viewModel.searchQuery == query)
        }
    }

    /// `SettingsVM` stores seen pages in the standard defaults. The body is synchronous on the main actor, so
    /// no other test's view model can interleave before the stored value is put back.
    private func withUnseenPages(_ body: () -> Void) {
        let defaults = UserDefaults.standard
        let key = UserDefaults.Key.seenNewSettingsItems
        let stored = defaults.object(forKey: key)
        defaults.removeObject(forKey: key)
        defer {
            if let stored {
                defaults.set(stored, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
        body()
    }
}

private func search(
    _ items: [SettingsItem],
    _ query: String,
    language: String = "en",
    localize: SettingsSearch.Localize = { $0 },
    localizeEnglish: SettingsSearch.Localize = { $0 }
) -> [SettingsSearchResult] {
    SettingsSearch.results(
        items: items,
        query: query,
        locale: Locale(identifier: language),
        localize: localize,
        localizeEnglish: localizeEnglish
    )
}

private func localizationCatalog() throws -> [String: Any] {
    let catalogURL = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "Localization/Localizable.xcstrings")
    let root = try #require(
        JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL)) as? [String: Any]
    )
    return try #require(root["strings"] as? [String: Any])
}

/// Like `NSLocalizedString`, a missing translation reads as its key.
private func localizedText(for key: String, language: String, in catalog: [String: Any]) -> String {
    let entry = catalog[key] as? [String: Any]
    let localizations = entry?["localizations"] as? [String: Any]
    let unit = (localizations?[language] as? [String: Any])?["stringUnit"] as? [String: Any]
    return unit?["value"] as? String ?? key
}
