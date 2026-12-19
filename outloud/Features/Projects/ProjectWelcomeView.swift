import SwiftUI
import AppKit
import Lottie

struct ProjectWelcomeView: View {
    @Bindable var store: WorkspaceStore
    @AppStorage(LicenseEnvironment.previewPendingKey) private var previewID = ""
    @State private var previewOpen = false
    @State private var deletingProject: Project?
    @State private var confirmingDeletion = false
    @State private var deletionFailure: String?
    @State private var removing = false
    @State private var deletionName = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var expansion: Namespace.ID? = nil
    var lockedProject: Project? = nil
    var openPreview: (() -> Void)? = nil
    var activate: (() -> Void)? = nil
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.colorScheme) private var systemScheme
    private var recentProjects: some View {
            ScrollView {
                VStack(spacing: 2) {
                    if activate != nil {
                        if let lockedProject, let openPreview {
                        Button(action: openPreview) {
                            HStack(spacing: 12) {
                                ProjectIdentityIcon(project: lockedProject, size: 34, launcher: true)
                                Text(lockedProject.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                                Spacer()
                                Image(systemName: "lock.fill").foregroundStyle(.secondary)
                            }.padding(10).contentShape(Rectangle())
                        }.buttonStyle(RecentProjectButtonStyle())
                        } else {
                            Text("Activate your license to open your projects.").foregroundStyle(.secondary).padding()
                        }
                    } else {
                    ForEach(store.projects) { project in
                        RecentProjectRow(project: project, open: {
                            if previewID == project.id.uuidString {
                                previewOpen = true
                                return
                            }
                            ProjectWindowMorph.prepareWorkspace()
                            store.selectProject(project.id, settleWindow: true)
                            SetupFeedback.complete()
                        }, delete: {
                            if previewID == project.id.uuidString {
                                previewOpen = true
                                return
                            }
                            deletionName = ""; deletingProject = project
                            withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.72)) { confirmingDeletion = true }
                        }).transition(.asymmetric(insertion: .opacity, removal: .move(edge: .leading).combined(with: .opacity)))

                    }
                    if store.projects.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "folder").font(.system(size: 24, weight: .light))
                            Text("No recent projects").font(.system(size: 13))
                        }.foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 54)
                    }
                    }
                }.padding(6).animation(reduceMotion ? nil : .spring(response: 0.52, dampingFraction: 0.84), value: store.projects.map(\.id))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background((systemScheme == .dark ? Color.black.opacity(0.12) : Color.white.opacity(0.22)), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(systemScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.06)))
    }
    var body: some View {
        VStack(spacing: 0) {
            Image("OutloudMascot")
                .resizable().interpolation(.high).scaledToFill()
                .frame(width: 86, height: 86).scaleEffect(1.16)
                .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous)).padding(.top, 44)
            Text("Outloud").font(.system(size: 23, weight: .semibold)).padding(.top, 10)
            Group {
                if activate == nil && store.atProjectLimit {
                    Button { store.openSettings(.license) } label: {
                        Label("View plan", systemImage: "rectangle.stack.badge.person.crop")
                            .padding(.horizontal, 22).padding(.vertical, 5)
                    }.buttonStyle(.bordered).controlSize(.large)
                    .help("All project slots are in use. Remove a project or review your plan.")
                } else { newProject }
            }.onAppear { SetupFeedback.preload() }.background(ProjectCapsuleAnchor()).padding(.top, 28).padding(.bottom, 28)
            HStack {
                Text("Recent projects").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                if activate == nil, let limit = store.projectLimit {
                    Text("\(store.usedProjects) of \(limit) used")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                } else {
                Text("\(lockedProject == nil ? store.projects.count : 1)").font(.system(size: 11)).foregroundStyle(.tertiary)
                }
            }.padding(.horizontal, 4).padding(.bottom, 10)
            recentProjects
            HStack {
                if activate != nil {
                    Link("Support", destination: SupportLinks.contact).foregroundStyle(.secondary)
                } else {
                Button("Settings…") { store.openSettings() }.buttonStyle(.plain)
                Spacer()
                Link("Support", destination: SupportLinks.contact).foregroundStyle(.secondary)
                Spacer()
                if !previewID.isEmpty {
                    Button("Review preview…") { previewOpen = true }.buttonStyle(.link)
                    Spacer()
                }
                Button("Import project…") { store.chooseProjectArchive() }.disabled(store.atProjectLimit)
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }.font(.system(size: 11)).padding(.top, 18)
        }
        .task(id: store.projects.count) { if activate == nil { await store.refreshQuota() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if activate == nil { Task { await store.refreshQuota() } }
        }
        .sheet(isPresented: $previewOpen) { LockedResearchSheet(store: store, activated: true) }
        .padding(.horizontal, 40).padding(.bottom, 28)
        .frame(minWidth: 480, idealWidth: 520, maxWidth: .infinity, minHeight: 600, idealHeight: 650, maxHeight: .infinity)
        .background((systemScheme == .dark ? Color.black.opacity(0.42) : Color.white.opacity(0.06)).ignoresSafeArea())
        .background {
            if #available(macOS 15.0, *) { Color.clear }
            else { WelcomeWindowSurface().ignoresSafeArea() }
        }
        .overlay(alignment: .topLeading) {
            LauncherCloseButton(label: "Close Window") { dismissWindow(id: "workspace") }
        }
        .ignoresSafeArea(.container, edges: .top)
        .overlay {
            if confirmingDeletion, let project = deletingProject {
                ProjectDeletionConfirmation(project: project, cancel: {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { confirmingDeletion = false }
                }) { typedName in
                    guard typedName == project.name else { return }
                    guard !removing else { return }
                    removing = true
                    Task {
                        defer { removing = false }
                        do {
                            if let id = project.remoteResearchID {
                                try await ResearchClient().delete(id, name: project.name)
                            }
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                                confirmingDeletion = false
                                _ = store.deleteProject(project.id, confirmedName: typedName)
                                deletingProject = nil
                            }
                        } catch { deletionFailure = error.localizedDescription }
                    }
                }.disabled(removing).overlay { if removing { ProgressView("Deleting project…") } }
                    .alert("Project kept", isPresented: Binding(get: { deletionFailure != nil }, set: { if !$0 { deletionFailure = nil } })) {
                        Button("OK") { deletionFailure = nil }
                    } message: { Text(deletionFailure ?? "") }
                    .transition(.opacity)
            }
        }

    }

    @ViewBuilder private var newProject: some View {
        if #available(macOS 26.0, *) {
            Button { if let activate { activate() } else { store.beginProjectCreation() }; SetupFeedback.selection() } label: {
                Label(activate == nil ? "New Project" : "Activate license", systemImage: activate == nil ? "plus" : "key.fill").font(.system(size: 13, weight: .medium)).foregroundStyle(.primary)
                    .padding(.horizontal, 26).padding(.vertical, 5)
            }.buttonStyle(.glass).controlSize(.large)
        } else {
            Button { if let activate { activate() } else { store.beginProjectCreation() }; SetupFeedback.selection() } label: {
                Label(activate == nil ? "New Project" : "Activate license", systemImage: activate == nil ? "plus" : "key.fill").font(.system(size: 13, weight: .medium)).foregroundStyle(.primary)
                    .padding(.horizontal, 26).padding(.vertical, 5)
            }.buttonStyle(.bordered).controlSize(.large)
        }
    }
}

