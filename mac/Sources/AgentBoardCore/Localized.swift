import Foundation

/// A localized string from the app bundle's `Localizable.strings` (English keys, pt-BR translation).
/// Under `swift test` the bundle has no strings, so the English key comes back unchanged.
public func L(_ key: String, _ args: CVarArg...) -> String {
    let format = NSLocalizedString(key, tableName: nil, bundle: .main, value: key, comment: "")
    return args.isEmpty ? format : String(format: format, locale: Locale.current, arguments: args)
}
