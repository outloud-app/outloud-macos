import SwiftUI
import AppKit
import QuartzCore
import Lottie

struct GlobalSidebar: View {
    @Bindable var store: WorkspaceStore
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            Text("outloud").font(AppFont.ui(20, weight: .bold)).tracking(-0.6).padding(.top, 48).padding(.bottom, 15)
            Eyebrow(text: "Workspace")
            Button { store.area = .home } label: {
                Label("Home", systemImage: "house").font(AppFont.ui(12))
                    .foregroundStyle(store.area == .home ? Palette.text : Palette.secondary)
            }.buttonStyle(.plain)
            Button { store.area = .projects } label: {
                Label("All projects", systemImage: "square.stack").font(AppFont.ui(12))
                    .foregroundStyle(store.area == .projects ? Palette.text : Palette.secondary)
            }.buttonStyle(.plain)
            Divider().overlay(Palette.border).padding(.vertical, 5)
            Eyebrow(text: "Your projects")
            ForEach(store.projects) { project in
                Button {
                    store.selectProject(project.id)
                } label: {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 4).fill(project.brandColor.color).frame(width: 15, height: 15)
                        Text(project.name).font(AppFont.ui(11)).foregroundStyle(Palette.secondary).lineLimit(1)
                    }
                }.buttonStyle(.plain)
            }
            Button { store.beginProjectCreation(); SetupFeedback.selection() } label: {
                Label("New project", systemImage: "plus").font(AppFont.ui(11)).foregroundStyle(Palette.muted)
            }.buttonStyle(.plain)
            Spacer()
            Label("Saved on this Mac", systemImage: "externaldrive").font(AppFont.ui(10)).foregroundStyle(Palette.muted)
                .padding(.bottom, 20)
        }.padding(.horizontal, 18).frame(maxWidth: .infinity, alignment: .leading).background(Palette.sidebar)
    }
}

struct LegacyHomeView: View {
    @Bindable var store: WorkspaceStore
    private var references: [ReferenceItem] { store.projectReferences.filter { $0.category != "Conversation" } }
    private var conversations: [ReferenceItem] { store.projectReferences.filter { $0.category == "Conversation" } }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let project = store.project {
                    PageHeading(title: project.name, subtitle: "Your project overview.") {
                        Button { store.navigate(.discover) } label: { Label("Explore references", systemImage: "safari") }.buttonStyle(AppButtonStyle())
                    }.padding(.horizontal, -22)
                    NativeResearchStatus(store: store).padding(.horizontal, -22)
                    HStack(spacing: 14) {
                        summary("References", value: references.count, symbol: "safari", page: .discover)
                        summary("Conversations", value: conversations.count, symbol: "bubble.left.and.bubble.right", page: .conversations)
                        summary("Saved", value: store.savedReferences.count, symbol: "bookmark", page: .saved)
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            Text("About \(project.name)").font(AppFont.ui(16, weight: .medium))
                            Spacer()
                            Button("Product details") { store.showProjectBrief = true }.buttonStyle(.plain).font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
                        }
                        Text(project.description.isEmpty ? "Add a description in Product details." : project.description).font(AppFont.ui(13)).foregroundStyle(Palette.secondary).lineSpacing(5)
                        Divider().overlay(Palette.border.opacity(0.6))
                        HStack(alignment: .top, spacing: 45) {
                            detail("Platform", value: project.productPlatform == "Mac" ? "macOS" : project.productPlatform ?? "—")
                            detail("Status", value: project.launchStatus == nil ? "Not specified" : project.launchStatus == "launched" ? "Launched" : "Not launched")
                            detail("Audience", value: project.audience.isEmpty ? "Not specified" : project.audience)
                        }
                        if let url = ResearchSource.publicURL(project.website) {
                            Link(destination: url) { Label(url.host ?? "Product website", systemImage: "arrow.up.right").font(AppFont.ui(12)) }.foregroundStyle(Palette.secondary)
                        }
                    }.padding(22).background(Palette.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.border.opacity(0.6)))
                    Text("Recent references").font(AppFont.ui(16, weight: .medium)).padding(.top, 5)
                    if references.isEmpty {
                        HStack {
                            Text("References for \(project.name) will appear here.").font(AppFont.ui(13)).foregroundStyle(Palette.secondary)
                            Spacer()
                            Button("Add reference") { store.showImportForm = true }.buttonStyle(AppButtonStyle())
                        }.padding(20).background(Palette.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                    } else {
                        ForEach(Array(references.sorted { $0.createdAt > $1.createdAt }.prefix(5))) { reference in
                            Button { store.navigate(.discover); store.selectedReference = reference } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: reference.platform.symbol).frame(width: 24)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(reference.title).font(AppFont.ui(13)).lineLimit(1)
                                        Text(reference.platform.rawValue + " · " + reference.author).font(AppFont.ui(11)).foregroundStyle(Palette.muted)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.up.right").font(.system(size: 11))
                                }.foregroundStyle(Palette.secondary).padding(17).background(Palette.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.padding(.horizontal, 26).padding(.bottom, 30)
        }
    }
    private func summary(_ title: String, value: Int, symbol: String, page: WorkspacePage) -> some View {
        Button { store.navigate(page) } label: {
            VStack(alignment: .leading, spacing: 18) {
                HStack { Text(title).font(AppFont.ui(12)); Spacer(); Image(systemName: symbol).font(.system(size: 15)) }.foregroundStyle(Palette.secondary)
                Text("\(value)").font(AppFont.ui(28, weight: .medium)).foregroundStyle(Palette.text)
            }.padding(22).frame(maxWidth: .infinity, alignment: .leading).background(Palette.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.border.opacity(0.6)))
        }.buttonStyle(.plain)
    }
    private func detail(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(AppFont.ui(11)).foregroundStyle(Palette.muted)
            Text(value).font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
        }
    }
}

