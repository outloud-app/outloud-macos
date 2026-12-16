import SwiftUI

struct ProjectResearchControls: View {
    let store: WorkspaceStore
    let id: String
    var settings = false
    @State private var proposed: ResearchClient.Schedule?
    @State private var paused = false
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
        VStack(alignment: .leading, spacing: 19) {
            Divider()
            HStack {
                Text("Refresh").font(AppFont.ui(16, weight: .semibold))
                Spacer()
                Button("Usage") { store.openSettings(.usage) }.buttonStyle(.link)
            }
            if current == nil || current?.active == false {
                scheduleOptions.disabled(true)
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
                if let reason = current.reason { Text(reason).foregroundStyle(.orange) }
                if current.enabled || !current.intervals.isEmpty {
                    scheduleOptions
                    let forecast = proposed ?? current
                    HStack(spacing: 20) {
                        forecastValue("Before reset", forecast.until_reset)
                        forecastValue("Next 30 days", forecast.month)
                        Spacer()
                        Button("Save schedule") { confirming = true }.buttonStyle(AppButtonStyle(primary: true))
                            .disabled((!current.enabled && !intervals.isEmpty) || (mode != "Manual" && intervals.isEmpty))
                    }.padding(.vertical, 6)
                    if forecast.until_reset > current.included || forecast.month > current.allowance {
                        Label("These schedules may exceed your included credits.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    DisclosureGroup("Activity & limits") {
                        VStack(alignment: .leading, spacing: 12) {
                            if let last = current.last_success { SettingValue("Last successful research", Date(timeIntervalSince1970: Double(last)).formatted()) }
                            if current.paused == true { Text("Saved schedule paused") }
                            else {
                                ForEach(current.next_runs.keys.sorted(), id: \.self) { key in
                                    if let time = current.next_runs[key] {
                                        SettingValue("Next " + label(key), Date(timeIntervalSince1970: Double(time)).formatted())
                                    }
                                }
                            }
                            Text("All projects share credits. Estimates include every schedule. Viewing and Following are free. No automatic card charges.")
                                .fixedSize(horizontal: false, vertical: true)
                            Text("Time zone · " + timezone)
                        }.padding(.top, 12).foregroundStyle(Palette.secondary)
                    }
                } else {
                    scheduleOptions.disabled(true)
                    Text("Automatic research is unavailable. You can still refresh manually.").foregroundStyle(Palette.secondary)
                }
                if !settings { HStack {
                    ForEach(lanes, id: \.self) { lane in
                        Button(label(lane) + " · " + String(cost(lane))) {
                            store.requestedSection = lane
                            store.confirmResearch = true
                        }.buttonStyle(AppButtonStyle()).help("Refresh " + label(lane))
                    }
                }
            } }
            if busy { ProgressView().controlSize(.small) }
            if let message {
                Text(message).foregroundStyle(Palette.secondary)
                Button("Reload") { Task { await load(save: false) } }.buttonStyle(.link)
            }
        }.font(AppFont.ui(13)).disabled(busy)
            .task(id: String(describing: intervals.sorted { $0.key < $1.key }) + String(paused) + String(current != nil)) {
                proposed = nil
                guard let current, current.enabled, intervals != current.intervals || paused != (current.paused ?? false) else { return }
                do {
                    try await Task.sleep(for: .milliseconds(180))
                    let estimate = try await ResearchClient().schedule(id, settings: .init(intervals: intervals, timezone: timezone, purchased: purchased, paused: paused), estimate: true)
                    if !Task.isCancelled { proposed = estimate }
                } catch { if !Task.isCancelled { message = "Estimate unavailable. Showing saved usage." } }
            }
            .task(id: id) { if !id.isEmpty { await load(save: false) } }
            .alert("Save this schedule?", isPresented: $confirming) {
                Button("Cancel", role: .cancel) {}
                Button("Save") { Task { await load(save: true) } }
            } message: {
                Text(paused && !intervals.isEmpty ? "Automatic research will pause until you resume it." : intervals.isEmpty ? "Automatic research will stop." :
                        "Allow up to \(intervals.keys.reduce(0) { $0 + cost($1) }) credits when all selected sections are due. " +
                        (purchased ? "Purchased credits may be used." : "Only included credits will be used."))
            }
    }

    @ViewBuilder private var scheduleOptions: some View {
        Picker("Refresh", selection: $mode) {
            ForEach(["Manual", "Together", "Individually"], id: \.self) { Text($0) }
        }.pickerStyle(.segmented).labelsHidden()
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
            Divider()
            Toggle("Use purchased credits when needed", isOn: $purchased).toggleStyle(.switch)
            Toggle("Pause schedule", isOn: $paused).toggleStyle(.switch)
        }
    }

    private func forecastValue(_ label: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).foregroundStyle(Palette.secondary)
            Text(value.formatted() + " credits").font(AppFont.ui(16, weight: .semibold))
        }
    }

    private func load(save: Bool, activate: Bool = false) async {
        guard !id.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            if activate { try await ResearchClient().chooseActiveProject(id) }
            let result = try await ResearchClient().schedule(id, settings: save ?
                .init(intervals: intervals, timezone: timezone, purchased: !intervals.isEmpty && purchased, paused: paused) : nil)
            proposed = nil
            current = result
            message = nil
            mode = result.intervals.isEmpty ? "Manual" : result.intervals["all"] != nil ? "Together" : "Individually"
            purchased = result.purchased
            paused = result.paused ?? false
            if !result.intervals.isEmpty {
                for key in lanes + ["all"] { days[key] = result.intervals[key] ?? (key == "all" ? 7 : 0) }
            }
        } catch { if !Task.isCancelled { message = error.localizedDescription } }
    }
}
