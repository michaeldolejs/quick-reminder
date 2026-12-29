// Quick Reminder — add a reminder to Apple Reminders from anywhere.
// A small menu bar app: a desktop widget, a global shortcut (⌃⌥R) and the menu open a
// Spotlight-like panel; type, press Return, done. Dates in the text ("tomorrow 3pm") become
// the due date, a leading "!" makes it high priority.

import AppKit
import SwiftUI
import EventKit
import Carbon
import WidgetKit
import ServiceManagement

let home = URL(fileURLWithPath: getpwuid(getuid()).flatMap { String(validatingCString: $0.pointee.pw_dir) } ?? NSHomeDirectory())
let defaultListName = "General-To-Do"
let snapshotURL = home.appendingPathComponent("Library/Application Support/QuickReminder/widget.json")

// MARK: - Parsing "Call Pavel tomorrow at 3pm"

struct Parsed {
    var title: String
    var due: Date? = nil
    var hasTime = false
    var high = false

    var dueText: String? {
        guard let due else { return nil }
        let f = DateFormatter()
        f.locale = .current
        f.doesRelativeDateFormatting = true
        f.dateStyle = .medium
        f.timeStyle = hasTime ? .short : .none
        return f.string(from: due)
    }
}

func parse(_ raw: String) -> Parsed {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    var high = false
    if s.hasPrefix("!") { high = true; s = String(s.drop { $0 == "!" }) }
    else if s.hasSuffix("!!") { high = true; s = String(s.dropLast(2)) }
    s = s.trimmingCharacters(in: .whitespaces)

    guard let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
          let m = det.matches(in: s, range: NSRange(s.startIndex..., in: s)).last,
          let date = m.date, let r = Range(m.range, in: s) else {
        return Parsed(title: s, high: high)
    }
    let matched = s[r].lowercased()
    let hasTime = matched.range(of: #"\d\s*(:|\.\d|am\b|pm\b|h\b|o'clock)|noon|midnight|tonight|morning|afternoon|evening|hour|minute"#,
                                options: .regularExpression) != nil
    var title = s.replacingCharacters(in: r, with: " ")
    title = title.replacingOccurrences(of: #"\s+(on|at|by|due|in)\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
    title = title.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters.subtracting(CharacterSet(charactersIn: "?!)\""))))
    if title.isEmpty { return Parsed(title: s, high: high) }   // the whole text was a date: keep it as the title
    return Parsed(title: title, due: date, hasTime: hasTime, high: high)
}

extension Date {
    func roundedToQuarter() -> Date {
        let t = timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (t / 900).rounded(.up) * 900)
    }
}

// MARK: - Reminders

@MainActor final class Store: ObservableObject {
    let ek = EKEventStore()
    @Published var lists: [EKCalendar] = []
    @Published var access = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    @Published var listID: String = UserDefaults.standard.string(forKey: "listID") ?? "" {
        didSet { UserDefaults.standard.set(listID, forKey: "listID"); snapshot() }
    }

    init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: ek, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    func requestAccess() async {
        if !access { access = (try? await ek.requestFullAccessToReminders()) ?? false }
        reload()
    }

    func reload() {
        guard access else { writeSnapshot(["access": false]); return }
        lists = ek.calendars(for: .reminder).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        if !lists.contains(where: { $0.calendarIdentifier == listID }) {
            // default: a "General-To-Do" list if there is one, else the system default list
            func key(_ s: String) -> String { s.lowercased().filter { $0.isLetter } }
            let preferred = lists.first { key($0.title) == key(defaultListName) }
            listID = (preferred ?? ek.defaultCalendarForNewReminders() ?? lists.first)?.calendarIdentifier ?? ""
        } else { snapshot() }
    }

    var list: EKCalendar? { lists.first { $0.calendarIdentifier == listID } }

    func add(_ p: Parsed) throws {
        let r = EKReminder(eventStore: ek)
        r.title = p.title
        r.calendar = list ?? ek.defaultCalendarForNewReminders()
        if let d = p.due {
            r.dueDateComponents = Calendar.current.dateComponents(p.hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: d)
            if p.hasTime { r.addAlarm(EKAlarm(absoluteDate: d)) }
        }
        if p.high { r.priority = 1 }
        try ek.save(r, commit: true)
        snapshot()
    }

    func complete(_ id: String) {
        guard let r = ek.calendarItem(withIdentifier: id) as? EKReminder else { return }
        r.isCompleted = true
        try? ek.save(r, commit: true)
        snapshot()
    }

