import SwiftUI

final class SidebarState: ObservableObject {
    @Published var entries: [WechatEntry] = []
    @Published var unread = 0
    @Published var lightInk = true
}

final class SidebarHost: NSHostingView<DesktopList> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct DesktopList: View {
    @ObservedObject var planner: Planner
    @ObservedObject var sidebar: SidebarState

    private func timestamp(_ date: Date, allDay: Bool = false) -> String {
        if allDay { return "All day" }
        let format = Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Locale(identifier: "en"))
        return date.formatted(format)
    }

    private func scheduleTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first, first.unicodeScalars.first?.value == 0x26BD else { return title }
        return String(trimmed.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func heading(_ name: String, detail: String = "") -> some View {
        HStack(spacing: 8) {
            Text(name).font(.system(size: 16, weight: .medium, design: .serif))
            Rectangle().frame(height: 1).opacity(0.43)
            if !detail.isEmpty { Text(detail).font(.caption.monospacedDigit()) }
        }
    }

    private func row(_ symbol: String, _ title: String, _ detail: String, message: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: symbol).font(.system(size: 8)).frame(width: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                if !detail.isEmpty {
                    Text(verbatim: detail).font(.system(size: 12)).lineLimit(message ? 2 : 1)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        GeometryReader { geometry in
            let hasMessages = !sidebar.entries.isEmpty || sidebar.unread > 0
            let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: planner.now))!
            let tasks = planner.tasks.filter { !$0.done }.sorted { $0.due < $1.due }
            let events = planner.events.filter { $0.date < end }
            let overnight = Calendar.current.date(byAdding: .hour, value: 6, to: end)!
            let matches = planner.matches.filter { $0.date >= planner.now && $0.date < overnight }
            let short = geometry.size.height < 510
            let maxTasks = short && hasMessages ? 2 : 4
            let maxMessages = planner.visible ? (short ? 1 : 3) : 5
            VStack(alignment: .leading, spacing: 8) {
                if planner.visible {
                    heading("To-do", detail: String(tasks.count))
                    ForEach(tasks.prefix(maxTasks)) { task in
                        row("circle", task.title, (task.due < planner.now ? "Overdue · " : "Due · ") + timestamp(task.due))
                    }
                    if tasks.isEmpty { Text("No open tasks").font(.caption) }
                    if tasks.count > maxTasks { Text("+\(tasks.count - maxTasks) more in Task Planner").font(.caption) }
                    if !events.isEmpty || !matches.isEmpty {
                        heading("Schedule")
                        ForEach(events.prefix(short ? 1 : 2)) { event in row("diamond", scheduleTitle(event.title), timestamp(event.date, allDay: event.allDay)) }
                        ForEach(matches.prefix(2)) { match in row("circle.fill", scheduleTitle(match.title), timestamp(match.date)) }
                    }
                }
                if hasMessages {
                    heading("WeChat", detail: sidebar.unread > 0 ? "\(sidebar.unread) unread" : "")
                    ForEach(Array(sidebar.entries.prefix(maxMessages).enumerated()), id: \.offset) { _, item in
                        row("circle.fill", item.displayTitle, item.body, message: true)
                    }
                    if sidebar.entries.count > maxMessages {
                        Text("+\(sidebar.entries.count - maxMessages) more in WeChat inbox").font(.caption)
                    } else if sidebar.unread > sidebar.entries.count {
                        Text("Message preview unavailable").font(.caption)
                    }
                }
            }.foregroundColor(sidebar.lightInk ? .white : .black)
        }.allowsHitTesting(false)
    }
}
