import ServiceManagement

/// Lets macOS start the bar when the person logs in. They also see it in System Settings, under Login Items.
enum LoginItem {
    static func use(_ wanted: Bool) {
        guard !Rehearsal.quiet else { return }
        let me = SMAppService.mainApp
        let on = me.status == .enabled || me.status == .requiresApproval
        guard wanted != on else { return }
        do { try wanted ? me.register() : me.unregister() } catch { NSLog("Kalon: starting at login: \(error.localizedDescription)") }
    }
}
