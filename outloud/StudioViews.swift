import SwiftUI

struct FollowingView: View {
    @Bindable var store: WorkspaceStore
    private var filter: Filter { Filter(rawValue: store.followingFilter) ?? .all }
    private var selectedCompetitor: String? { store.focusedCompetitorID }
    @State private var showSources = false
    @State private var addAfterSources = false
    @State private var query = ""
    @State private var groups: Set<String> = ["Competitors", "Accounts", "Topics"]

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", accounts = "Accounts", topics = "Topics"
        var id: Self { self }
    }

    struct Business: Identifiable {
        let id: String
        let name: String
        let product: ResearchDelivery.Competitor?
        let publisherStatus: String
        var platforms: [Platform] {
            Platform.allCases.filter { product?.profiles?[$0.rawValue]?.isEmpty == false }
        }
    }

    private var businesses: [Business] {
        let state = store.project?.researchState
        let known = state?.competitors ?? [:]
        let targets = state?.targets ?? []
        var used = Set<String>()
        var rows: [Business] = []
        for name in store.project?.competitors ?? [] {
            let matched = targets.first { $0.input?.caseInsensitiveCompare(name) == .orderedSame }?.competitor_id
            let product = matched.flatMap { known[$0] }
            let identifier = product?.id ?? "supplied:" + name.lowercased()
            if used.insert(identifier).inserted {
                let found = targets.first { $0.input?.caseInsensitiveCompare(name) == .orderedSame }
                let badge = found?.status == "unavailable" ? "Publisher unavailable" :
                    (store.isResearching || found == nil && state == nil) ? "Publisher discovery pending" : "No verified publishers"
                let label = ResearchSource.publicURL(name) == nil ? name : product?.name ?? name
                rows.append(Business(id: identifier, name: label, product: product, publisherStatus: badge))
            }
        }
        for product in known.values.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) {
            if used.insert(product.id).inserted {
                rows.append(Business(id: product.id, name: product.name, product: product,
                                     publisherStatus: store.isResearching ? "Publisher discovery pending" : "No verified publishers"))
            }
        }
        return rows
    }

    private var posts: [ReferenceItem] {
        let targets = store.projectTargets
        var eligible = Set<String>()
        if let selectedCompetitor {
            eligible.formUnion(store.sectionReferences(.competitors)
                .filter { $0.competitorIDs.contains(selectedCompetitor) }.map(\.id))
        } else if let id = store.focusedTargetID, let target = targets.first(where: { $0.id == id }) {
            eligible.formUnion(store.references(for: target).map(\.id))
        } else {
            if filter != .topics {
                eligible.formUnion(store.sectionReferences(.competitors).map(\.id))
            }
            for target in targets where filter == .all || (filter == .accounts) == (target.profileURL != nil) {
                eligible.formUnion(store.references(for: target).map(\.id))
            }
        }
        return store.projectReferences.filter { eligible.contains($0.id) && !$0.isIndexedOnly }
            .sorted {
                if $0.createdAt == $1.createdAt { return $0.id < $1.id }
                return $0.createdAt > $1.createdAt
            }
    }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 940
            HStack(alignment: .top, spacing: 0) {
                timeline(wide: wide)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if wide {
                    Divider()
                    sourcePanel.frame(width: 258)
                }
            }
        }
        .sheet(isPresented: $showSources, onDismiss: {
            if addAfterSources {
                addAfterSources = false
                store.showFollowingForm = true
            }
        }) {
            sourcePanel.frame(width: 330, height: 530)
        }
        .onChange(of: store.selectedProjectID) { _, _ in
            store.followingFilter = Filter.all.rawValue
            store.focusedCompetitorID = nil
            query = ""
        }
    }

    private func timeline(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Following").font(AppFont.ui(27, weight: .semibold)).tracking(-0.7)
                        .accessibilityAddTraits(.isHeader)
                    Text("Posts from the accounts, competitors and topics you follow.")
                        .font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
                }
                Spacer()
                if !wide {
                    Button { showSources = true } label: { Label("Sources", systemImage: "line.3.horizontal.decrease") }
                        .buttonStyle(AppButtonStyle())
                }
            }.padding(.bottom, 15)

            HStack(spacing: 5) {
                ForEach(Filter.allCases) { option in
                    Button {
                        store.followingFilter = option.rawValue
                        store.focusedCompetitorID = nil
                        store.focusedTargetID = nil
                    } label: {
                        Text(option.rawValue).font(AppFont.ui(12, weight: .medium))
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .foregroundStyle(filter == option ? .white : Palette.secondary)
                            .background(filter == option ? Palette.mint : .clear, in: Capsule())
                    }.buttonStyle(.plain).accessibilityAddTraits(filter == option ? .isSelected : [])
                }
            }.padding(3).background(Palette.elevated, in: Capsule()).padding(.bottom, 14)

            if let name = businesses.first(where: { $0.id == selectedCompetitor })?.name ??
                store.projectTargets.first(where: { $0.id == store.focusedTargetID })?.displayName {
                Button {
                    store.focusedCompetitorID = nil
                    store.focusedTargetID = nil
                } label: {
                    Label(name, systemImage: "xmark.circle.fill").font(AppFont.ui(12, weight: .medium))
                        .foregroundStyle(Palette.mint)
                }.buttonStyle(.plain).padding(.bottom, 10).accessibilityHint("Clear source filter")
            }
            Divider()
            if posts.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    Text("No matching posts yet").font(AppFont.ui(17, weight: .semibold))
                    Text("Following uses the original posts available in this project’s research.")
                        .font(AppFont.ui(13)).foregroundStyle(Palette.secondary)
                    if businesses.isEmpty && store.projectTargets.isEmpty {
                        Button { showSources = false; store.showFollowingForm = true } label: { Label("Add source", systemImage: "plus") }
                            .buttonStyle(AppButtonStyle()).padding(.top, 5)
                    }
                }.padding(.top, 34)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(posts) { item in
                            FollowingPostCard(store: store, item: item)
                            Divider().accessibilityHidden(true)
                        }
                    }
                }
                .id(selectedCompetitor ?? store.focusedTargetID?.uuidString ?? filter.rawValue)
                .accessibilityIdentifier("following-timeline")
            }
        }.frame(maxWidth: 720)
            .padding(.horizontal, wide ? 26 : 20).padding(.top, 26)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var sourcePanel: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Your sources").font(AppFont.ui(16, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if showSources {
                    Button("Done") { showSources = false }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                }
            }
            Button {
                if showSources {
                    addAfterSources = true
                    showSources = false
                } else { store.showFollowingForm = true }
            } label: {
                Label("Add source", systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }.buttonStyle(AppButtonStyle())
            if businesses.count + store.projectTargets.count >= 8 {
                TextField("Find a source", text: $query).textFieldStyle(.roundedBorder)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    let mapped = businesses.filter { matches($0.name) }
                    if !businesses.isEmpty {
                        sourceGroup("Competitors", count: mapped.count, symbol: "building.2") {
                            ForEach(mapped) { business in
                                sourceButton(business.name, selected: selectedCompetitor == business.id, symbol: "building.2",
                                    subtitle: business.platforms.isEmpty ? business.publisherStatus :
                                        business.platforms.map(\.rawValue).joined(separator: " · ")) {
                                    store.focusedCompetitorID = business.id
                                    store.focusedTargetID = nil
                                    store.followingFilter = Filter.accounts.rawValue
                                    showSources = false
                                }
                            }
                        }
                    }
                    sources(kind: "Accounts", symbol: "person.crop.circle", account: true)
                    sources(kind: "Topics", symbol: "number", account: false)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(17)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Palette.sidebar.opacity(0.55))
    }

    private func sources(kind: String, symbol: String, account: Bool) -> some View {
        let targets = store.projectTargets.filter { ($0.profileURL != nil) == account && matches($0.displayName) }
        return sourceGroup(kind, count: targets.count, symbol: symbol) {
            ForEach(targets) { target in
                HStack(spacing: 4) {
                    sourceButton(target.displayName, selected: store.focusedTargetID == target.id,
                        symbol: account ? target.platform.symbol : "number",
                        subtitle: target.platform.rawValue) {
                        store.focusedTargetID = target.id
                        store.focusedCompetitorID = nil
                        store.followingFilter = (account ? Filter.accounts : Filter.topics).rawValue
                        showSources = false
                    }
                    Menu {
                        Button("Remove source", role: .destructive) { store.removeTarget(target.id) }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 20)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .accessibilityLabel("Manage \(target.displayName)")
                }
            }
        }
    }

    private func matches(_ value: String) -> Bool {
        query.isEmpty || value.localizedStandardContains(query)
    }

    private func sourceGroup<Rows: View>(_ title: String, count: Int, symbol: String,
                                         @ViewBuilder rows: () -> Rows) -> some View {
        let content = rows()
        return DisclosureGroup(isExpanded: Binding(get: { groups.contains(title) }, set: {
            if $0 { groups.insert(title) } else { groups.remove(title) }
        })) {
            VStack(spacing: 3) { content }.padding(.top, 6)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol).foregroundStyle(Palette.muted)
                Text(title).font(AppFont.ui(12, weight: .semibold))
                Text(count.formatted()).font(AppFont.ui(11)).foregroundStyle(Palette.secondary)
            }
        }.tint(Palette.secondary)
    }

    private func sourceButton(_ name: String, selected: Bool, symbol: String, subtitle: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(Palette.mint)
                    .frame(width: 23, height: 23).background(Palette.mint.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(AppFont.ui(12, weight: .medium)).lineLimit(1)
                    Text(subtitle).font(AppFont.ui(10)).foregroundStyle(Palette.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }.padding(.vertical, 6).padding(.horizontal, 5)
                .contentShape(Rectangle())
                .background(selected ? Palette.mint.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct FollowingPostCard: View {
    @Bindable var store: WorkspaceStore
    let item: ReferenceItem
    @State private var hovered = false

    var body: some View {
        Button { store.selectedReference = item } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    avatar
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.author).font(AppFont.ui(13, weight: .semibold)).lineLimit(1)
                        HStack(spacing: 5) {
                            Text(item.platform.rawValue)
                            if let date = item.publicationDate ?? (item.canonicalPublicationID == nil ? item.createdAt : nil) {
                                Text("·")
                                Text(date, style: .relative).help(date.formatted())
                            }
                        }.font(AppFont.ui(11)).foregroundStyle(Palette.secondary)
                    }
                }
                if !item.title.isEmpty && item.hasSeparateHeadline {
                    Text(item.title).font(AppFont.ui(16, weight: .semibold)).lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !item.excerpt.isEmpty && (!item.hasSeparateHeadline || !item.title.hasPrefix(item.excerpt)) {
                    Text(item.readableBody).font(AppFont.ui(13)).foregroundStyle(item.hasSeparateHeadline ? Palette.secondary : Palette.text)
                        .lineSpacing(3).lineLimit(5)
                }
                FollowingAttachment(item: item)
                HStack(spacing: 12) {
                    if let value = item.measuredLikes { metric(value, "heart", "Likes") }
                    if let value = item.measuredComments { metric(value, "bubble", "Comments") }
                    if let value = item.measuredShares { metric(value, "arrowshape.turn.up.right", "Shares") }
                    if let value = item.measuredViews { metric(value, "chart.bar.xaxis", "Views") }
                    if let value = item.measuredScore { metric(value, "arrow.up", "Score") }
                    Spacer(minLength: 0)
                }.font(AppFont.ui(11)).foregroundStyle(Palette.secondary)
                    .frame(minHeight: 27).padding(.trailing, 76)
            }.padding(.vertical, 15).padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityHint("Open publication detail")
            .background(hovered ? Palette.elevated.opacity(0.65) : .clear)
            .onHover { hovered = $0 }
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 9) {
                    IconButton(symbol: store.savedIDs.contains(item.id) ? "bookmark.fill" : "bookmark", label: "Save reference") {
                        store.toggleSaved(item)
                    }
                    if let url = ResearchSource.publicURL(item.sourceURL) {
                        Link(destination: url) {
                            Image(systemName: "arrow.up.right").font(.system(size: 12)).frame(width: 25, height: 26)
                        }.buttonStyle(.plain).accessibilityLabel("Open original")
                    }
                }.foregroundStyle(Palette.secondary).padding(.trailing, 10).padding(.bottom, 15)
            }
    }

    @ViewBuilder private var avatar: some View {
        if let target = store.projectTargets.first(where: { $0.profileURL != nil && $0.platform == item.platform &&
            SocialProfile.handle($0.profileURL) == item.author.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "@")) }) {
            SourceAvatar(target: target, size: 29)
        } else {
            PlatformBadge(platform: item.platform, size: 29)
        }
    }

    private func metric(_ value: Int, _ symbol: String, _ label: String) -> some View {
        Label(value.formatted(.number.notation(.compactName)), systemImage: symbol)
            .accessibilityLabel("\(value.formatted()) \(label.lowercased())")
    }
}

