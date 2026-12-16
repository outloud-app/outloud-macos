import SwiftUI

struct UsageSettings: View {
    let usage: ResearchClient.ResearchUsage
    let buy: () -> Void
    private var activity: [ResearchClient.ResearchUsage.Activity] { usage.activity ?? [] }
    private func total(_ rows: [ResearchClient.ResearchUsage.Activity]) -> String {
        (-rows.reduce(0) { $0 + $1.amount }).formatted()
    }
    var body: some View {
        VStack(spacing: 18) {
            SettingsPanel("Available credits", "circle.hexagongrid") {
                HStack {
                    Text(usage.available.formatted()).font(AppFont.ui(38, weight: .semibold)).tracking(-1.2)
                    Spacer()
                    Button("Buy credits", action: buy).buttonStyle(AppButtonStyle(primary: true))
                }
                ProgressView(value: Double(usage.included ?? 0), total: Double(max(1, usage.allowance ?? 1))).tint(Palette.mint)
                SettingValue("Included this cycle", "\((usage.included ?? 0).formatted()) of \((usage.allowance ?? 0).formatted())")
                SettingValue("Purchased · rolls over", (usage.purchased ?? 0).formatted())
                SettingValue("Reserved for pending research", (usage.held ?? 0).formatted())
                Divider()
                SettingValue("Next reset", usage.resetLabel)
            }
            SettingsPanel("This cycle", "chart.bar") {
                SettingValue("Credits used", (usage.spent ?? 0).formatted())
                SettingValue("Manual research", total(activity.filter { $0.scheduled != true }))
                SettingValue("Scheduled research", total(activity.filter { $0.scheduled == true }))
                SettingValue("Scheduled before reset", (usage.until_reset ?? 0).formatted())
                SettingValue("Next 30 days · estimate", (usage.month ?? 0).formatted())
                Divider()
                ForEach(ResearchSection.allCases, id: \.self) { lane in
                    SettingValue(lane.title, total(activity.filter { $0.lane == lane.rawValue }))
                }
                ForEach(Set(activity.map(\.project)).sorted(), id: \.self) { project in
                    let matches = activity.filter { $0.project == project }
                    SettingValue(matches.first?.name ?? "Project", total(matches))
                }
            }
            SettingsPanel("Research history", "clock") {
                if activity.isEmpty { Text("No research charges this cycle.").foregroundStyle(Palette.secondary) }
                ForEach(Array(activity.enumerated()), id: \.offset) { _, item in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text((item.name ?? "Project") + " · " + (ResearchSection(rawValue: item.lane)?.title ?? "Research"))
                            Text((item.scheduled == true ? "Scheduled" : "Manual") + " · " + Date(timeIntervalSince1970: Double(item.recorded)).formatted())
                                .font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
                        }
                        Spacer()
                        Text(item.amount.formatted()).monospacedDigit()
                    }
                }
            }
        }
    }
}
