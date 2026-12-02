import AppKit

struct WechatEntry: Codable, Equatable {
    let title: String
    let body: String
    let received: Date
    var displayTitle: String { title == "新訊息" ? "New message" : title }
    var sourceID: UUID? = nil
}

final class WechatInbox {
    private static let capacity = 64
    private let file: URL?
    private(set) var entries: [WechatEntry] = []
    private(set) var unread: Int?
    private var emptySince: Date?
    private var observedPositiveBadge = false

    init(file: URL? = nil) {
        self.file = file
        if let file, let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([WechatEntry].self, from: data) {
            entries = Array(saved.prefix(Self.capacity))
        }
    }

    static func local() -> WechatInbox {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let identifier = Bundle.main.bundleIdentifier ?? "local.codex.typegardenanimated"
        return WechatInbox(file: support?.appendingPathComponent(identifier, isDirectory: true)
            .appendingPathComponent("wechat-previews.json"))
    }

    @discardableResult func update(_ previews: [WechatEntry], badge: Int?, at now: Date = Date()) -> Bool {
        let oldEntries = entries, oldUnread = unread
        if !previews.isEmpty {
            for entry in previews.reversed() {
                if let id = entry.sourceID, let index = entries.firstIndex(where: { $0.sourceID == id }) {
                    if !entry.body.isEmpty { entries[index] = entry }
                } else { entries.insert(entry, at:0) }
            }
            if entries.count > Self.capacity { entries.removeLast(entries.count - Self.capacity) }
            emptySince = nil
        }
        unread = badge
        if let badge, badge > 0 { observedPositiveBadge = true }
        if observedPositiveBadge && badge == 0 && previews.isEmpty {
            if let emptySince, now.timeIntervalSince(emptySince) >= 1.5 {
                entries.removeAll()
                observedPositiveBadge = false
            } else if emptySince == nil {
                emptySince = now
            }
        } else {
            emptySince = nil
        }
        if entries != oldEntries { save() }
        return entries != oldEntries || unread != oldUnread
    }

    func clear() {
        entries.removeAll()
        save()
    }

    private func save() {
        guard let file else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            if entries.isEmpty {
                if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            } else {
                let data = try JSONEncoder().encode(entries)
                try data.write(to: file, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            }
        } catch {
            // The current list stays usable if persistence is unavailable.
        }
    }
}

extension AppDelegate {
    func redrawWechatInbox() {
        sidebar.entries = wechatRunning ? wechatInbox.entries : []
        sidebar.unread = wechatRunning ? (wechatInbox.unread ?? 0) : 0
    }

    @objc func showWechatInbox() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "WeChat inbox"
        let entries = wechatRunning ? wechatInbox.entries : []
        if !entries.isEmpty {
            let scroll = NSScrollView(frame: NSRect(x: 0,y: 0,width: 392,height: 262))
            scroll.hasVerticalScroller = true
            let text = NSTextView(frame: scroll.contentView.bounds)
            text.isEditable = false
            text.isSelectable = true
            text.font = .systemFont(ofSize: 13)
            let date = DateFormatter()
            date.locale = Locale(identifier: "en")
            date.dateStyle = .short
            date.timeStyle = .short
            text.string = entries.map { entry in
                [date.string(from: entry.received), entry.displayTitle, entry.body].filter { !$0.isEmpty }.joined(separator: "\n")
            }.joined(separator: "\n\n")
            text.autoresizingMask = [.width]
            text.isVerticallyResizable = true
            text.textContainer?.widthTracksTextView = true
            text.textContainerInset = NSSize(width: 6, height: 8)
            scroll.documentView = text
            alert.accessoryView = scroll
        } else {
            alert.informativeText = wechatRunning
                ? ((wechatInbox.unread ?? 0) > 0 ? "WeChat reports \(wechatInbox.unread ?? 0) unread. No message preview is available." : "No unread notifications.")
                : "Enable WeChat previews from the ✿ menu."
        }
        alert.addButton(withTitle: "OK")
        if !entries.isEmpty {
            alert.addButton(withTitle: "Clear saved previews")
        }
        if alert.runModal() == .alertSecondButtonReturn {
            wechatInbox.clear()
            redrawWechatInbox()
        }
    }

}
