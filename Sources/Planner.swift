import AppKit
import SwiftUI
import EventKit
import UserNotifications

struct StudyTask: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var due = Date().addingTimeInterval(3600)
    var lead = 15
    var done = false
}
struct AgendaItem: Codable, Identifiable {
    let id: String
    let title: String
    let date: Date
    let detail: String
    var allDay = false
}
enum FootballFeed {
    static func parse(_ text: String) -> [AgendaItem]? {
        let unfolded = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n ", with: "").replacingOccurrences(of: "\n\t", with: "")
        guard unfolded.contains("BEGIN:VCALENDAR"), unfolded.contains("END:VCALENDAR") else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return unfolded.components(separatedBy: "BEGIN:VEVENT").dropFirst().compactMap { block in
            let event = block.components(separatedBy: "END:VEVENT")[0].components(separatedBy: "BEGIN:VALARM")[0]
            var fields = [String:String]()
            for line in event.components(separatedBy: "\n") {
                guard let colon = line.firstIndex(of: ":") else { continue }
                fields[String(line[..<colon])] = String(line[line.index(after: colon)...])
            }
            guard fields["STATUS"] != "CANCELLED", let uid = fields["UID"], let start = fields["DTSTART"],
                  let date = formatter.date(from: start), let title = fields["SUMMARY"] else { return nil }
            let competition = fields["DESCRIPTION"]?.components(separatedBy: "\\n").dropFirst().first ?? "Football"
            return AgendaItem(id: "match-" + String(uid.prefix(while: { $0 != "-" })), title: title, date: date, detail: competition)
        }
    }
}