struct FollowingAttachment: View {
    let item: ReferenceItem
    @State private var preview: NSImage?

    var body: some View {
        Group {
            if let preview {
                    Image(nsImage: preview).resizable().scaledToFit().frame(maxHeight: 330)
                        .frame(maxWidth: .infinity)
                        .background(Palette.elevated.opacity(0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay {
                            if item.category == "Video" {
                                Image(systemName: "play.fill").font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white).frame(width: 43, height: 43)
                                    .background(.black.opacity(0.66), in: Circle())
                            }
                        }
            } else { compactVideo }
        }
        .task(id: item.canonicalPublicationID ?? item.id) {
            guard item.thumbnailURL != nil || item.category == "Video" else { return }
            let key = item.sourceURL ?? item.id
            preview = ReferenceThumbnailCache.shared.cached(key)
            if preview == nil {
                let loaded = await ReferenceThumbnailCache.shared.load(item, key: key)
                if !Task.isCancelled { preview = loaded }
            }
        }
    }

    @ViewBuilder private var compactVideo: some View {
        if item.category == "Video" {
            Label("Video", systemImage: "play.rectangle").font(AppFont.ui(12, weight: .medium))
                .foregroundStyle(Palette.secondary)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Palette.elevated, in: RoundedRectangle(cornerRadius: 7))
        }
    }
}
