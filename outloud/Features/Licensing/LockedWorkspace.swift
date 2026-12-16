import SwiftUI

/// Only render non-interactive placeholders. Real posts never reach an unauthenticated client.
struct LockedWorkspace: View {
    let project: Project
    let activate: (Int) -> Void
    let purchase: () -> Void
    let close: () -> Void
    @State private var area = "Home"
    @State private var summary: ResearchClient.LockedSummary?
    @State private var error: String?
    @State private var retry = 0
    private let tabs = ["Home","Discover","Conversations","Following"]
    private let icons = ["house","sparkles","bubble.left.and.bubble.right","person.2"]
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 9) {
                Text(project.name).font(AppFont.ui(17, weight: .semibold)).padding(12)
                ForEach(tabs.indices, id: \.self) { i in
                    Button { area = tabs[i] } label: {
                        SidebarLabel(title: tabs[i], symbol: icons[i], selected: area == tabs[i])
                    }.buttonStyle(.plain)
                }
                Spacer()
                Button("Back to projects", action: close).buttonStyle(.plain).padding(12)
            }.padding(18).frame(width: 230)
            VStack(alignment: .leading, spacing: 24) {
                Text(area).font(AppFont.ui(30, weight: .semibold))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(),spacing: 20),count: area == "Conversations" ? 1 : 3),spacing: 20) {
                    ForEach(0..<12) { i in
                        VStack(alignment: .leading, spacing: 15) {
                            Circle().fill(Palette.mint.opacity(0.3)).frame(width: 32,height: 32)
                            Capsule().fill(Palette.text.opacity(0.32)).frame(height: 13)
                            Capsule().fill(Palette.secondary.opacity(0.3)).frame(height: 10).padding(.trailing, CGFloat(i % 3)*23)
                        }.padding(22).background(Palette.selected,in: RoundedRectangle(cornerRadius: 16))
                    }
                }.blur(radius: 10).accessibilityHidden(true).frame(maxHeight: .infinity, alignment: .top).clipped()
                    .overlay {
                        VStack(spacing: 17) {
                            Image(systemName: "lock.fill").font(.title2)
                            if let error {
                                Text(error).multilineTextAlignment(.center)
                                Button("Try again") { retry += 1 }
                            } else if let summary {
                                Text(summary.credits > 0 ? "Your research is ready" : "No qualifying sections yet").font(AppFont.ui(21, weight: .semibold))
                                if summary.credits > 0 { Text("Unlock with \(summary.credits) credits after activation.") }
                            } else { ProgressView("Researching " + project.name) }
                            HStack {
                                Button("Enter license") { activate(summary?.credits ?? 0) }.buttonStyle(AppButtonStyle())
                                Button("Purchase", action: purchase).buttonStyle(AppButtonStyle(primary: true))
                            }
                        }.padding(32).frame(width: 420).background(Palette.background, in: RoundedRectangle(cornerRadius: 22)).shadow(color: .black.opacity(0.1),radius: 22)
                    }
            }.padding(38).background(Palette.background,in: RoundedRectangle(cornerRadius: 18)).padding(10)
        }.padding(.top, 35).background(WorkspaceShellBackground()).foregroundStyle(Palette.text).preferredColorScheme(.light)
            .task(id: retry) { await prepare() }
    }

    private func prepare() async {
        error = nil
        let license = LicenseController.shared
        do {
            let client = try ResearchClient()
            let proof = license.previewProof(for: project.id) ?? (UUID().uuidString + UUID().uuidString)
            try license.keepPreview(proof, for: project.id)
            try await client.registerPreview(proof, installation: license.deviceID)
            var report = try await client.lockedSummary(proof, start: project)
            while ["pending","running"].contains(report.status) {
                try await Task.sleep(for: .seconds(3))
                report = try await client.lockedSummary(proof)
            }
            summary = report
        } catch {
            if !Task.isCancelled { self.error = "Your project is saved. The research preview is unavailable. Activate your license to continue." }
        }
    }
}
