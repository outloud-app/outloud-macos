import SwiftUI

struct AppInformationView: View {
    var compact = false
    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—" }
    private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—" }
    private let site = URL(string: "https://tryoutloud.xyz/")!

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 14 : 24) {
            HStack(spacing: 16) {
                Image("OutloudMascot").resizable().scaledToFill().frame(width: 54, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 5) {
                    Text("Outloud").font(AppFont.ui(20, weight: .semibold))
                    Text("Version \(version) · Build \(build)").font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
                }
                Spacer()
                if !compact { SettingsAction("Visit website", destination: site) }
            }
            if compact {
                SettingsAction("Visit website", destination: site)
                support
                Divider()
                policies
            } else {
                SettingsSection("Support") { support }
                SettingsSection("Policies") { policies }
            }
            #if DEBUG
            Label("Automatic updates are off in this build.", systemImage: "arrow.triangle.2.circlepath")
                .font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
            #else
            Button("Check for Updates…") { AppUpdater.shared.check() }.buttonStyle(AppButtonStyle())
            #endif
            Text("Developed by Jimmy Wire · Built with Lottie and Sparkle")
                .font(AppFont.ui(12)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var support: some View {
        Group {
            SettingsLinkRow("Contact support", symbol: "envelope", destination: SupportLinks.contact)
            Divider()
            SettingsLinkRow("Send feedback", symbol: "bubble.left", destination: SupportLinks.feedback)
        }
    }

    private var policies: some View {
        Group {
            SettingsLinkRow("Terms of service", symbol: "doc.text", destination: site.appending(path: "terms/"))
            Divider()
            SettingsLinkRow("Refunds and cancellations", symbol: "arrow.uturn.backward", destination: site.appending(path: "refunds/"))
            Divider()
            SettingsLinkRow("Privacy policy", symbol: "hand.raised", destination: site.appending(path: "privacy/"))
        }
    }
}
