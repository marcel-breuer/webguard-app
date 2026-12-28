import XCTest

final class LocalizationTests: XCTestCase {
    private static let languages = ["de", "en", "es", "fr", "it", "pt-BR"]
    private static let placeholder = #"%(?:\d+\$)?(lld|lf|@)"#

    func testEveryStringIsTranslatedWithMatchingPlaceholders() throws {
        let strings = try catalogStrings()
        XCTAssertFalse(strings.isEmpty)

        for (key, entry) in strings {
            let localizations = entry["localizations"] as? [String: [String: Any]] ?? [:]
            XCTAssertEqual(localizations.keys.sorted(), Self.languages, "Languages of \"\(key)\"")

            for (language, localization) in localizations {
                let texts = translatedTexts(in: localization)
                XCTAssertFalse(texts.isEmpty, "\(language): \"\(key)\" has no text or misses a plural form")
                for text in texts {
                    XCTAssertFalse(text.trimmingCharacters(in: .whitespaces).isEmpty, "\(language): \"\(key)\" is empty")
                    XCTAssertEqual(placeholders(in: text), placeholders(in: key), "\(language): placeholders of \"\(key)\"")
                }
            }
        }
    }

    /// Compares the catalog with the `.stringsdata` files the compiler writes next to the build products.
    func testCatalogMatchesStringsUsedInSources() throws {
        // The shared scheme passes the build's intermediates directory; the simulator shares the host's file system.
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["WEBGUARD_INTERMEDIATES"])
        let intermediates = URL(fileURLWithPath: path, isDirectory: true)
        let files = FileManager.default.enumerator(at: intermediates, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "stringsdata" } ?? []

        var usedKeys: Set<String> = []
        for file in files {
            let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
            let tables = json?["tables"] as? [String: [[String: Any]]] ?? [:]
            usedKeys.formUnion((tables["Localizable"] ?? []).compactMap { $0["key"] as? String })
        }
        // Keys such as "%lld" contain nothing to translate.
        usedKeys = usedKeys.filter { key in
            key.replacingOccurrences(of: Self.placeholder, with: "", options: .regularExpression)
                .contains(where: \.isLetter)
        }
        XCTAssertFalse(usedKeys.isEmpty, "No .stringsdata files in \(intermediates.path)")

        let catalogKeys = Set(try catalogStrings().keys)
        XCTAssertEqual(usedKeys.subtracting(catalogKeys).sorted(), [], "Used in code but not in the catalog")
        XCTAssertEqual(catalogKeys.subtracting(usedKeys).sorted(), [], "In the catalog but unused")
    }

    func testAppAndWidgetShipEveryLanguage() throws {
        let plugIns = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let widget = try XCTUnwrap(Bundle(url: plugIns.appendingPathComponent("WebGuardWidget.appex")))

        for bundle in [Bundle.main, widget] {
            for (language, expected) in [("de", "Einstellungen"), ("en", "Settings"), ("fr", "Paramètres"), ("es", "Ajustes"), ("it", "Impostazioni"), ("pt-BR", "Ajustes")] {
                let path = try XCTUnwrap(bundle.path(forResource: language, ofType: "lproj"))
                let localized = try XCTUnwrap(Bundle(path: path))
                XCTAssertEqual(localized.localizedString(forKey: "Einstellungen", value: nil, table: nil), expected)
            }
        }
    }

    private func catalogStrings() throws -> [String: [String: Any]] {
        let catalog = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("WebGuard/Localizable.xcstrings")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: catalog)) as? [String: Any]
        return try XCTUnwrap(json?["strings"] as? [String: [String: Any]])
    }

    private func translatedTexts(in localization: [String: Any]) -> [String] {
        func text(_ entry: [String: Any]?) -> String? {
            (entry?["stringUnit"] as? [String: Any])?["value"] as? String
        }
        if let single = text(localization) { return [single] }

        let plural = (localization["variations"] as? [String: Any])?["plural"] as? [String: [String: Any]]
        guard let one = text(plural?["one"]), let other = text(plural?["other"]) else { return [] }
        return [one, other]
    }

    private func placeholders(in text: String) -> [String] {
        let expression = try? NSRegularExpression(pattern: Self.placeholder)
        let matches = expression?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
        return matches.compactMap { Range($0.range(at: 1), in: text).map { String(text[$0]) } }.sorted()
    }
}
