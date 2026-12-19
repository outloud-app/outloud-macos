import AppKit
import SwiftUI

struct NativePanelSurface: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var blending: NSVisualEffectView.BlendingMode = .withinWindow
    var body: some View {
        if reduceTransparency {
            Color(nsColor: .windowBackgroundColor)
        } else {
            WelcomeWindowSurface(blending: blending)
                .background(.regularMaterial)
        }
    }
}

struct ProjectPreparationView: View {
    @Bindable var store: WorkspaceStore
    private var error: String? {
        store.preparingProjectID.flatMap { store.researchErrors[$0] }?
            .replacingOccurrences(of: #" Your project (?:is|and available results are) saved\."#,
                                  with: "", options: .regularExpression)
    }

    var body: some View {
        PreparationPanel(project: store.project, milestones: store.preparationMilestones,
                         ready: store.preparationReady, error: error, backLabel: "Back to setup",
                         back: { store.returnToProjectSetup() }, retry: { store.refreshResearch() },
                         open: { store.openPreparedProject() })
    }
}

struct PreparationPanel: View {
    let project: Project?
    let milestones: [String: String]
    let ready: Bool
    let error: String?
    let backLabel: String
    let back: () -> Void
    let retry: () -> Void
    let open: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private let accent = Color(hex: 0x7BDFC4)
    private let graphite = Color(hex: 0x252528)
    private let finishingSweepDuration = 0.64

    private var stage: Stage {
        let states = milestones
        if ready || states["organization"] == "active" || states["organization"] == "complete" { return .opening }
        if states["product"] == "complete" && states["audience"] == "complete" { return .preparing }
        return .reading
    }

    private enum Stage: Hashable {
        case reading, preparing, opening

        var title: String {
            switch self {
            case .reading: "Reading your project"
            case .preparing: "Preparing your workspace"
            case .opening: "Opening your workspace"
            }
        }

        var subtitle: String {
            switch self {
            case .reading: "Using the details you entered"
            case .preparing: "Getting the first results ready"
            case .opening: "Finishing the setup"
            }
        }
    }

