import WidgetKit
import SwiftUI

/// Desktop widget for Quick Reminder: a big "+" that opens the quick-add panel, and (medium/large)
/// the open reminders of the chosen list. Reads the snapshot the app writes; a click on a circle completes it.

struct Item: Identifiable {
    let id: String
    let title: String
    let due: Date?
    let hasTime: Bool
    let high: Bool
}

struct Entry: TimelineEntry {
    let date: Date
    var access = true
    var list = "Reminders"
    var color = Color.orange
    var total = 0
    var items: [Item] = []
    var missing = false
}

enum Snapshot {
    static var url: URL {
        let home = getpwuid(getuid()).flatMap { String(validatingCString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/QuickReminder/widget.json")
    }

    static func load() -> Entry {
        var e = Entry(date: Date())
        guard let d = try? Data(contentsOf: url), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            e.missing = true; return e
        }
        e.access = o["access"] as? Bool ?? true
        e.list = o["list"] as? String ?? "Reminders"
        e.total = o["total"] as? Int ?? 0
        if let hex = o["color"] as? String { e.color = Color(hex: hex) }
        let iso = ISO8601DateFormatter()
        e.items = (o["items"] as? [[String: Any]] ?? []).map {
            Item(id: $0["id"] as? String ?? "", title: $0["title"] as? String ?? "",
                 due: ($0["due"] as? String).flatMap(iso.date(from:)), hasTime: $0["hasTime"] as? Bool ?? false,
                 high: $0["high"] as? Bool ?? false)
        }
        return e
    }
}

extension Color {
    init(hex: String) {
        let v = UInt32(hex.dropFirst(), radix: 16) ?? 0xFF9500
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), total: 3, items: [
            Item(id: "1", title: "Call the printer", due: Date(), hasTime: true, high: false),
            Item(id: "2", title: "Send invoice", due: nil, hasTime: false, high: true),
            Item(id: "3", title: "Buy coffee beans", due: nil, hasTime: false, high: false),
        ])
    }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : Snapshot.load())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Snapshot.load()], policy: .after(Date().addingTimeInterval(15 * 60))))
    }
}

let addURL = URL(string: "quickreminder://add")!

struct PlusButton: View {
    let color: Color
    var size: CGFloat = 44
    var body: some View {
        Image(systemName: "plus")
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: Circle())
    }
}

struct Row: View {
    let item: Item
    let color: Color

    var dueText: String? {
        guard let d = item.due else { return nil }
        let f = DateFormatter()
        f.locale = .current
        f.doesRelativeDateFormatting = true
        f.dateStyle = .short
        f.timeStyle = item.hasTime ? .short : .none
        return f.string(from: d)
    }
    var overdue: Bool {
        guard let d = item.due else { return false }
        return item.hasTime ? d < Date() : Calendar.current.startOfDay(for: d) < Calendar.current.startOfDay(for: Date())
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Link(destination: URL(string: "quickreminder://done?id=\(item.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")")!) {
                Image(systemName: "circle").foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text((item.high ? "!! " : "") + item.title).lineLimit(1)
                if let d = dueText {
                    Text(d).font(.caption2).foregroundStyle(overdue ? .red : .secondary)
                }
            }
        }
        .font(.callout)
    }
}

struct WidgetView: View {
    var entry: Entry
    @Environment(\.widgetFamily) var family

    var body: some View {
        Group {
            if family == .systemSmall { small } else { list }
        }
        .widgetURL(addURL)
        .containerBackground(for: .widget) { Color(nsColor: .windowBackgroundColor) }
    }

    var small: some View {
        VStack(alignment: .leading) {
            HStack(alignment: .top) {
                PlusButton(color: entry.color, size: 46)
                Spacer()
                Text("\(entry.total)").font(.system(size: 28, weight: .bold, design: .rounded))
            }
            Spacer()
            Text("New Reminder").font(.headline)
            Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    var subtitle: String {
        if entry.missing { return "Open Quick Reminder once" }
        if !entry.access { return "Needs Reminders access" }
        return entry.list
    }

    var list: some View {
        let max = family == .systemLarge ? 10 : 4
        return VStack(alignment: .leading, spacing: family == .systemLarge ? 8 : 5) {
            HStack {
                Text(entry.list).font(.headline).foregroundStyle(entry.color).lineLimit(1)
                Spacer()
                Text("\(entry.total)").font(.headline).foregroundStyle(.secondary)
                Link(destination: addURL) { PlusButton(color: entry.color, size: 26) }
            }
            if entry.missing || !entry.access {
                Spacer()
                Text(subtitle).foregroundStyle(.secondary)
            } else if entry.items.isEmpty {
                Spacer()
                Text("All done 🎉").foregroundStyle(.secondary)
            } else {
                ForEach(entry.items.prefix(max)) { Row(item: $0, color: entry.color) }
                if entry.total > max {
                    Text("+\(entry.total - max) more").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

struct QuickReminderWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QuickReminder", provider: Provider()) { WidgetView(entry: $0) }
            .configurationDisplayName("Quick Reminder")
            .description("Add a reminder in one click and see what’s open.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct QuickReminderBundle: WidgetBundle {
    var body: some Widget { QuickReminderWidget() }
}
