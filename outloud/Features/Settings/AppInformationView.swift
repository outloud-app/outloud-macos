import SwiftUI

struct AppInformationView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Outloud").font(AppFont.ui(23, weight: .semibold))
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—") · Build \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—")")
                .font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
            Divider()
            Link("Contact support", destination: SupportLinks.contact)
            Link("Send feedback", destination: SupportLinks.feedback)
            Link("Outloud website", destination: URL(string: "https://tryoutloud.xyz/")!)
            Link("Terms of Service", destination: URL(string: "https://tryoutloud.xyz/terms/")!)
            Link("Refunds and cancellations", destination: URL(string: "https://tryoutloud.xyz/refunds/")!)
            Link("Privacy policy", destination: URL(string: "https://tryoutloud.xyz/privacy/")!)
            Divider()
            Text("Developed by Jimmy Wire").font(AppFont.ui(14, weight: .medium))
            Text("Outloud uses Lottie for animation and Sparkle for updates.").foregroundStyle(Palette.secondary)
            #if DEBUG
            Text("Development build · Automatic updates are off.").font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
            #else
            Button("Check for Updates…") { AppUpdater.shared.check() }.buttonStyle(.link)
            #endif
        }.font(AppFont.ui(13))
    }
}
