import AppKit

struct WechatEntry: Codable, Equatable {
    let title: String
    let body: String
    let received: Date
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
            var known = Set(entries.compactMap(\.sourceID))
            let fresh = previews.filter { entry in
                guard let id = entry.sourceID else { return true }
                return known.insert(id).inserted
            }
            entries.insert(contentsOf: fresh, at: 0)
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
    func setupWechatBadge(in content: NSView) {
        wechatBadge.material = .hudWindow
        wechatBadge.blendingMode = .withinWindow
        wechatBadge.state = .active
        wechatBadge.wantsLayer = true
        wechatBadge.layer?.cornerRadius = 14
        wechatBadge.layer?.masksToBounds = true
        wechatBadge.translatesAutoresizingMaskIntoConstraints = false
        wechatBadge.isHidden = true
        content.addSubview(wechatBadge, positioned: .above, relativeTo: web)
        wechatStack.orientation = .vertical
        wechatStack.alignment = .leading
        wechatStack.spacing = 9
        wechatStack.translatesAutoresizingMaskIntoConstraints = false
        wechatBadge.addSubview(wechatStack)
        let idealWidth = wechatBadge.widthAnchor.constraint(equalToConstant: 230)
        idealWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            wechatBadge.topAnchor.constraint(equalTo: content.topAnchor, constant: 62),
            wechatBadge.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 26),
            wechatBadge.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, multiplier: 0.27),
            idealWidth,
            wechatStack.leadingAnchor.constraint(equalTo: wechatBadge.leadingAnchor, constant: 13),
            wechatStack.trailingAnchor.constraint(equalTo: wechatBadge.trailingAnchor, constant: -13),
            wechatStack.topAnchor.constraint(equalTo: wechatBadge.topAnchor, constant: 12),
            wechatStack.bottomAnchor.constraint(equalTo: wechatBadge.bottomAnchor, constant: -12)
        ])
    }

    func redrawWechatInbox() {
        let entries = wechatInbox.entries
        let unread = wechatInbox.unread ?? 0
        wechatBadge.isHidden = !wechatRunning || (entries.isEmpty && unread == 0)
        for view in wechatStack.arrangedSubviews { wechatStack.removeArrangedSubview(view); view.removeFromSuperview() }
        guard !wechatBadge.isHidden else { return }
        let title = NSTextField(labelWithString: unread > 0 ? "微信 · \(unread) 未讀" : "微信通知")
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        title.textColor = .labelColor
        wechatStack.addArrangedSubview(title)
        for entry in entries.prefix(5) {
            let divider = NSBox()
            divider.boxType = .separator
            divider.translatesAutoresizingMaskIntoConstraints = false
            wechatStack.addArrangedSubview(divider)
            divider.widthAnchor.constraint(equalTo: wechatStack.widthAnchor).isActive = true

            let preview = entry.body.isEmpty ? entry.title : entry.title + "\n" + entry.body
            let label = NSTextField(wrappingLabelWithString: preview)
            label.font = .systemFont(ofSize: 12)
            label.textColor = .labelColor
            label.maximumNumberOfLines = 2
            label.lineBreakMode = .byTruncatingTail
            wechatStack.addArrangedSubview(label)
            label.widthAnchor.constraint(equalTo: wechatStack.widthAnchor).isActive = true
        }
        if entries.count > 5 || unread > entries.count {
            let caption = NSTextField(wrappingLabelWithString: entries.count > 5 ?
                "另有 \(entries.count - 5) 則預覽 · 從 ✿ 檢視" : "有未讀訊息未提供預覽，請到微信查看")
            caption.textColor = .secondaryLabelColor
            caption.font = .systemFont(ofSize: 11)
            wechatStack.addArrangedSubview(caption)
            caption.widthAnchor.constraint(equalTo: wechatStack.widthAnchor).isActive = true
        }
    }

    @objc func showWechatInbox() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "微信未讀列表"
        let entries = wechatRunning ? wechatInbox.entries : []
        if !entries.isEmpty {
            let scroll = NSScrollView(frame: NSRect(x: 0,y: 0,width: 392,height: 262))
            scroll.hasVerticalScroller = true
            let text = NSTextView(frame: scroll.contentView.bounds)
            text.isEditable = false
            text.isSelectable = true
            text.font = .systemFont(ofSize: 13)
            let date = DateFormatter()
            date.dateStyle = .short
            date.timeStyle = .short
            text.string = entries.map { entry in
                [date.string(from: entry.received), entry.title, entry.body].filter { !$0.isEmpty }.joined(separator: "\n")
            }.joined(separator: "\n\n")
            text.autoresizingMask = [.width]
            text.isVerticallyResizable = true
            text.textContainer?.widthTracksTextView = true
            text.textContainerInset = NSSize(width: 6, height: 8)
            scroll.documentView = text
            alert.accessoryView = scroll
        } else {
            alert.informativeText = wechatRunning
                ? ((wechatInbox.unread ?? 0) > 0 ? "微信回報 \(wechatInbox.unread ?? 0) 則未讀，暫無通知預覽。" : "目前沒有待查看的微信通知。")
                : "可從 ✿ 選單啟用微信通知預覽。"
        }
        alert.addButton(withTitle: "好")
        if !entries.isEmpty {
            alert.addButton(withTitle: "清除花園的預覽")
        }
        if alert.runModal() == .alertSecondButtonReturn {
            wechatInbox.clear()
            redrawWechatInbox()
        }
    }

}
