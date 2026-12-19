import SwiftUI

/// Only render non-interactive placeholders. Real posts never reach an unauthenticated client.
struct LockedWorkspace: View {
    let project: Project
    @Binding var preparing: Bool
    let activate: (Bool) -> Void
    let purchase: () -> Void
    let close: () -> Void
    @State private var summary: ResearchClient.LockedSummary?
    @State private var error: String?
    @State private var retry = 0
    @State private var milestones = [String: String]()
    var body: some View {
        Group {
            if preparing {
                PreparationPanel(project: project, milestones: milestones, ready: summary != nil,
                                 error: error, backLabel: "Back to projects", back: close,
                                 retry: { retry += 1 }, open: {
                    ProjectWindowMorph.prepareWorkspace()
                    preparing = false
                    if summary != nil { SetupFeedback.complete() }
                })
            } else {
                ContentView(locked: project, close: close, prompt: AnyView(prompt))
                    .environment(\.colorScheme, .light)
            }
        }
        .task(id: retry) { await prepare() }
    }

    private var prompt: some View {
        VStack(spacing: 17) {
            Image(systemName: "lock.fill").font(.title2)
            if let error {
                Text(error).multilineTextAlignment(.center)
                Button("Try again") { retry += 1 }
            } else if let summary {
                Text(!summary.sections.isEmpty ? "Your research is ready" : "No qualifying sections yet").font(AppFont.ui(21, weight: .semibold))
                if !summary.sections.isEmpty { Text("Activate your license to see your results. No credits will be used.") }
            } else { ProgressView("Researching " + project.name) }
            HStack {
                Button("Enter license") { activate(summary?.sections.isEmpty == false) }.buttonStyle(AppButtonStyle())
                Button("Purchase", action: purchase).buttonStyle(AppButtonStyle(primary: true))
            }
        }.multilineTextAlignment(.center).padding(32).frame(width: 420).background(Palette.background, in: RoundedRectangle(cornerRadius: 22)).shadow(color: .black.opacity(0.1),radius: 22)
    }

    private func prepare() async {
        error = nil
        milestones = [:]
        let license = LicenseController.shared
        do {
            let client = try ResearchClient()
            let proof = license.previewProof(for: project.id) ?? (UUID().uuidString + UUID().uuidString)
            try license.keepPreview(proof, for: project.id)
            var report: ResearchClient.LockedSummary
            if let saved = try? await client.lockedSummary(proof), saved.status != "pending" {
                report = saved
            } else {
                try await client.registerPreview(proof, installation: license.deviceID)
                report = try await client.lockedSummary(proof, start: project)
            }
            while ["pending","running"].contains(report.status) {
                milestones = report.milestones ?? [:]
                try await Task.sleep(for: .seconds(3))
                report = try await client.lockedSummary(proof)
            }
            try Task.checkCancellation()
            guard ["complete", "partial"].contains(report.status), !report.sections.isEmpty else {
                error = "No qualifying results were found. Your project is saved."
                return
            }
            summary = report
        } catch {
            if !Task.isCancelled { self.error = "Your project is saved. The research preview is unavailable. Activate your license to continue." }
        }
    }
}
