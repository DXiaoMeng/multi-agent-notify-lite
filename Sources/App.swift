import AppKit
import UserNotifications

@main
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private let island = IslandModel()
    private var panel: NotchPanel!
    private var item: NSStatusItem!
    private let queue = DispatchQueue(label: "local.agentisland.scan", qos: .utility)
    private var timer: DispatchSourceTimer?
    private let defaults = UserDefaults.standard

    static func main() {
        if CommandLine.arguments.contains("--status") {
            let snapshot = Scanner().scan()
            for row in snapshot.rows {
                print(row.agent.name, row.status.rawValue, row.working, row.waiting, row.activity)
            }
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = App()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            other.activate(options: [])
            NSApp.terminate(nil)
            return
        }
        panel = NotchPanel(model: island)
        island.focus = { [weak self] row in self?.focus(row) }
        island.focusDecision = { [weak self] item in self?.showSource(item) }
        island.notify = { [weak self] alert in self?.deliver(alert) }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.inset.filled", accessibilityDescription: "Agent Island")
            ?? NSImage(systemSymbolName: "capsule", accessibilityDescription: "Agent Island")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        panel.orderFrontRegardless()
        UNUserNotificationCenter.current().delegate = self
        let scanner = Scanner()
        let poll = DispatchSource.makeTimerSource(queue: queue)
        poll.schedule(deadline: .now(), repeating: .milliseconds(1400), leeway: .milliseconds(150))
        poll.setEventHandler { [weak self] in
            let state = autoreleasepool { scanner.scan() }
            DispatchQueue.main.async { [weak self] in
                self?.island.accept(state)
                self?.item.button?.toolTip = state.rows.map { "\($0.agent.name)　\($0.status.rawValue)" }.joined(separator: "\n")
            }
        }
        timer = poll
        poll.resume()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) { panel?.reposition() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        reveal()
        return false
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, checked: Bool = false, key: String = "") {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            entry.target = self
            entry.state = checked ? .on : .off
        }
        let title = menu.addItem(withTitle: "Agent Island", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(.separator())
        add(panel.isVisible ? "隐藏灵动岛" : "显示灵动岛", #selector(toggle))
        add("固定展开", #selector(pin), checked: island.pinned)
        add("恢复居中", #selector(centerIsland))
        menu.addItem(.separator())
        add("暂停提醒", #selector(mute), checked: island.muted)
        add("提示音", #selector(sound), checked: island.sound)
        add("发送到通知中心", #selector(systemAlerts), checked: defaults.bool(forKey: "systemAlerts"))
        if island.pending.isEmpty {
            add("预览待确认弹窗", #selector(review))
        } else {
            add("查看待确认项（\(island.pending.count)）", #selector(review))
        }
        add("预览完成提醒", #selector(demo))
        menu.addItem(.separator())
        add("退出 Agent Island", #selector(quit), key: "q")
    }

    @objc func toggle() {
        if panel.isVisible { island.close(); panel.orderOut(nil) }
        else { panel.orderFrontRegardless() }
    }

    private func reveal() {
        panel?.orderFrontRegardless()
        island.pinned = true
        island.setExpanded(true)
    }
    @objc private func pin() {
        panel.orderFrontRegardless()
        island.togglePin()
    }
    @objc private func centerIsland() {
        panel.restoreCenter()
        panel.orderFrontRegardless()
    }
    @objc private func mute() {
        island.muted.toggle()
        defaults.set(island.muted, forKey: "muted")
    }
    @objc private func sound() { island.toggleSound() }
    @objc private func review() {
        panel.orderFrontRegardless()
        if let item = island.pending.first { island.review(item) }
        else { island.previewDecision() }
    }
    @objc private func demo() {
        panel.orderFrontRegardless()
        guard island.decision == nil else { return }
        island.close()
        island.enqueue(Alert(agent: .codex, status: .done, demo: true))
    }

    @objc private func systemAlerts() {
        if defaults.bool(forKey: "systemAlerts") {
            defaults.set(false, forKey: "systemAlerts")
            return
        }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { allowed, _ in
            DispatchQueue.main.async {
                UserDefaults.standard.set(allowed, forKey: "systemAlerts")
                if !allowed {
                    let info = NSAlert()
                    info.messageText = "通知中心未开启"
                    info.informativeText = "可在系统设置的「通知」中允许 Agent Island 发送通知。灵动岛仍会显示提醒。"
                    info.runModal()
                }
            }
        }
    }

    private func deliver(_ alert: Alert) {
        guard defaults.bool(forKey: "systemAlerts") else { return }
        let content = UNMutableNotificationContent()
        content.title = alert.agent.name
        content.body = alert.text
        content.userInfo = ["agent": alert.agent.rawValue, "waiting": alert.status == .waiting]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let name = response.notification.request.content.userInfo["agent"] as? String
        let waiting = response.notification.request.content.userInfo["waiting"] as? Bool == true
        DispatchQueue.main.async { [weak self] in
            if let self, let row = island.rows.first(where: { $0.agent.rawValue == name }) {
                if waiting, let item = island.pending.first(where: { $0.agent == row.agent }) {
                    panel.orderFrontRegardless()
                    island.review(item)
                } else { focus(row) }
            }
            completionHandler()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    private func showSource(_ item: Decision) {
        let row = Row(agent: item.agent, terminal: item.terminal)
        guard let url = item.url, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.codex")
        else { focus(row); return }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { [weak self] _, error in
            if error != nil { DispatchQueue.main.async { self?.focus(row) } }
        }
    }

    private func focus(_ row: Row) {
        let terminal = ["com.mitchellh.ghostty", "com.googlecode.iterm2", "com.apple.Terminal"]
        let ids = row.agent == .codex && !row.terminal ? ["com.openai.codex", "com.openai.chat"] : terminal
        for id in ids {
            if let target = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                target.activate(options: [])
                return
            }
        }
        for id in ids {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                NSWorkspace.shared.openApplication(at: url, configuration: .init(), completionHandler: nil)
                return
            }
        }
        NSSound.beep()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
