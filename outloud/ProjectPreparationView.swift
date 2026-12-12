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

    private let steps = [
        ("product", "Understanding your product"),
        ("audience", "Identifying your audience"),
        ("conversations", "Discovering relevant conversations"),
        ("competitors", "Exploring competitor content"),
        ("for_you", "Finding creative inspiration"),
        ("organization", "Organizing your workspace")
    ]

    private var error: String? {
        store.preparingProjectID.flatMap { store.researchErrors[$0] }
    }

    var body: some View {
        VStack(spacing: 19) {
            Spacer(minLength: 14)
            ZStack {
                Circle().strokeBorder(.primary.opacity(0.12), lineWidth: 2).frame(width: 108, height: 108)
                ProjectIdentityIcon(project: store.project, size: 68)
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    let start = Double(index) / Double(steps.count)
                    let end = Double(index + 1) / Double(steps.count) - 0.019
                    Circle().trim(from: start, to: end)
                        .stroke(segmentColor(state(step.0)), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .rotationEffect(.degrees(-90 + 3.5))
                        .frame(width: 108, height: 108)
                }
            }
            .accessibilityHidden(true)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: store.preparationMilestones)

            VStack(spacing: 7) {
                Text(error == nil ? "Preparing your workspace" : "Your project is saved")
                    .font(AppFont.ui(25, weight: .semibold)).tracking(-0.7)
                    .accessibilityAddTraits(.isHeader)
                Text(error ?? "Getting to know \(store.project?.name ?? "your product") and finding what matters.")
                    .font(AppFont.ui(12)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(spacing: 11) {
                        indicator(state(step.0))
                        Text(step.1).font(AppFont.ui(12, weight: state(step.0) == "active" ? .semibold : .medium))
                        Spacer(minLength: 4)
                    }
                    .padding(.horizontal, 13).frame(height: 34)
                    .background(state(step.0) == "active" ? Palette.mint.opacity(0.10) : .clear)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(step.1)
                    .accessibilityValue(state(step.0).capitalized)
                    if index < steps.count - 1 { Divider().padding(.horizontal, 13) }
                }
            }
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.08)))
            if error != nil {
                HStack(spacing: 14) {
                    Button("Open project") { store.skipPreparation() }.buttonStyle(.bordered)
                    Button("Try again") { store.refreshResearch() }.buttonStyle(.borderedProminent)
                }.controlSize(.regular)
            }
            Spacer(minLength: 12)
        }
        .padding(.horizontal, 34)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.primary)
        .background { NativePanelSurface(blending: .behindWindow).ignoresSafeArea() }
    }

    private func state(_ key: String) -> String {
        store.preparationMilestones[key] ?? "pending"
    }

    private func segmentColor(_ state: String) -> Color {
        switch state {
        case "complete": Palette.mint
        case "active": Palette.mint.opacity(0.48)
        case "partial", "failed": .orange.opacity(0.75)
        default: .clear
        }
    }

    @ViewBuilder private func indicator(_ state: String) -> some View {
        Group {
            switch state {
            case "complete":
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.mint)
            case "partial":
                Image(systemName: "circle.lefthalf.filled").foregroundStyle(.orange)
            case "failed":
                Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
            case "active" where !reduceMotion:
                ProgressView().controlSize(.small).scaleEffect(0.72)
            case "active":
                Image(systemName: "circle.dotted").foregroundStyle(Palette.mint)
            default:
                Image(systemName: "circle").foregroundStyle(.tertiary)
            }
        }.frame(width: 15, height: 15).accessibilityHidden(true)
    }
}