    /// Open reminders of the chosen list, written to a file the (sandboxed) widget can read.
    func snapshot() {
        guard access, let cal = list else { return }
        let name = cal.title, color = cal.color.usingColorSpace(.sRGB)
        let pred = ek.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: [cal])
        ek.fetchReminders(matching: pred) { found in
            let rs = (found ?? []).sorted { a, b in
                let da = a.dueDateComponents?.date, db = b.dueDateComponents?.date
                switch (da, db) {
                case let (x?, y?): return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return (a.creationDate ?? .distantPast) > (b.creationDate ?? .distantPast)
                }
            }
            let iso = ISO8601DateFormatter()
            let items: [[String: Any]] = rs.prefix(12).map { r in
                var o: [String: Any] = ["id": r.calendarItemIdentifier, "title": r.title ?? "", "high": r.priority == 1]
                if let c = r.dueDateComponents, let d = Calendar.current.date(from: c) {
                    o["due"] = iso.string(from: d)
                    o["hasTime"] = c.hour != nil
                }
                return o
            }
            let hex = color.map { String(format: "#%02X%02X%02X", Int($0.redComponent * 255), Int($0.greenComponent * 255), Int($0.blueComponent * 255)) } ?? "#FF9500"
            let root: [String: Any] = ["access": true, "list": name, "color": hex, "total": rs.count, "items": items]
            DispatchQueue.main.async { writeSnapshot(root) }
        }
    }
}

func writeSnapshot(_ root: [String: Any]) {
    try? FileManager.default.createDirectory(at: snapshotURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    if let d = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]) {
        try? d.write(to: snapshotURL, options: .atomic)
    }
    WidgetCenter.shared.reloadAllTimelines()
}

// MARK: - Quick add panel

struct QuickAddView: View {
    @ObservedObject var store: Store
    let close: () -> Void
    @State private var text = ""
    @State private var added = false
    @State private var error: String?
    @State private var remind: Date?          // picked in the panel; wins over a date typed in the text
    @FocusState private var focused: Bool

    var parsed: Parsed {
        var p = parse(text)
        if let remind { p.due = remind; p.hasTime = true }
        return p
    }
    var tint: Color { store.list.map { Color(nsColor: $0.color) } ?? .orange }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.access {
                HStack(spacing: 12) {
                    Image(systemName: added ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22, weight: .regular)).foregroundStyle(tint)
                        .contentTransition(.symbolEffect(.replace))
                    TextField("New reminder", text: $text)
                        .textFieldStyle(.plain).font(.system(size: 22))
                        .focused($focused)
                        .onSubmit(add)
                }
                HStack(spacing: 8) {
                    remindMenu
                    if remind != nil {
                        DatePicker("", selection: Binding(get: { remind ?? Date() }, set: { remind = $0 }),
                                   displayedComponents: [.date, .hourAndMinute])
                            .datePickerStyle(.field).labelsHidden().fixedSize()
                        Button { remind = nil } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary).help("No reminder")
                    } else if let d = parsed.dueText { chip(d, "calendar") }
                    if parsed.high { chip("High priority", "exclamationmark") }
                    if let error { Text(error).foregroundStyle(.red).lineLimit(1) }
                    Spacer()
                    Picker("", selection: $store.listID) {
                        ForEach(store.lists, id: \.calendarIdentifier) { c in
                            Text(c.title).tag(c.calendarIdentifier)
                        }
                    }
                    .labelsHidden().fixedSize()
                }
                .font(.callout)
            } else {
                Text("Quick Reminder needs access to Reminders").font(.headline)
                Text("Turn it on in System Settings → Privacy & Security → Reminders.").foregroundStyle(.secondary)
                HStack {
                    Button("Open System Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")!)
                        close()
                    }
                    Button("Try Again") { Task { await store.requestAccess() } }
                }
            }
        }
        .padding(18)
        .frame(width: 580)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onExitCommand(perform: close)
        .onAppear { focused = true }
    }

    /// Quick presets for when the reminder should notify.
    var presets: [(String, Date)] {
        let cal = Calendar.current, now = Date()
        func at(_ h: Int, _ dayOffset: Int) -> Date {
            cal.date(bySettingHour: h, minute: 0, second: 0, of: cal.date(byAdding: .day, value: dayOffset, to: now)!)!
        }
        let tf = DateFormatter(); tf.locale = .current; tf.dateStyle = .none; tf.timeStyle = .short
        var out: [(String, Date)] = [("In 1 hour", now.addingTimeInterval(3600).roundedToQuarter())]
        if at(18, 0) > now.addingTimeInterval(1800) { out.append(("This evening, \(tf.string(from: at(18, 0)))", at(18, 0))) }
        out.append(("Tomorrow morning, \(tf.string(from: at(9, 1)))", at(9, 1)))
        out.append(("Tomorrow evening, \(tf.string(from: at(18, 1)))", at(18, 1)))
        let monday = cal.nextDate(after: now, matching: DateComponents(hour: 9, minute: 0, weekday: 2), matchingPolicy: .nextTime)!
        out.append(("Next Monday, \(tf.string(from: monday))", monday))
        return out
    }

    var remindMenu: some View {
        Menu {
            ForEach(presets, id: \.0) { p in Button(p.0) { remind = p.1 } }
            Divider()
            Button("Custom date & time…") { remind = remind ?? presets.first { $0.0.hasPrefix("Tomorrow morning") }?.1 }
            if remind != nil { Button("No reminder") { remind = nil } }
        } label: {
            Label(remind == nil ? "Remind me" : "Remind", systemImage: remind == nil ? "bell" : "bell.fill")
        }
        .menuStyle(.button).buttonStyle(.bordered).fixedSize()
        .tint(tint)
    }

    func chip(_ s: String, _ icon: String) -> some View {
        Label(s, systemImage: icon)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(tint.opacity(0.18), in: Capsule())
            .foregroundStyle(tint)
    }

    func add() {
        let p = parsed
        guard !p.title.isEmpty, !added else { return }
        do {
            try store.add(p)
            withAnimation { added = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: close)
        } catch {
            self.error = "Couldn’t save: \(error.localizedDescription)"
        }
    }
}

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
}

