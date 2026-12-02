import SwiftUI

struct PlannerPage: View {
    @ObservedObject var model: Planner
    @State private var tab = 0
    @State private var draft: StudyTask?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Task Planner").font(.largeTitle.bold())
                Spacer()
                Toggle("Show on desktop", isOn: $model.visible).toggleStyle(.switch)
            }
            Picker("", selection:$tab) {
                Text("Tasks").tag(0)
                Text("Calendar").tag(1)
                Text("Football").tag(2)
            }.pickerStyle(.segmented).labelsHidden()
            if tab == 0 {
                HStack {
                    Text("Open \(model.tasks.filter { !$0.done }.count)").font(.headline)
                    Spacer()
                    Button("Add task") { draft = StudyTask() }
                }
                if model.tasks.isEmpty { Text("Add a task to set its deadline.").foregroundColor(.secondary) }
                List(model.tasks.sorted { $0.done != $1.done ? !$0.done : $0.due < $1.due }) { task in
                    HStack {
                        Button { var t = task; t.done.toggle(); model.save(t) } label: {
                            Image(systemName: task.done ? "checkmark.circle.fill" : "circle")
                        }.buttonStyle(.plain).accessibilityLabel(task.done ? "Mark incomplete" : "Mark complete")
                        VStack(alignment:.leading) {
                            Text(task.title).strikethrough(task.done)
                            Text((!task.done && task.due < model.now ? "Overdue · " : "Due · ") + task.due.formatted(date:.abbreviated,time:.shortened)).font(.caption)
                        }
                        Spacer()
                        Button("Edit") { draft = task }
                        Button { model.remove(task.id) } label: { Image(systemName:"trash") }.accessibilityLabel("Delete task")
                    }.padding(.vertical,3)
                }
            } else if tab == 1 {
                HStack {
                    Text(model.calendarMessage).foregroundColor(.secondary)
                    Spacer()
                    Button(model.canRead ? "Refresh" : "Connect Apple Calendar") { model.connectCalendar() }
                }
                agenda(model.events)
            } else {
                HStack {
                    Text("Chelsea & AC Milan").font(.headline)
                    Spacer()
                    Button("Refresh fixtures") { model.refreshFootball() }
                }
                Text(model.sportMessage).font(.caption).foregroundColor(.secondary)
                agenda(model.matches)
            }
            HStack {
                Text(model.noticeMessage).font(.caption).foregroundColor(.secondary)
                Spacer()
                if model.noticeMessage != "Reminders enabled" { Button("Enable reminders") { model.enableNotices() } }
            }
        }.padding(22).environment(\.locale, Locale(identifier:"en")).sheet(item:$draft) { task in TaskEditor(task:task) { model.save($0) } }
    }
    private func agenda(_ items:[AgendaItem]) -> some View {
        List(items) { item in
            VStack(alignment:.leading, spacing:4) {
                Text(item.title).font(.headline)
                Text(item.date.formatted(date:.abbreviated,time:item.allDay ? .omitted : .shortened) + (item.allDay ? " · All day" : "") + " · " + item.detail)
                    .font(.caption).foregroundColor(.secondary)
            }.padding(.vertical,4)
        }
    }
}

private struct TaskEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var task: StudyTask
    let save: (StudyTask) -> Void
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("Task details").font(.title2.bold())
            TextField("Task name",text:$task.title)
            DatePicker("Due date",selection:$task.due)
            Picker("Reminder",selection:$task.lead) {
                Text("Off").tag(-1)
                Text("At deadline").tag(0)
                ForEach([10,15,30,60,1440],id:\.self) { Text("\($0) minutes before and at deadline").tag($0) }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    task.title = task.title.trimmingCharacters(in:.whitespacesAndNewlines)
                    save(task); dismiss()
                }.keyboardShortcut(.defaultAction).disabled(task.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(22).frame(width:360)
    }
}
