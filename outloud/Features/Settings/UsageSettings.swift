import SwiftUI

struct UsageSettings: View {
    let usage: ResearchClient.ResearchUsage
    let buy: () -> Void
    @State private var byProject = false
    private typealias Activity = ResearchClient.ResearchUsage.Activity
    private var activity: [Activity] { usage.activity ?? [] }
    private func total(_ rows: [Activity]) -> Int { -rows.reduce(0) { $0 + $1.amount } }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Available credits").foregroundStyle(Palette.secondary)
                    Text(usage.available.formatted()).font(AppFont.ui(40, weight: .semibold)).tracking(-1.3)
                }
                Spacer()
                Button("Buy credits", action: buy).buttonStyle(AppButtonStyle(primary: true))
            }
            VStack(alignment: .leading, spacing: 15) {
                let included = usage.included ?? 0
                let allowance = usage.allowance ?? 0
                HStack {
                    SettingsGlyph(name: "calendar")
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Monthly credits").font(AppFont.ui(15, weight: .medium))
                        Text("Resets " + usage.resetLabel).font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
                    }
                    Spacer()
                    Text("\(included.formatted()) of \(allowance.formatted())").monospacedDigit()
                }
                meter(included, outOf: allowance, tint: Palette.mint)
                SettingValue("Purchased · rolls over", (usage.purchased ?? 0).formatted())
                SettingValue("Reserved for research", (usage.held ?? 0).formatted())
            }.padding(20).background(Palette.conversationPaper, in: RoundedRectangle(cornerRadius: 16))

            SettingsSection("This cycle") {
                HStack {
                    metric("Credits used", usage.spent ?? 0)
                    metric("Manual", total(activity.filter { $0.scheduled != true }))
                    metric("Scheduled", total(activity.filter { $0.scheduled == true }))
                }
                if !activity.isEmpty {
                    Picker("Group usage by", selection: $byProject) {
                        Text("Section").tag(false)
                        Text("Project").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 200)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                    if byProject {
                        ForEach(Set(activity.map(\.project)).sorted(), id: \.self) { project in
                            let matches = activity.filter { $0.project == project }
                            breakdown(matches.first?.name ?? "Project", matches, .indigo)
                        }
                    } else {
                        ForEach(ResearchSection.allCases, id: \.self) { lane in
                            breakdown(lane.title, activity.filter { $0.lane == lane.rawValue }, Palette.mint)
                        }
                    }
                }
            }
            SettingsSection("Scheduled research") {
                SettingValue("Before reset", (usage.until_reset ?? 0).formatted())
                SettingValue("Next 30 days · estimate", (usage.month ?? 0).formatted())
            }
            SettingsSection("Research history") {
                if activity.isEmpty { Text("No research charges this cycle.").foregroundStyle(Palette.secondary) }
                ForEach(Array(activity.enumerated()), id: \.offset) { _, item in
                    HStack(spacing: 12) {
                        let automatic = item.scheduled == true
                        SettingsGlyph(name: automatic ? "clock" : "arrow.clockwise", tint: automatic ? .indigo : Palette.mint)
                        VStack(alignment: .leading, spacing: 4) {
                            Text((item.name ?? "Project") + " · " + (ResearchSection(rawValue: item.lane)?.title ?? "Research"))
                            Text((automatic ? "Scheduled" : "Manual") + " · " + Date(timeIntervalSince1970: Double(item.recorded)).formatted())
                                .font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
                        }
                        Spacer()
                        Text(item.amount.formatted()).monospacedDigit()
                    }
                }
            }
        }
    }

    private func metric(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).foregroundStyle(Palette.secondary)
            Text(value.formatted()).font(AppFont.ui(23, weight: .semibold)).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func breakdown(_ title: String, _ rows: [Activity], _ tint: Color) -> some View {
        VStack(spacing: 7) {
            SettingValue(title, total(rows).formatted())
            meter(total(rows), outOf: total(activity), tint: tint)
        }
    }

    private func meter(_ value: Int, outOf total: Int, tint: Color) -> some View {
        GeometryReader { proxy in
            Capsule().fill(tint.opacity(0.12)).overlay(alignment: .leading) {
                Capsule().fill(tint).frame(width: proxy.size.width * min(1, max(0, CGFloat(value) / CGFloat(max(total, 1)))))
            }
        }.frame(height: 6).accessibilityHidden(true)
    }
}
