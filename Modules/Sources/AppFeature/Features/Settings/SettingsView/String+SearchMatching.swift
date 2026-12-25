//
//  String+SearchMatching.swift
//  OnlySwitch
//

import Foundation

extension String {
    /// The comparison shared by the Settings searches: case-, diacritic- and width-insensitive containment.
    func containsSearchTerm(_ term: String, locale: Locale) -> Bool {
        range(
            of: term,
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: locale
        ) != nil
    }
}