// MARK: - App

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let store = Store()
    var status: NSStatusItem!
    var panel: Panel?
    var hotKey: EventHotKeyRef?
    var source: String? { UserDefaults.standard.string(forKey: "source") }

    func applicationWillFinishLaunching(_ n: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURL(_:reply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    @objc func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let s = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let u = URL(string: s) else { return }
        application(NSApp, open: [u])
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "Quick Reminder")
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu

        registerHotKey()
        if !UserDefaults.standard.bool(forKey: "loginSet") {
            try? SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: "loginSet")
        }
        Task { await store.requestAccess() }
        checkForUpdate()
        ReleaseCheck.start()
        Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { _ in
            MainActor.assumeIsolated { self.checkForUpdate() }
        }
        // refresh "overdue" in the widget after midnight, and pick up changes made on the other Mac
        Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { _ in
            MainActor.assumeIsolated { self.store.snapshot() }
        }
    }

    // widget click and quickreminder:// links
    func application(_ app: NSApplication, open urls: [URL]) {
        for u in urls where u.scheme == "quickreminder" {
            switch u.host {
            case "done":
                if let id = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value {
                    store.complete(id)
                }
            case "open": openReminders()
            default: showPanel()
            }
        }
    }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showPanel(); return false
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let add = NSMenuItem(title: "New Reminder…", action: #selector(showPanel), keyEquivalent: "r")
        add.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(add)
        menu.addItem(NSMenuItem(title: "Open Reminders", action: #selector(openReminders), keyEquivalent: ""))
        menu.addItem(.separator())
        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Quick Reminder", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc func showPanel() {
        if let p = panel, p.isVisible { p.makeKeyAndOrderFront(nil); return }
        let p = Panel(contentRect: NSRect(x: 0, y: 0, width: 580, height: 100),
                      styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.delegate = self
        let hc = NSHostingController(rootView: QuickAddView(store: store) { [weak self] in self?.closePanel() })
        hc.sizingOptions = [.preferredContentSize]
        p.contentViewController = hc
        let size = hc.view.fittingSize
        p.setContentSize(NSSize(width: max(size.width, 580), height: max(size.height, 90)))
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            p.setFrameOrigin(NSPoint(x: f.midX - p.frame.width / 2, y: f.minY + f.height * 0.68))
        }
        panel = p
        p.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func closePanel() {
        panel?.orderOut(nil)
        panel = nil
    }

    func windowDidResignKey(_ n: Notification) { closePanel() }

    @objc func openReminders() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }

    @objc func toggleLogin() {
        if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }
        else { try? SMAppService.mainApp.register() }
    }

    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { (NSApp.delegate as? AppDelegate)?.showPanel() } }
            return noErr
        }, 1, &spec, nil, nil)
        RegisterEventHotKey(UInt32(kVK_ANSI_R), UInt32(controlKey | optionKey),
                            EventHotKeyID(signature: OSType(0x5152_4D44), id: 1), GetApplicationEventTarget(), 0, &hotKey)
    }

    /// If a newer build sits in the Dropbox folder, reinstall it and quit (Install.command starts the new one).
    func checkForUpdate() {
        // A copy from GitHub Releases updates through GitHub and never runs an installer from disk.
        guard ReleaseCheck.repo == nil, let src = source else { return }
        let installer = src + "/Install.command"
        func build(_ b: Bundle?) -> Int { Int(b?.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0 }
        guard build(Bundle(path: src + "/Quick Reminder.app")) > build(Bundle.main),
              FileManager.default.fileExists(atPath: installer) else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = [installer]
        try? p.run()
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

