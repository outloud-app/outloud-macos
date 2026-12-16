import SwiftUI

struct WorkspaceSidebar: View {
    @Bindable var store: WorkspaceStore
    @Binding var collapsed: Bool
    @Binding var menuOpen: Bool
    @State private var moreOpen = false
    private let rowSpacing: CGFloat = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeInOut(duration: 0.2)) { menuOpen.toggle() } } label: {
                HStack(spacing: 10) {
                    ProjectIdentityIcon(project: store.project, size: 28)
                    if !collapsed {
                        Text(store.project?.name ?? "Select project").font(AppFont.ui(15, weight: .medium)).lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .medium)).foregroundStyle(Palette.muted)
                            .rotationEffect(.degrees(menuOpen ? 180 : 0)).animation(.easeInOut(duration: 0.2), value: menuOpen)
                    }
                }.foregroundStyle(Palette.text).padding(.horizontal, collapsed ? 9 : 7.5).frame(height: 42)
                    .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
                    .contentShape(RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain).accessibilityLabel("Switch project")
                .padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 25)

            ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: rowSpacing) {
                sectionLabel("Workspace")
                row("Home", symbol: "house", selected: store.area == .home && !store.showProjectBrief) {
                    store.showHome()
                }
                navigationRow(.discover)
                navigationRow(.conversations)
                navigationRow(.following)
                row("About", symbol: "info.circle", selected: store.showProjectBrief) {
                    store.selectedReference = nil; store.editingDraftID = nil; store.area = .workspace; store.showProjectBrief = true
                }
                sectionLabel("Library").padding(.top, 25)
                navigationRow(.saved)
                navigationRow(.studio)

            }.padding(.horizontal, 12)
            }
            Spacer(minLength: 25)
            VStack(spacing: rowSpacing) {
                Link(destination: SupportLinks.feedback) {
                    rowLabel("Give feedback", symbol: "bubble.left", selected: false)
                }.buttonStyle(.plain).accessibilityLabel("Give feedback").help("Give feedback")
                Button { moreOpen.toggle() } label: {
                    rowLabel("More", symbol: "ellipsis.circle", selected: moreOpen)
                }.buttonStyle(.plain).accessibilityLabel("More").help("More")
                    .popover(isPresented: $moreOpen, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            moreRow("Settings", symbol: "gearshape") { store.openSettings() }
                            moreRow("License & Plan", symbol: "key") { store.openSettings(.license) }
                            moreRow("Privacy & Data", symbol: "hand.raised") { store.openSettings(.privacy) }
                            moreRow("Credits", symbol: WorkspaceSettingsSection.usage.symbol) { store.openSettings(.usage) }
                            moreRow("Research", symbol: WorkspaceSettingsSection.research.symbol) { store.openSettings(.research) }
                            Divider().padding(.vertical, 4)
                            moreRow("Help", symbol: "questionmark.circle") { NSWorkspace.shared.open(SupportLinks.help) }
                            moreRow("About Outloud", symbol: "info.circle") { store.openSettings(.help) }
                        }.padding(8).frame(width: 205)
                            .background(Palette.elevated)
                    }
            }.padding(.horizontal, 12).padding(.bottom, 19)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func moreRow(_ name: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            moreOpen = false
            action()
        } label: {
            Label(name, systemImage: symbol).font(AppFont.ui(13, weight: .medium))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 9).padding(.vertical, 7)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func sectionLabel(_ text: String) -> some View {
        if !collapsed {
            Text(text).font(AppFont.ui(13, weight: .medium)).foregroundStyle(Palette.muted)
                .padding(.horizontal, 12).padding(.bottom, 7)
        }
    }
    private func navigationRow(_ page: WorkspacePage) -> some View {
        row(page.rawValue, symbol: page.symbol, selected: !store.showProjectBrief && store.area == .workspace && store.page == page && (store.selectedReference == nil || page == .following) && store.editingDraftID == nil) { store.navigate(page) }
    }
    private func row(_ title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { rowLabel(title, symbol: symbol, selected: selected) }
            .buttonStyle(.plain).help(title).accessibilityLabel(title)
    }
    private func rowLabel(_ title: String, symbol: String, selected: Bool) -> some View {
        HStack(spacing: 11) {
            Group {
                if symbol == "house" { HomeSidebarIcon() }
                else { Image(systemName: symbol).font(.system(size: 15, weight: .medium)) }
            }.frame(width: 19, height: 19)
            if !collapsed {
                Text(title).font(AppFont.ui(14, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
                if title == "Saved", !store.savedReferences.isEmpty { Text("\(store.savedReferences.count)").font(AppFont.ui(11)).foregroundStyle(Palette.muted) }
            }
        }.foregroundStyle(Color(hex: 0x514D58))
            .padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading).frame(height: 37)
            .background(selected ? Color.white.opacity(0.73) : .clear, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? Color.white.opacity(0.85) : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 9))
            .animation(.easeInOut(duration: 0.18), value: selected)
    }
}

