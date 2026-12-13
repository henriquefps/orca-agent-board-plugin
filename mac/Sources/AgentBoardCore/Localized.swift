import Foundation

/// How Core's user-facing strings are localized. The Mac app keeps the default: its bundle's `Localizable.strings`
/// (English keys, pt-BR translation). Another app sets its own `lookup` at launch, before the first string is built.
public enum Localization {
    /// An English key in, its translated format out (the key itself when there is no translation).
    nonisolated(unsafe) public static var lookup: (String) -> String = { key in
        NSLocalizedString(key, tableName: nil, bundle: .main, value: key, comment: "")
    }
}

/// A localized string through `Localization.lookup`. Under `swift test` the bundle has no strings, so the English
/// key comes back unchanged.
public func L(_ key: String, _ args: CVarArg...) -> String {
    let format = Localization.lookup(key)
    return args.isEmpty ? format : String(format: format, locale: Locale.current, arguments: args)
}