struct StudioComingSoonView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { geometry in
            let width = min(620.0, geometry.size.width - 100)
            VStack(spacing: 0) {
                Text("STUDIO").font(AppFont.ui(11, weight: .semibold)).tracking(2.5).foregroundStyle(Palette.mint)
                Group {
                    if reduceMotion {
                        LottieView(animation: .named("StudioComingSoon")).paused(at: .progress(0.8))
                    } else {
                        LottieView(animation: .named("StudioComingSoon")).playing(loopMode: .playOnce)
                    }
                }.frame(width: width, height: width * 0.56)
                    .accessibilityElement(children: .ignore).accessibilityLabel("Coming soon")
                Text("From inspiration to your next idea.").font(AppFont.ui(25, weight: .medium)).multilineTextAlignment(.center)
                    .padding(.top, 8)
                Text("Studio is taking shape: a place to bring your saved references,\nresearch and ideas together as you create.")
                    .font(AppFont.ui(14)).foregroundStyle(Palette.secondary).lineSpacing(6).multilineTextAlignment(.center).padding(.top, 14)
                HStack(spacing: 27) {
                    Label("Your references", systemImage: "bookmark")
                    Label("Your research", systemImage: "sparkle.magnifyingglass")
                    Label("Your ideas", systemImage: "lightbulb")
                }.font(AppFont.ui(12, weight: .medium)).foregroundStyle(Palette.secondary).padding(.top, 30)
            }.frame(maxWidth: .infinity, maxHeight: .infinity).offset(y: -26)
        }
    }
}

struct ProjectsView: View {
    @Bindable var store: WorkspaceStore
    var body: some View {
        VStack(spacing: 0) {
            PageHeading(title: "Projects", subtitle: "A separate workspace for each product you build.") {
                Button { store.beginProjectCreation(); SetupFeedback.selection() } label: { Label("New project", systemImage: "plus") }
                    .buttonStyle(AppButtonStyle(primary: true))
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 16)], spacing: 16) {
                    ForEach(store.projects) { project in ProjectTile(store: store, project: project) }
                }.padding(22)
            }
        }
    }
}

struct ProjectTile: View {
    @Bindable var store: WorkspaceStore
    let project: Project
    var body: some View {
        Button {
            store.selectProject(project.id)
        } label: {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    ProjectIdentityIcon(project: project, size: 42)
                    Spacer()
                    if project.isExample {
                        Text("Example project").font(AppFont.ui(9)).foregroundStyle(Palette.muted)
                    }
                    Image(systemName: "arrow.up.right").font(.system(size: 11)).foregroundStyle(Palette.muted)
                }
                Text(project.name).font(AppFont.ui(19, weight: .semibold)).foregroundStyle(Palette.text)
                Text(project.description.isEmpty ? "Research and create in your product workspace." : project.description)
                    .font(AppFont.ui(11)).foregroundStyle(Palette.secondary).lineSpacing(4)
                    .lineLimit(3).frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                Divider().overlay(Palette.border)
                HStack(spacing: 14) {
                    Text("\(store.references.filter { $0.projectID == project.id }.count) references")
                    Text("\(store.drafts.filter { $0.projectID == project.id }.count) drafts")
                }.font(AppFont.ui(10)).foregroundStyle(Palette.muted)
            }.padding(20).background(Palette.surface, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Palette.border))
        }.buttonStyle(.plain)
    }
}