struct ProjectIdentityIcon: View {
    let project: Project?
    var size: CGFloat
    var launcher = false
    var body: some View {
        Group {
            if let data = project?.iconData, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFit()
            } else if let value = project?.iconURL, let url = URL(string: value), url.scheme == "https" {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFit() }
                    else { fallback }
                }
            } else { fallback }
        }.frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.24))
    }
    @ViewBuilder private var fallback: some View {
        if launcher {
            Image(systemName: "folder.fill").font(.system(size: size * 0.72, weight: .regular))
                .foregroundStyle(project?.brandColor.color ?? Color(hex: 0xB5A9D2))
                .frame(width: size, height: size)
        } else {
            Text(String((project?.name ?? "Project").prefix(1)).uppercased())
                .font(AppFont.ui(size * 0.46, weight: .semibold))
                .foregroundStyle(Color(hex: 0x53465E)).frame(width: size, height: size)
                .background((project?.brandColor.color ?? Color(hex: 0xDFD8EB)).opacity(0.55))
        }
    }
}

struct WorkspaceProjectMenu: View {
    @Bindable var store: WorkspaceStore
    let onSelect: (UUID) -> Void
    let onDetails: () -> Void
    let onCreate: () -> Void
    private var otherProjects: [Project] { store.projects.filter { $0.id != store.selectedProjectID } }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                ProjectIdentityIcon(project: store.project, size: 32)
                Text(store.project?.name ?? "Project").font(AppFont.ui(14, weight: .medium)).lineLimit(1)
            }.padding(10)
            Button(action: onDetails) { Label("Product details", systemImage: "slider.horizontal.3").font(AppFont.ui(13)).padding(10).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain)
            if !otherProjects.isEmpty {
                Divider().padding(.vertical, 5)
                ScrollView {
                    VStack(spacing: 3) {
                        ForEach(otherProjects) { project in
                            Button { onSelect(project.id) } label: {
                                HStack(spacing: 10) {
                                    ProjectIdentityIcon(project: project, size: 25)
                                    Text(project.name).font(AppFont.ui(13)).lineLimit(1)
                                    Spacer(minLength: 0)
                                }.padding(9).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(height: min(CGFloat(otherProjects.count) * 46, 276))
            }
            Divider().padding(.vertical, 5)
            Button(action: onCreate) { Label("Create project", systemImage: "plus").font(AppFont.ui(13)).padding(10).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain)
        }.padding(7).frame(width: 254)
            .background { WorkspaceShellBackground().overlay(.white.opacity(0.3)) }
            .foregroundStyle(Palette.secondary).clipShape(RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.85)))
            .shadow(color: .black.opacity(0.12), radius: 18, x: 0, y: 8)
    }
}

struct HomeSidebarIcon: View {
    var body: some View {
        Path { p in
            p.move(to: CGPoint(x: 2.5, y: 9))
            p.addQuadCurve(to: CGPoint(x: 3.7, y: 6.4), control: CGPoint(x: 2.5, y: 7.5))
            p.addLine(to: CGPoint(x: 8, y: 2.8))
            p.addQuadCurve(to: CGPoint(x: 11, y: 2.8), control: CGPoint(x: 9.5, y: 1.5))
            p.addLine(to: CGPoint(x: 15.3, y: 6.4))
            p.addQuadCurve(to: CGPoint(x: 16.5, y: 9), control: CGPoint(x: 16.5, y: 7.5))
            p.addLine(to: CGPoint(x: 16.5, y: 15))
            p.addQuadCurve(to: CGPoint(x: 14.5, y: 17), control: CGPoint(x: 16.5, y: 17))
            p.addLine(to: CGPoint(x: 11.7, y: 17)); p.addLine(to: CGPoint(x: 11.7, y: 11))
            p.addQuadCurve(to: CGPoint(x: 7.3, y: 11), control: CGPoint(x: 9.5, y: 9.2))
            p.addLine(to: CGPoint(x: 7.3, y: 17)); p.addLine(to: CGPoint(x: 4.5, y: 17))
            p.addQuadCurve(to: CGPoint(x: 2.5, y: 15), control: CGPoint(x: 2.5, y: 17)); p.closeSubpath()
        }.stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
    }
}

struct WorkspaceShellBackground: View {
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color(hex: 0xF0EEE7)
                RadialGradient(colors: [Color(hex: 0xD9D6EE).opacity(0.7), .clear], center: .topLeading, startRadius: 0, endRadius: proxy.size.height * 0.7)
                RadialGradient(colors: [Color(hex: 0xDFE7DA).opacity(0.7), .clear], center: .leading, startRadius: 0, endRadius: proxy.size.height * 0.5)
                RadialGradient(colors: [Color(hex: 0xF5E3CF).opacity(0.8), .clear], center: .bottomLeading, startRadius: 0, endRadius: proxy.size.height * 0.55)
            }
        }.ignoresSafeArea()
    }
}