@MainActor final class Planner: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published var tasks: [StudyTask] = []
    @Published var events: [AgendaItem] = []
    @Published var matches: [AgendaItem] = []
    @Published var calendarMessage = "Connect to see the next two weeks"
    @Published var sportMessage = ""
    @Published var noticeMessage = ""
    @Published var now = Date()
    @Published var visible = UserDefaults.standard.bool(forKey: "plannerVisible") {
        didSet { UserDefaults.standard.set(visible, forKey: "plannerVisible") }
    }
    let store = EKEventStore()
    let notices = UNUserNotificationCenter.current()
    var panel: NSWindow?
    private var lastFeed = Date.distantPast
    private var lastCalendar = Date.distantPast
    private var fetching = false
    private var scheduleGeneration = 0
    private var byTeam: [String:[AgendaItem]] = [:]
    private let defaults = UserDefaults.standard

    override init() {
        super.init()
        if let data = defaults.data(forKey: "plannerTasks"), let saved = try? JSONDecoder().decode([StudyTask].self, from: data) { tasks = saved }
        if let data = defaults.data(forKey: "plannerTeams"), let saved = try? JSONDecoder().decode([String:[AgendaItem]].self, from: data) { byTeam = saved }
        updateMatches()
        notices.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(readCalendar), name: .EKEventStoreChanged, object: store)
    }
    func tick() {
        let date = Date()
        if date.timeIntervalSince(now) >= 30 { now = date; updateMatches() }
        if date.timeIntervalSince(lastCalendar) >= 300 { readCalendar() }
        if date.timeIntervalSince(lastFeed) >= 3600 { refreshFootball() }
    }
    func save(_ task: StudyTask) {
        if let i = tasks.firstIndex(where: { $0.id == task.id }) { tasks[i] = task } else { tasks.append(task) }
        persist()
    }
    func remove(_ id: UUID) { tasks.removeAll { $0.id == id }; persist() }
    private func persist() {
        defaults.set(try? JSONEncoder().encode(tasks), forKey: "plannerTasks")
        updateNotices()
    }
    var canRead: Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14, *) { return status == .fullAccess }
        return status == .authorized
    }
    func connectCalendar() {
        if canRead { readCalendar(); return }
        if [.denied, .restricted].contains(EKEventStore.authorizationStatus(for: .event)) {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
            return
        }
        let callback: @Sendable (Bool, Error?) -> Void = { _,_ in DispatchQueue.main.async { self.readCalendar() } }
        if #available(macOS 14, *) { store.requestFullAccessToEvents(completion: callback) }
        else { store.requestAccess(to: .event, completion: callback) }
    }
    @objc func readCalendar() {
        lastCalendar = Date()
        guard canRead else {
            events = []
            calendarMessage = "Allow calendar access to see your events"
            return
        }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        let end = calendar.date(byAdding: .day, value: 14, to: start)!
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        events = store.events(matching: predicate).filter { $0.endDate > Date() && $0.status != .canceled }.sorted { $0.startDate < $1.startDate }.map {
            AgendaItem(id: $0.calendarItemIdentifier + String($0.startDate.timeIntervalSince1970), title: $0.title ?? "Event", date: $0.startDate, detail: $0.calendar.title, allDay: $0.isAllDay)
        }
        calendarMessage = events.isEmpty ? "No events in the next two weeks" : "Next two weeks · Apple Calendar"
    }
    private func updateMatches() {
        let start = Calendar.current.startOfDay(for: Date())
        var ids = Set<String>()
        matches = byTeam.keys.sorted().flatMap { byTeam[$0] ?? [] }.filter { $0.date >= start && ids.insert($0.id).inserted }.sorted { $0.date < $1.date }
    }
    func refreshFootball() {
        guard !fetching else { return }
        fetching = true
        lastFeed = Date()
        Task {
            var failed = [String]()
            for (id, club) in [("8455","Chelsea"),("8564","AC Milan")] {
                do {
                    let url = URL(string: "https://pub.fotmob.com/prod/pub/api/v2/calendar/team/\(id).ics")!
                    let (data, response) = try await URLSession.shared.data(from: url)
                    guard (response as? HTTPURLResponse)?.statusCode == 200, let items = FootballFeed.parse(String(decoding:data,as:UTF8.self)) else { throw URLError(.cannotParseResponse) }
                    byTeam[id] = items
                } catch { failed.append(club) }
            }
            defaults.set(try? JSONEncoder().encode(byTeam), forKey: "plannerTeams")
            updateMatches()
            sportMessage = failed.isEmpty ? "FotMob · Kickoffs in local time" : failed.joined(separator:"、") + " unavailable. Showing saved fixtures."
            if !failed.isEmpty { lastFeed = Date().addingTimeInterval(-3300) }
            fetching = false
            updateNotices()
        }
    }
    func enableNotices() {
        Task {
            do {
                if try await notices.requestAuthorization(options: [.alert,.sound]) { updateNotices() }
                else {
                    noticeMessage = "Allow Type Garden notifications in System Settings"
                    NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                }
            } catch { noticeMessage = error.localizedDescription }
        }
    }
    func updateNotices() {
        scheduleGeneration += 1
        let generation = scheduleGeneration
        Task {
            let settings = await notices.notificationSettings()
            guard generation == scheduleGeneration else { return }
            guard [.authorized,.provisional].contains(settings.authorizationStatus) else {
                noticeMessage = "Enable notifications for deadlines and kickoffs"; return
            }
            noticeMessage = "Reminders enabled"
            let clock = Date(), cal = Calendar.current
            var upcoming = [(String,String,String,Date)]()
            for task in tasks where !task.done && task.lead >= 0 && task.due > clock {
                let id = "tg-task-" + task.id.uuidString
                let body = "Due " + task.due.formatted()
                upcoming.append((id,task.title,body,task.due))
                let advance = task.due.addingTimeInterval(-Double(task.lead)*60)
                if task.lead > 0 && advance > clock { upcoming.append((id+"-advance",task.title,body,advance)) }
            }
            for m in matches where m.date > clock {
                let day = cal.startOfDay(for:m.date)
                let morning = cal.date(bySettingHour:9,minute:0,second:0,of:day)!
                let evening = cal.date(byAdding:.day,value:-1,to:cal.date(bySettingHour:20,minute:0,second:0,of:day)!)!
                for (suffix,time) in [("day",m.date < morning ? evening : morning),("kickoff",m.date.addingTimeInterval(-1800))] where time > clock {
                    upcoming.append(("tg-"+m.id+suffix,m.title,m.detail+" · "+m.date.formatted(),time))
                }
            }
            let desired = Array(upcoming.sorted { $0.3 < $1.3 }.prefix(60))
            let pending = await notices.pendingNotificationRequests()
            guard generation == scheduleGeneration else { return }
            let wanted = Set(desired.map { $0.0 })
            notices.removePendingNotificationRequests(withIdentifiers:pending.map(\.identifier).filter { $0.hasPrefix("tg-") && !wanted.contains($0) })
            for (id,title,body,time) in desired {
                guard generation == scheduleGeneration else { return }
                if let old = pending.first(where: { $0.identifier == id }),old.content.title == title,old.content.body == body,
                   let trigger = old.trigger as? UNCalendarNotificationTrigger, let next = trigger.nextTriggerDate(), abs(next.timeIntervalSince(time)) < 1 { continue }
                let content = UNMutableNotificationContent()
                content.title = title; content.body = body; content.sound = .default
                let comps = cal.dateComponents([.year,.month,.day,.hour,.minute,.second,.timeZone],from:time)
                do { try await notices.add(UNNotificationRequest(identifier:id,content:content,trigger:UNCalendarNotificationTrigger(dateMatching:comps,repeats:false))) }
                catch { noticeMessage = "Could not schedule reminder. " + error.localizedDescription }
            }
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) { completionHandler([.banner,.sound]) }

    func show() {
        if panel == nil {
            let window = NSWindow(contentRect:NSRect(x:0,y:0,width:600,height:590),styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
            window.title = "Task Planner"
            window.contentView = NSHostingView(rootView: PlannerPage(model:self))
            window.minSize = NSSize(width:510,height:420)
            window.isReleasedWhenClosed = false
            window.center()
            panel = window
        }
        readCalendar(); refreshFootball(); updateNotices()
        NSApp.activate(ignoringOtherApps:true)
        panel?.makeKeyAndOrderFront(nil)
    }
}