struct GlobalSearchView: View {
    @Bindable var store: WorkspaceStore
    var onDismiss: () -> Void
    @State private var query = ""
    @State private var recentSearches: [String] = []
    @State private var selected = 0
    @FocusState private var focused: Bool
    private var historyKey: String { "outloud.searchHistory." + (store.selectedProjectID?.uuidString ?? "none") }

    private enum Entry: Identifiable {
        case history(String), reference(ReferenceItem)
        var id: String {
            switch self {
            case .history(let term): "history:" + term
            case .reference(let item): item.id
            }
        }
    }

    private var entries: [Entry] {
        let history = query.isEmpty ? recentSearches.map(Entry.history) : []
        return history + store.searchReferences(query).map(Entry.reference)
    }

    var body: some View {
        let results = entries
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.secondary)
                TextField("Search this project", text: $query)
                    .textFieldStyle(.plain).font(AppFont.ui(16)).focused($focused)
                    .onSubmit { if results.indices.contains(selected) { open(results[selected]) } else { rememberSearch() } }
                    .onKeyPress(.downArrow, phases: [.down, .repeat]) { _ in move(1, count: results.count) }
                    .onKeyPress(.upArrow, phases: [.down, .repeat]) { _ in move(-1, count: results.count) }
                Button("Esc", action: onDismiss).buttonStyle(.plain).font(AppFont.ui(11)).foregroundStyle(Palette.muted)
                    .keyboardShortcut(.cancelAction)
            }.padding(.vertical, 19).padding(.horizontal, 21)
            Divider()
            if query.isEmpty && !recentSearches.isEmpty {
                HStack {
                    Text("Recent searches").font(AppFont.ui(11, weight: .semibold))
                    Spacer()
                    Button("Clear") {
                        recentSearches = []
                        selected = 0
                        UserDefaults.standard.removeObject(forKey: historyKey)
                    }.buttonStyle(.plain).font(AppFont.ui(11))
                }.foregroundStyle(Palette.secondary).padding(.horizontal, 21).padding(.top, 12)
            }
            if results.isEmpty {
                Text(query.isEmpty ? "Research results will appear here." : "No results for “\(query)”.")
                    .font(AppFont.ui(13)).foregroundStyle(Palette.secondary).padding(22)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, entry in
                                searchRow(entry, selected: index == selected)
                                    .id(entry.id)
                            }
                        }.padding(10)
                    }
                    .onChange(of: selected) { _, value in
                        if results.indices.contains(value) { proxy.scrollTo(results[value].id) }
                    }
                }
            }
        }.frame(width: 640, height: min(410, max(145, 82 + CGFloat(results.count) * 55)))
            .background { NativePanelSurface() }
            .onAppear { recentSearches = UserDefaults.standard.stringArray(forKey: historyKey) ?? []; focused = true }
            .onChange(of: query) { _, _ in selected = 0 }
            .onExitCommand(perform: onDismiss)
    }

    private func move(_ direction: Int, count: Int) -> KeyPress.Result {
        guard count > 0 else { return .ignored }
        selected = min(count - 1, max(0, selected + direction))
        return .handled
    }

    private func open(_ entry: Entry) {
        switch entry {
        case .history(let value): query = value; focused = true
        case .reference(let item):
            rememberSearch()
            store.showProjectBrief = false
            store.selectedReference = item
            onDismiss()
        }
    }

    private func rememberSearch() {
        let term = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard !term.isEmpty else { return }
        recentSearches.removeAll { $0.localizedCaseInsensitiveCompare(term) == .orderedSame }
        recentSearches.insert(term, at: 0)
        UserDefaults.standard.set(Array(recentSearches.prefix(12)), forKey: historyKey)
    }

    private func searchRow(_ entry: Entry, selected: Bool) -> some View {
        Button { open(entry) } label: {
            HStack(spacing: 11) {
                switch entry {
                case .history(let term):
                    Image(systemName: "clock.arrow.circlepath").frame(width: 26)
                    Text(term).lineLimit(1)
                case .reference(let item):
                    PlatformBadge(platform: item.platform, size: 25)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(AppFont.ui(13, weight: .medium)).lineLimit(1)
                        let sections = ResearchSection.allCases.filter { item.belongs(to: $0) }.map(\.title)
                        Text(([item.platform.rawValue] + sections + (item.isIndexedOnly ? ["Indexed"] : [])).joined(separator: " · "))
                            .font(AppFont.ui(11)).foregroundStyle(Palette.secondary)
                    }
                }
                Spacer()
                if selected { Image(systemName: "return").font(.system(size: 11)).foregroundStyle(Palette.secondary) }
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                .background(selected ? Palette.mint.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct LauncherCloseButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary).frame(width: 30, height: 30)
                .background(.white.opacity(0.08), in: Circle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label).padding(16)
    }
}

/// A compact native welcome window; project content stays in the full black workspace.
