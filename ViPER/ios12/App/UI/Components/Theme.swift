// Port of ui/theme/Color.kt, ui/theme/Theme.kt and ui/components/UiDimens.kt
// (ViPER4Android). Android 12+ dynamic color has no iOS equivalent, so the
// static Material 3 light/dark schemes of the original are used.
//
// iOS 12 build: UIKit colours. iOS 12 has no system dark mode for apps, so
// the scheme follows VLC's own theme (Settings → Appearance), read through
// VTheme.isDark (set by ViperTab.swift).

import UIKit

private func rgb(_ hex: UInt32) -> UIColor {
    return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                   blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

enum VTheme {
    /// Dark scheme? VLC's PresentationTheme in the app.
    static var isDark: () -> Bool = { false }
}

private func dyn(_ light: UInt32, _ dark: UInt32) -> UIColor {
    return VTheme.isDark() ? rgb(dark) : rgb(light)
}

enum VColor {
    static var primary: UIColor { return dyn(0x6100ED, 0xCFBCFF) }
    static var onPrimary: UIColor { return dyn(0xFFFFFF, 0x380095) }
    static var primaryContainer: UIColor { return dyn(0xE8DDFF, 0x4F00C9) }
    static var onPrimaryContainer: UIColor { return dyn(0x21005E, 0xE8DDFF) }
    static var secondary: UIColor { return dyn(0x625B71, 0xCCC2DC) }
    static var onSecondary: UIColor { return dyn(0xFFFFFF, 0x332D41) }
    static var secondaryContainer: UIColor { return dyn(0xE8DEF8, 0x4A4458) }
    static var onSecondaryContainer: UIColor { return dyn(0x1E192B, 0xE8DEF8) }
    static var tertiary: UIColor { return dyn(0x7D5260, 0xEFB8C8) }
    static var error: UIColor { return dyn(0xB3261E, 0xF2B8B5) }
    static var onError: UIColor { return dyn(0xFFFFFF, 0x601410) }
    static var errorContainer: UIColor { return dyn(0xF9DEDC, 0x8C1D18) }
    static var onErrorContainer: UIColor { return dyn(0x410E0B, 0xF9DEDC) }
    static var background: UIColor { return dyn(0xFFFBFE, 0x1C1B1F) }
    static var onBackground: UIColor { return dyn(0x1C1B1F, 0xE6E1E5) }
    static var surface: UIColor { return dyn(0xFFFBFE, 0x1C1B1F) }
    static var onSurface: UIColor { return dyn(0x1C1B1F, 0xE6E1E5) }
    static var surfaceVariant: UIColor { return dyn(0xE7E0EC, 0x49454F) }
    static var onSurfaceVariant: UIColor { return dyn(0x49454E, 0xCAC4D0) }
    static var outline: UIColor { return dyn(0x79747E, 0x938F99) }
    static var outlineVariant: UIColor { return dyn(0xCAC4D0, 0x49454F) }
    // Material 3 tonal surfaces derived from the scheme above.
    static var surfaceContainerLow: UIColor { return dyn(0xF7F2FA, 0x1D1B20) }
    static var surfaceContainer: UIColor { return dyn(0xF3EDF7, 0x211F26) }
    static var surfaceContainerHigh: UIColor { return dyn(0xECE6F0, 0x2B2930) }
    static var surfaceContainerHighest: UIColor { return dyn(0xE6E0E9, 0x36343B) }

    static var masterOnContainer: UIColor { return dyn(0xB8E6C0, 0x2E5D3A) }
    static var masterOnOnContainer: UIColor { return dyn(0x0A3818, 0xB8E6C0) }
    static let statusActiveGreen = rgb(0x4CAF50)
    static let logSourceApp = rgb(0x66BB6A)
    static let logSourceDriver = rgb(0xAB47BC)
    static let logLevelInfo = rgb(0x42A5F5)
    static let logLevelWarn = rgb(0xFFA726)
    static let logLevelDebug = UIColor.gray
    static let logLevelError = rgb(0xEF5350)
    static let mdAlertNote = rgb(0x539BF5)
    static let mdAlertTip = rgb(0x57AB5A)
    static let mdAlertImportant = rgb(0x986EE2)
    static let mdAlertWarning = rgb(0xC69026)
    static let mdAlertCaution = rgb(0xE5534B)
}

enum UiDimens {
    static let none: CGFloat = 0
    static let hairline: CGFloat = 1
    static let tiny: CGFloat = 2
    static let mini: CGFloat = 3
    static let xSmall: CGFloat = 4
    static let small: CGFloat = 5
    static let compact: CGFloat = 6
    static let graphLabelSmall: CGFloat = 7
    static let medium: CGFloat = 8
    static let graphLabel: CGFloat = 9
    static let listItemGap: CGFloat = 10
    static let large: CGFloat = 12
    static let xLarge: CGFloat = 14
    static let standard: CGFloat = 16
    static let iconSmall: CGFloat = 18
    static let iconMedium: CGFloat = 20
    static let iconLarge: CGFloat = 24
    static let chipHeight: CGFloat = 28
    static let appIcon: CGFloat = 32
    static let switchSlotHeight: CGFloat = 48
    static let listRowHeight: CGFloat = 52
    static let valueColumnWidth: CGFloat = 56
    static let fabListPadding: CGFloat = 88
    static let dialogCornerRadius: CGFloat = 28
    static let dialogListMaxHeight: CGFloat = 300
    static let eqGraphHeight: CGFloat = 180
    static let eqEditGraphHeight: CGFloat = 160
    static let eqBandListMaxHeight: CGFloat = 260
    static let releaseNotesHeight: CGFloat = 240
}

/// Material 3 type scale (sizes in pt = sp).
enum VFont {
    static let titleLarge = UIFont.systemFont(ofSize: 22)
    static let titleMedium = UIFont.systemFont(ofSize: 16, weight: .medium)
    static let titleSmall = UIFont.systemFont(ofSize: 14, weight: .medium)
    static let bodyLarge = UIFont.systemFont(ofSize: 16)
    static let bodyMedium = UIFont.systemFont(ofSize: 14)
    static let bodySmall = UIFont.systemFont(ofSize: 12)
    static let labelLarge = UIFont.systemFont(ofSize: 14, weight: .medium)
    static let labelMedium = UIFont.systemFont(ofSize: 12, weight: .medium)
    static let labelSmall = UIFont.systemFont(ofSize: 11, weight: .medium)
    static let headline = UIFont.systemFont(ofSize: 24)
    /// Fixed-width text (logs, reports).
    static func mono(_ size: CGFloat) -> UIFont {
        return UIFont(name: "Menlo-Regular", size: size) ?? UIFont.systemFont(ofSize: size)
    }
}

extension UIColor {
    /// SwiftUI's .opacity(x)
    func opacity(_ a: CGFloat) -> UIColor { return withAlphaComponent(a) }
}

extension UIEdgeInsets {
    init(h: CGFloat = 0, v: CGFloat = 0) { self.init(top: v, left: h, bottom: v, right: h) }
    init(all: CGFloat) { self.init(top: all, left: all, bottom: all, right: all) }
}

// MARK: - Strings (R.string.* → Viper.strings)

/// stringResource(R.string.key)
private let viperEnglishBundle: Bundle? =
    Bundle.main.path(forResource: "en", ofType: "lproj").flatMap { Bundle(path: $0) }

/// Viper.strings lookup; keys a language does not have fall back to English.
func L(_ key: String) -> String {
    let missing = "\u{1}"
    let s = NSLocalizedString(key, tableName: "Viper", bundle: .main, value: missing, comment: "")
    if s != missing { return s }
    return viperEnglishBundle?.localizedString(forKey: key, value: key, table: "Viper") ?? key
}

/// stringResource(R.string.key, args…) — Android %1$s became %1$@ in Viper.strings.
func L(_ key: String, _ args: CVarArg...) -> String {
    return String(format: L(key), locale: Locale.current, arguments: args)
}

/// String.format(Locale.US, …)
func fmt(_ format: String, _ args: CVarArg...) -> String {
    return String(format: format, locale: Locale(identifier: "en_US_POSIX"), arguments: args)
}

func roundToInt(_ v: Float) -> Int { return Int(v.rounded()) }
func roundToInt(_ v: Double) -> Int { return Int(v.rounded()) }

extension Comparable {
    func coerceIn(_ lo: Self, _ hi: Self) -> Self { return min(max(self, lo), hi) }
}