private struct RecentProjectButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RecentProjectHighlight(pressed: configuration.isPressed) { configuration.label }
    }
}
private struct RecentProjectHighlight<Content: View>: View {
    var pressed: Bool
    @ViewBuilder var content: Content
    @State private var hovered = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        content.background((scheme == .dark ? Color.white : Color.black).opacity(pressed ? 0.13 : hovered ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 10))
            .onHover { hovered = $0 }.animation(.easeOut(duration: 0.16), value: hovered)
    }
}

/// Uses Window Server vibrancy, so the desktop behind the window actually shows through.
private struct ProjectCapsuleAnchor: NSViewRepresentable {
    final class Anchor: NSView {
        override func layout() {
            super.layout()
            guard let window, bounds.width > 0 else { return }
            ProjectWindowMorph.anchor = self
            ProjectWindowMorph.sourceWindow = window
            ProjectWindowMorph.capsule = window.convertToScreen(convert(bounds, to: nil))
        }
    }
    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) { view.needsLayout = true }
}

private struct RecentProjectRow: View {
    let project: Project
    let open: () -> Void
    let delete: () -> Void
    @State private var hovering = false
    @State private var reveal: CGFloat = 0
    @State private var travel: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZStack(alignment: .trailing) {
            Button(role: .destructive, action: delete) {
                Image(systemName: "trash").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                    .frame(width: max(64, reveal - 12), height: 46)
                    .background(LinearGradient(colors: [Color(red: 0.91, green: 0.24, blue: 0.3), Color(red: 0.63, green: 0.06, blue: 0.16)], startPoint: .topLeading, endPoint: .bottomTrailing), in: Capsule())
                    .shadow(color: .red.opacity(0.22), radius: 7, y: 2)
            }.buttonStyle(FluidPressStyle()).padding(.trailing, 5).opacity(min(1, Double(reveal / 76))).allowsHitTesting(reveal > 30)
                .accessibilityLabel("Delete \(project.name)").accessibilityHidden(reveal < 30)
            Button(action: { if reveal > 0 { withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.7)) { reveal = 0; travel = 0 } } else { open() } }) {
                HStack(spacing: 12) {
                    ProjectIdentityIcon(project: project, size: 34, launcher: true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(project.name).font(.system(size: 14, weight: .medium)).foregroundStyle(.primary).lineLimit(1)
                        Text(project.productPlatform ?? "App").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary)
                }.padding(.horizontal, 12).padding(.vertical, 10).contentShape(Rectangle())
                    .background(reveal > 0 ? Color(nsColor: .windowBackgroundColor) : .clear, in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain).offset(x: -reveal)
        }.background(hovering ? Color.primary.opacity(0.045) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .overlay { ProjectRowSwipeSurface { delta, finished in
                if finished {
                    let forceReveal = travel > 160
                    withAnimation(reduceMotion ? nil : .spring(response: 0.48, dampingFraction: 0.64)) { reveal = travel > 30 ? (forceReveal ? 180 : 76) : 0 }
                    travel = reveal
                    if forceReveal { SetupFeedback.selection(); delete(); travel = 0; withAnimation(.easeOut(duration: 0.25)) { reveal = 0 } }
                } else {
                    travel = min(420, max(0, travel + delta))
                    reveal = travel <= 76 ? travel : 76 + sqrt(travel - 76) * 7
                }
            } }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .onHover { hovering = $0 }
            .contextMenu {
                Button("Open project", action: open)
                Divider()
                Button("Delete project…", role: .destructive, action: delete)
            }
    }
}
