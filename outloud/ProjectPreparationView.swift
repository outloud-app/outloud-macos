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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private let accent = Color(hex: 0x7BDFC4)
    private let graphite = Color(hex: 0x252528)

    private var error: String? {
        store.preparingProjectID.flatMap { store.researchErrors[$0] }
    }

    private var stage: Stage {
        let states = store.preparationMilestones
        if states["organization"] == "active" || states["organization"] == "complete" { return .opening }
        if states["product"] == "complete" && states["audience"] == "complete" { return .preparing }
        return .reading
    }

    private enum Stage: Equatable {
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

        var completedParticles: Int {
            switch self {
            case .reading: 4
            case .preparing: 19
            case .opening: 39
            }
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: reduceMotion || error != nil)) { tick in
            let time = reduceMotion || error != nil ? 0 : tick.date.timeIntervalSinceReferenceDate
            VStack(spacing: 0) {
                centerpiece(at: time).scaleEffect(1.15).frame(height: 117).padding(.bottom, 24)
                VStack(spacing: 3) {
                    Text(error == nil ? stage.title : "Your project is saved")
                        .font(AppFont.ui(24, weight: .semibold)).tracking(-0.3)
                        .foregroundStyle(Color(hex: 0xF5F5F7)).accessibilityAddTraits(.isHeader)
                    Text(error ?? stage.subtitle)
                        .font(AppFont.ui(15)).foregroundStyle(Color(hex: 0xB2B2BA)).lineLimit(4)
                }.multilineTextAlignment(.center)
                    .contentTransition(.opacity)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.updatesFrequently)
                if error == nil {
                    skeleton(at: time).frame(maxWidth: 350).padding(.top, 24)
                } else {
                    HStack(spacing: 10) {
                        Button("Open project") { store.skipPreparation() }.buttonStyle(.bordered)
                        Button("Try again") { store.refreshResearch() }.buttonStyle(.borderedProminent)
                    }.padding(.top, 16)
                }
            }.padding(.horizontal, 28)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            ZStack {
                if !reduceTransparency { NativePanelSurface(blending: .behindWindow) }
                graphite.opacity(reduceTransparency ? 1 : 0.95)
                RadialGradient(colors: [.white.opacity(0.085), .clear], center: .top,
                               startRadius: 5, endRadius: 170)
                RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.11))
            }.ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: stage)
    }

    private func centerpiece(at time: TimeInterval) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.white.opacity(0.065))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.10)))
                .frame(width: 84, height: 84)
                .shadow(color: accent.opacity(0.13), radius: 14)
            if store.project?.iconData != nil || store.project?.iconURL != nil {
                ProjectIdentityIcon(project: store.project, size: 60)
            } else {
                Image(systemName: "sparkles").font(.system(size: 34, weight: .medium))
                    .foregroundStyle(accent)
            }
            Canvas { context, _ in
                let count = error == nil ? stage.completedParticles : 0
                let pulse = time == 0 ? 0.5 : 0.55 + 0.45 * sin(time * 3.4)
                for (index, point) in Self.particlePositions.enumerated() {
                    let lit = index < count
                    let leading = lit && index >= count - 3
                    let radius: CGFloat = leading ? 2.4 + 0.75 * pulse : 2
                    let dot = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius,
                                                    width: radius * 2, height: radius * 2))
                    if leading {
                        context.drawLayer { glow in
                            glow.addFilter(.blur(radius: 3))
                            glow.fill(dot, with: .color(accent.opacity(0.66 * pulse)))
                        }
                    }
                    context.fill(dot, with: .color(lit ? accent.opacity(leading ? 0.75 + 0.22 * pulse : 0.60)
                                                        : .white.opacity(0.16)))
                }
            }.frame(width: 102, height: 102)
        }.frame(width: 102, height: 102).accessibilityHidden(true)
    }

    private func skeleton(at time: TimeInterval) -> some View {
        let widths: [(CGFloat, CGFloat)] = [(96, 44), (78, 56), (110, 36)]
        return VStack(spacing: 8) {
            ForEach(widths.indices, id: \.self) { index in
                HStack(spacing: 10) {
                    Circle().frame(width: 14, height: 14)
                    Capsule().frame(width: widths[index].0, height: 6)
                    Capsule().frame(width: widths[index].1, height: 6)
                    Spacer(minLength: 0)
                }.foregroundStyle(.white.opacity(0.145)).padding(.horizontal, 10).frame(height: 32)
                    .background(.white.opacity(0.05))
                    .overlay {
                        if time != 0 {
                            GeometryReader { geometry in
                                let phase = (time + Double(2 - index) * 0.26).truncatingRemainder(dividingBy: 2.4) / 2.4
                                LinearGradient(colors: [.clear, .white.opacity(0.08), .clear],
                                               startPoint: .leading, endPoint: .trailing)
                                    .frame(width: geometry.size.width * 0.7)
                                    .offset(x: geometry.size.width * (phase * 1.7 - 0.7))
                            }
                        }
                    }.clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }

    private static let particlePositions: [CGPoint] = {
        var outline = Path()
        outline.move(to: CGPoint(x: 51, y: 3))
        outline.addArc(tangent1End: CGPoint(x: 99, y: 3), tangent2End: CGPoint(x: 99, y: 99), radius: 27)
        outline.addArc(tangent1End: CGPoint(x: 99, y: 99), tangent2End: CGPoint(x: 3, y: 99), radius: 27)
        outline.addArc(tangent1End: CGPoint(x: 3, y: 99), tangent2End: CGPoint(x: 3, y: 3), radius: 27)
        outline.addArc(tangent1End: CGPoint(x: 3, y: 3), tangent2End: CGPoint(x: 51, y: 3), radius: 27)
        outline.addLine(to: CGPoint(x: 51, y: 3))
        return (0..<40).compactMap { index in
            let start = CGFloat(index) / 40
            return outline.trimmedPath(from: start, to: start + 0.001).currentPoint
        }
    }()
}
