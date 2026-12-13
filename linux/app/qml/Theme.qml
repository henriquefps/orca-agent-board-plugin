pragma Singleton
import QtQuick
import AgentBoard.Native

// The Agent Board design (the Mac app's Theme): Orca's colours, Inter, one card per agent. Light or dark follows
// Plasma's colour scheme unless Settings › Theme forces one. Sizes are the Mac app's points, as logical pixels, times
// the zoom; text never under 12.
QtObject {
    id: t

    readonly property string appearance: (Board.settings.values || {}).appearance || "system"
    readonly property SystemPalette palette: SystemPalette { colorGroup: SystemPalette.Active }
    readonly property bool systemDark: Application.styleHints.colorScheme === Qt.ColorScheme.Dark
        || (Application.styleHints.colorScheme === Qt.ColorScheme.Unknown && palette.window.hslLightness < 0.5)
    readonly property bool dark: appearance === "dark" || (appearance === "system" && systemDark)

    readonly property real zoom: (Board.header.zoom || 100) / 100
    /// A length at the zoom.
    function s(n) { return Math.round(n * zoom) }
    /// A font size at the zoom, never under 12.
    function fs(n) { return Math.max(12, Math.round(n * zoom)) }

    function pick(light, dark) { return t.dark ? dark : light }
    readonly property color background: pick("#f5f5f5", "#0a0a0a")
    readonly property color card: pick("#ffffff", "#171717")
    readonly property color cardHover: pick("#fafafa", "#1f1f1f")
    readonly property color muted: pick("#ebebeb", "#262626")
    readonly property color accent: pick("#e5e5e5", "#404040")
    readonly property color foreground: pick("#0a0a0a", "#f0f0f0")
    readonly property color mutedForeground: pick("#606060", "#acacac")
    readonly property color border: pick("#e5e5e5", Qt.rgba(1, 1, 1, 0.07))
    readonly property color input: pick("#d4d4d4", Qt.rgba(1, 1, 1, 0.15))
    readonly property color primary: pick("#171717", "#e5e5e5")
    readonly property color primaryForeground: pick("#fafafa", "#171717")
    readonly property color working: pick("#8a5300", "#facc15")
    readonly property color waiting: pick("#b23a0a", "#fdba74")
    readonly property color unread: pick("#1d4ed8", "#60a5fa")
    readonly property color failed: pick("#b91c1c", "#f87171")
    readonly property color merged: pick("#8200da", "#c07eff")
    readonly property color passing: pick("#006045", "#00d294")
    readonly property color shadow: Qt.rgba(0, 0, 0, 0.18)

    function tint(status) {
        switch (status) {
        case "waiting": return waiting
        case "failed": return failed
        case "working": return working
        case "unread": return unread
        default: return mutedForeground
        }
    }
    function statusIcon(status) {
        switch (status) {
        case "waiting": return "hand-palm"
        case "failed": return "warning-circle"
        case "working": return "circle-notch"
        case "unread": return "bell-simple"
        default: return "check-circle"
        }
    }
    function toneColor(tone) {
        switch (tone) {
        case "success": return passing
        case "warning": return waiting
        case "danger": return failed
        default: return mutedForeground
        }
    }
    /// The initial avatar's colours, in the Mac app's order.
    function avatarTint(i) { return [unread, merged, passing, working, waiting, failed][(i || 0) % 6] }

    readonly property int radiusCard: 12
    readonly property int radiusControl: 10
    readonly property int radiusSmall: 6
    /// The header's controls (pills, chip, view control, gear) at 100%.
    readonly property int controlHeight: 28

    readonly property string family: "Inter"
    readonly property string mono: "monospace"
}