    private var confirmedParticles: Double {
        if error != nil { return 0 }
        if ready { return Double(PreparationRing.particleCount) }
        switch stage {
        case .reading: return 4
        case .preparing:
            let settled = ResearchSection.allCases.filter {
                ["complete", "partial", "failed"].contains(milestones[$0.rawValue] ?? "")
            }.count
            return Double(19 + 6 * settled)
        case .opening: return 38
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            centerpiece.padding(.bottom, 20)

            if let error {
                statusLabel(title: "Couldn’t finish setup", subtitle: error)
                    .accessibilityElement(children: .combine)
                HStack(spacing: 10) {
                    Button("Save and open") { open() }.buttonStyle(.bordered)
                    Button("Try again") { retry() }.buttonStyle(.borderedProminent)
                }.padding(.top, 16)
            } else {
                progressStatus
                TimelineView(.animation(minimumInterval: 1 / 24, paused: reduceMotion)) { tick in
                    skeleton(at: reduceMotion ? 0 : tick.date.timeIntervalSinceReferenceDate)
                }.frame(maxWidth: 368).padding(.top, 34)
            }
        }
        .padding(.horizontal, 28).padding(.top, 137)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            ZStack {
                if !reduceTransparency { NativePanelSurface(blending: .behindWindow) }
                graphite.opacity(reduceTransparency ? 1 : 0.95)
                RadialGradient(colors: [.white.opacity(0.064), .clear], center: .top,
                               startRadius: 5, endRadius: 270)
                RoundedRectangle(cornerRadius: WorkspaceWindowMode.panelCornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(0.125))
            }.ignoresSafeArea()
        }
        .overlay(alignment: .topLeading) {
            LauncherCloseButton(label: backLabel, action: back)
        }
        .ignoresSafeArea(.container, edges: .top)
        .environment(\.colorScheme, .dark)
        .task(id: ready) {
            guard ready else { return }
            if !reduceMotion {
                try? await Task.sleep(for: .seconds(finishingSweepDuration + 0.08))
            }
            while ProjectWindowMorph.isTransitioning && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(30))
            }
            guard !Task.isCancelled else { return }
            open()
        }
    }

    private var progressStatus: some View {
        let stage = stage
        let roll = AnyTransition.asymmetric(
            insertion: .move(edge: .bottom).combined(with: .opacity),
            removal: .move(edge: .top).combined(with: .opacity)
        )
        return ZStack {
            statusLabel(title: stage.title, subtitle: stage.subtitle)
                .id(stage)
                .transition(reduceMotion ? .identity : roll)
        }
        .frame(maxWidth: .infinity)
        .clipped()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.48), value: stage)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stage.title), \(stage.subtitle)")
        .accessibilityAddTraits([.isHeader, .updatesFrequently])
    }

    private func statusLabel(title: String, subtitle: String) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.system(size: 25, weight: .semibold)).tracking(-0.65)
                .foregroundStyle(Color(hex: 0xF5F5F7)).accessibilityAddTraits(.isHeader)
            Text(subtitle).font(.system(size: 15))
                .foregroundStyle(Color(hex: 0xB1B1B9)).lineLimit(4)
        }.multilineTextAlignment(.center)
    }

    private var centerpiece: some View {
        let paused = reduceMotion || error != nil
        let particles = confirmedParticles
        return ZStack {
            RoundedRectangle(cornerRadius: 25, style: .continuous)
                .fill(.white.opacity(0.066))
                .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous).strokeBorder(.white.opacity(0.11)))
                .frame(width: 96, height: 96)
                .shadow(color: accent.opacity(0.12), radius: 16)
            if project?.iconData != nil || project?.iconURL != nil {
                ProjectIdentityIcon(project: project, size: 68)
            } else {
                Image(systemName: "sparkles").font(.system(size: 34, weight: .medium))
                    .foregroundStyle(accent)
            }
            PreparationRing(particles: particles, accent: accent, paused: paused)
                .animation(paused ? nil : .easeInOut(duration: ready ? finishingSweepDuration : 1.4),
                           value: particles)
        }.frame(width: 116, height: 116).accessibilityHidden(true)
    }

    private func skeleton(at time: TimeInterval) -> some View {
        let widths: [(CGFloat, CGFloat)] = [(144, 59), (110, 79), (164, 46)]
        return VStack(spacing: 9) {
            ForEach(widths.indices, id: \.self) { index in
                HStack(spacing: 12) {
                    Circle().frame(width: 20, height: 20)
                    Capsule().frame(width: widths[index].0, height: 8)
                    Capsule().frame(width: widths[index].1, height: 8)
                    Spacer(minLength: 0)
                }.foregroundStyle(.white.opacity(0.148)).padding(.horizontal, 14).frame(height: 40)
                    .background(.white.opacity(0.048))
                    .overlay {
                        if time != 0 {
                            GeometryReader { geometry in
                                let phase = (time + Double(2 - index) * 0.26).truncatingRemainder(dividingBy: 2.4) / 2.4
                                LinearGradient(colors: [.clear, .white.opacity(0.055), .clear],
                                               startPoint: .leading, endPoint: .trailing)
                                    .frame(width: geometry.size.width * 0.7)
                                    .offset(x: geometry.size.width * (phase * 1.7 - 0.7))
                            }
                        }
                    }.clipShape(RoundedRectangle(cornerRadius: 11))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct PreparationRing: View, Animatable {
    static let particleCount = 40
    var particles: Double
    let accent: Color
    let paused: Bool

    var animatableData: Double {
        get { particles }
        set { particles = newValue }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: paused)) { tick in
            let pulse = paused ? 0.5 : 0.55 + 0.45 * sin(tick.date.timeIntervalSinceReferenceDate * 3.4)
            Canvas { context, _ in
                for (index, point) in Self.particlePositions.enumerated() {
                    let fill = min(1, max(0, particles - Double(index)))
                    let distance = abs(particles - (Double(index) + 0.5))
                    let leading = fill * max(0, 1 - distance / 3)
                    let radius = 2 + leading * (0.4 + 0.75 * pulse)
                    let dot = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius,
                                                    width: radius * 2, height: radius * 2))
                    if leading > 0 {
                        context.drawLayer { glow in
                            glow.addFilter(.blur(radius: 3))
                            glow.fill(dot, with: .color(accent.opacity(leading * 0.66 * pulse)))
                        }
                    }
                    context.fill(dot, with: .color(.white.opacity(0.16 * (1 - fill))))
                    context.fill(dot, with: .color(accent.opacity(0.60 * fill + (0.15 + 0.22 * pulse) * leading)))
                }
            }
        }.frame(width: 116, height: 116)
    }

    private static let particlePositions: [CGPoint] = {
        var outline = Path()
        outline.move(to: CGPoint(x: 58, y: 3))
        outline.addArc(tangent1End: CGPoint(x: 113, y: 3), tangent2End: CGPoint(x: 113, y: 113), radius: 30)
        outline.addArc(tangent1End: CGPoint(x: 113, y: 113), tangent2End: CGPoint(x: 3, y: 113), radius: 30)
        outline.addArc(tangent1End: CGPoint(x: 3, y: 113), tangent2End: CGPoint(x: 3, y: 3), radius: 30)
        outline.addArc(tangent1End: CGPoint(x: 3, y: 3), tangent2End: CGPoint(x: 58, y: 3), radius: 30)
        outline.addLine(to: CGPoint(x: 58, y: 3))
        return (0..<particleCount).compactMap { index in
            let start = CGFloat(index) / CGFloat(particleCount)
            return outline.trimmedPath(from: start, to: start + 0.001).currentPoint
        }
    }()
}
