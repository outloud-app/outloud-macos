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
    @Environment(\.colorScheme) private var scheme

    private var error: String? {
        store.preparingProjectID.flatMap { store.researchErrors[$0] }
    }

    private var projectName: String {
        guard let name = store.project?.name else { return "Your project" }
        let short = name.components(separatedBy: " – ").first ?? name
        return short.hasSuffix(" app") ? String(short.dropLast(4)) : short
    }

    private var stage: Int {
        let states = store.preparationMilestones
        if let organization = states["organization"], ["active", "complete"].contains(organization) { return 2 }
        return states["product"] == "complete" && states["audience"] == "complete" ? 1 : 0
    }

    private var status: String {
        if error != nil { return "Setup paused" }
        return ["Setting things up", "Getting everything ready", "Opening your workspace"][stage]
    }

    private var accent: Color { scheme == .dark ? Color(hex: 0xCDB9FF) : Color(hex: 0x7254AC) }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 26)
            centerpiece.padding(.bottom, 21)
            Text(projectName).font(AppFont.ui(13, weight: .semibold)).foregroundStyle(accent)
                .lineLimit(1).padding(.bottom, 9)
            Text(error == nil ? "Making room for what’s next" : "Your project is saved")
                .font(AppFont.ui(25, weight: .semibold)).tracking(-0.85)
                .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
            Text(error ?? "Your workspace will open as soon as it’s ready.")
                .font(AppFont.ui(14)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
            Spacer(minLength: 26)
            HStack(spacing: 8) {
                Image(systemName: error == nil ? "circle.fill" : "exclamationmark.circle")
                    .font(.system(size: error == nil ? 6 : 13, weight: .medium))
                    .foregroundStyle(error == nil ? accent : .orange)
                    .accessibilityHidden(true)
                Text(status).font(AppFont.ui(13, weight: .medium)).foregroundStyle(.primary)
            }.padding(.horizontal, 14).padding(.vertical, 8)
                .background(.primary.opacity(0.055), in: Capsule())
                .overlay(Capsule().strokeBorder(.primary.opacity(0.075)))
                .accessibilityAddTraits(.updatesFrequently)
            if error != nil {
                HStack(spacing: 14) {
                    Button("Open project") { store.skipPreparation() }.buttonStyle(.bordered)
                    Button("Try again") { store.refreshResearch() }.buttonStyle(.borderedProminent)
                }.controlSize(.regular).padding(.top, 14)
            }
            Spacer(minLength: 23)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.primary)
        .background {
            ZStack {
                NativePanelSurface(blending: .behindWindow)
                if !reduceTransparency {
                    (scheme == .dark ? Color(hex: 0x201B2A).opacity(0.64) : Color(hex: 0xF7F1FD).opacity(0.5))
                }
            }.ignoresSafeArea()
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: stage)
    }

    private var centerpiece: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [accent.opacity(0.29), accent.opacity(0.085), .clear],
                                        center: .center, startRadius: 26, endRadius: 83))
                .frame(width: 172, height: 172)
            Circle().strokeBorder(.primary.opacity(0.10), lineWidth: 1.5).frame(width: 111, height: 111)
            Circle()
                .trim(from: 0, to: error != nil ? 0.24 : [0.24, 0.55, 0.88][stage])
                .stroke(AngularGradient(colors: [accent, accent.opacity(0.48), accent], center: .center),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90)).frame(width: 109, height: 109)
            if error == nil && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1 / 24)) { context in
                    let rotation = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4) * 90
                    Circle().trim(from: 0, to: 0.065).stroke(accent.opacity(0.35), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(rotation)).frame(width: 122, height: 122)
                }
            }
            ProjectIdentityIcon(project: store.project, size: 68)
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.13)))
                .shadow(color: .black.opacity(scheme == .dark ? 0.38 : 0.14), radius: 10, x: 0, y: 5)
        }.frame(width: 145, height: 145).accessibilityHidden(true)
    }
}
