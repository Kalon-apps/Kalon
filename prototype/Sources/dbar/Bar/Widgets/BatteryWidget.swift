import AppKit

enum BatteryKind: WidgetKind {
    static let name = "battery", needs: [Source] = [BatterySource.shared], clicks = ["click": "panel.battery"]

    static func content(_ style: Style) -> WidgetContent? {
        guard let now = BatterySource.shared.battery else { return nil }
        switch style.option("hide_when", "never") {
        case "plugged in" where now.plugged, "full" where now.percent >= 100: return nil
        default: break
        }
        let time = now.minutes.map { String(format: "%d:%02d", $0 / 60, $0 % 60) }
        let percent = "\(now.percent)%"
        let color = color(now, style)
        var content = WidgetContent(
            text: style.option("value", "percent") == "time left" ? time ?? percent : style.vertical ? "\(now.percent)" : percent, color: color)
        content.hint = percent + (time.map { now.plugged ? ", full in \($0)" : ", \($0) left" } ?? "")
        if style.option("icon_style", "drawn") == "symbol" {
            content.icon = symbol(now)
        } else {
            content.image = Icons.battery(now.percent, charging: now.plugged, size: style.number("icon_size"), color: style.paint(color ?? style.text("foreground")))
        }
        return content
    }
    private static func color(_ now: Battery, _ style: Style) -> String? {
        if !now.plugged, Double(now.percent) <= style.option("low", 15.0) { return style.option("low_color", "error") }
        let charging = style.option("charging_color", "none")
        return now.plugged && charging != "none" ? charging : nil
    }
    private static func symbol(_ now: Battery) -> String {
        now.plugged ? "battery.100percent.bolt" : "battery.\([0, 25, 50, 75, 100].min { abs($0 - now.percent) < abs($1 - now.percent) }!)percent"
    }
}
