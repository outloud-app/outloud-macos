import SwiftUI

struct ProjectResearchControls: View {
    let store: WorkspaceStore
    let id: String
    @State private var current: ResearchClient.Schedule?
    @State private var mode = "Manual"
    @State private var days = ["all": 7, "conversations": 7, "competitors": 7, "for_you": 3]
    @State private var purchased = false
    @State private var busy = false
    @State private var message: String?
    @State private var confirming = false
    @State private var choosing = false
    private let lanes = ["conversations", "competitors", "for_you"]
    private var timezone: String { TimeZone.current.identifier }
    private var intervals: [String: Int] {
        days.filter { key, value in value > 0 && (mode == "Together" ? key == "all" : mode == "Individually" && key != "all") }
    }
    private func label(_ key: String) -> String {
        key == "all" ? "All sections" : key.replacingOccurrences(of: "_", with: " ").capitalized
    }
    private func cost(_ key: String) -> Int { key == "all" ? 400 : key == "for_you" ? 100 : 150 }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Divider()
            HStack {
                Text("Research schedule").font(AppFont.ui(16, weight: .semibold))
                Spacer()
                Button("Shared credits") { store.openSettings(.usage) }.buttonStyle(.link)
            }
            if let current, current.active == false {
                Text("This project is saved. Your plan limits how many projects can run research.")
                    .foregroundStyle(Palette.secondary)
                if let remaining = current.choices_left, remaining > 0 {
                    Button("Use this project · \(remaining) available") { choosing = true }.buttonStyle(AppButtonStyle())
                        .alert("Use this project for research?", isPresented: $choosing) {
                            Button("Cancel", role: .cancel) {}
                            Button("Use project") { Task { await load(save: false, activate: true) } }
                        } message: {
                            Text("Your first selection clears previous schedules. All results stay saved. This choice uses a slot until you delete the project or change your plan.")
                        }
                }
            } else if let current {
                Text("All saved schedules · \(current.until_reset) credits before reset · \(current.month) over 30 days")
                    .foregroundStyle(Palette.secondary)
                if current.until_reset > current.included || current.month > current.allowance {
                    Text("These schedules may exceed your shared included credits.").foregroundStyle(.orange)
                }
                if let reason = current.reason { Text(reason).foregroundStyle(.orange) }
                if current.enabled || !current.intervals.isEmpty {
                    Picker("Refresh", selection: $mode) {
                        ForEach(["Manual", "Together", "Individually"], id: \.self) { Text($0) }
                    }.pickerStyle(.segmented)
                    ForEach(mode == "Together" ? ["all"] : mode == "Individually" ? lanes : [], id: \.self) { key in
                        HStack {
                            Text(label(key) + " · " + String(cost(key)) + " credits")
                            Spacer()
                            Picker(label(key), selection: Binding(get: { days[key] ?? 7 }, set: { days[key] = $0 })) {
                                if key != "all" { Text("Off").tag(0) }
                                Text("Daily").tag(1)
                                Text("Every two days").tag(2)
                                Text("Every three days").tag(3)
                                Text("Weekly").tag(7)
                            }.labelsHidden().frame(width: 170)
                        }
                    }
                    if mode != "Manual" {
                        Toggle("Allow scheduled research to spend purchased credits", isOn: $purchased)
                        Text("Runs in \(timezone). No automatic card charges.").foregroundStyle(Palette.secondary)
                    }
                    ForEach(current.next_runs.keys.sorted(), id: \.self) { key in
                        if let time = current.next_runs[key] {
                            Text("Next \(label(key)) · \(Date(timeIntervalSince1970: Double(time)).formatted())")
                        }
                    }
                    Button("Save schedule") { confirming = true }.buttonStyle(AppButtonStyle())
                        .disabled(!current.enabled && !intervals.isEmpty)
                } else { Text("Manual refresh · Scheduling is paused.").foregroundStyle(Palette.secondary) }
                HStack {
                    ForEach(lanes, id: \.self) { lane in
                        Button(label(lane) + " · " + String(cost(lane))) {
                            store.requestedSection = lane
                            store.confirmResearch = true
                        }.buttonStyle(AppButtonStyle()).help("Refresh " + label(lane))
                    }
                }
            }
            if busy { ProgressView().controlSize(.small) }
            if let message {
                Text(message).foregroundStyle(Palette.secondary)
                Button("Reload") { Task { await load(save: false) } }.buttonStyle(.link)
            }
        }.font(AppFont.ui(13)).disabled(busy)
            .task(id: id) { await load(save: false) }
            .alert("Save this schedule?", isPresented: $confirming) {
                Button("Cancel", role: .cancel) {}
                Button("Save") { Task { await load(save: true) } }
            } message: {
                Text(intervals.isEmpty ? "Automatic research will stop." :
                        "Allow up to \(intervals.keys.reduce(0) { $0 + cost($1) }) credits when all selected sections are due. " +
                        (purchased ? "Purchased credits may be used." : "Only included credits will be used."))
            }
    }

    private func load(save: Bool, activate: Bool = false) async {
        busy = true
        defer { busy = false }
        do {
            if activate { try await ResearchClient().chooseActiveProject(id) }
            let result = try await ResearchClient().schedule(id, settings: save ?
                .init(intervals: intervals, timezone: timezone, purchased: !intervals.isEmpty && purchased) : nil)
            current = result
            message = nil
            mode = result.intervals.isEmpty ? "Manual" : result.intervals["all"] != nil ? "Together" : "Individually"
            purchased = result.purchased
            if !result.intervals.isEmpty {
                for key in lanes + ["all"] { days[key] = result.intervals[key] ?? (key == "all" ? 7 : 0) }
            }
        } catch { if !Task.isCancelled { message = error.localizedDescription } }
    }
}
