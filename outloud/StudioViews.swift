import SwiftUI

struct FollowingView: View {
    @Bindable var store: WorkspaceStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var filter: Filter { Filter(rawValue: store.followingFilter) ?? .all }
    private var selectedCompetitor: String? { store.focusedCompetitorID }
    @State private var showSources = false
    @State private var addAfterSources = false
    @State private var query = ""
    @State private var groups: Set<String> = ["Competitors", "Accounts", "Topics"]
    @State private var editingBusiness: Business?
    @State private var editAfterSources: Business?
    @State private var officialLink = ""

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", accounts = "Accounts", topics = "Topics"
        var id: Self { self }
    }

    struct Business: Identifiable {
        let id: String
        var name: String
        let product: ResearchDelivery.Competitor?
        let publisherStatus: String
        var legacyIDs: Set<String> = []
        var legacyPlatforms: [Platform] = []
        var platforms: [Platform] {
            Platform.allCases.filter { product?.profiles?[$0.rawValue]?.isEmpty == false || legacyPlatforms.contains($0) }
        }
        var linkKey: String { Self.identity(name) }

        nonisolated static func identity(_ name: String) -> String {
            String(name.filter { $0.isLetter || $0.isNumber }.lowercased())
        }
    }

    private var businesses: [Business] {
        let state = store.project?.researchState
        let known = state?.competitors ?? [:]
        let targets = state?.targets ?? []
        var used = Set<String>()
        var rows: [Business] = []
        let inputs = CompetitorNames.parse((store.project?.competitors ?? []).joined(separator: "\n"))
        let identity = Business.identity
        for name in inputs {
            let found = targets.first { $0.input?.caseInsensitiveCompare(name) == .orderedSame }
            let product = found?.competitor_id.flatMap { known[$0] }
                ?? known.values.first { identity($0.name) == identity(name) }
            let identifier = product?.id ?? "supplied:" + name.lowercased()
            if used.insert(identifier).inserted {
                let badge = store.isResearching ? "Checking publishers" : "No captured posts yet"
                let label = ResearchSource.publicURL(name) == nil ? name : product?.name ?? name
                rows.append(Business(id: identifier, name: label, product: product, publisherStatus: badge))
            }
        }
        for product in known.values.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) {
            if used.insert(product.id).inserted {
                rows.append(Business(id: product.id, name: product.name, product: product,
                                     publisherStatus: store.isResearching ? "Checking publishers" : "No captured posts yet"))
            }
        }
        let legacy = store.sectionReferences(.competitors).filter {
            $0.sectionMemberships == nil && $0.retrievedFromResearch == true && !$0.author.isEmpty
        }
        let profiles = Dictionary(grouping: legacy) { row in row.platform.rawValue + ":" + identity(row.author) }
        for key in profiles.keys.sorted() {
            guard let posts = profiles[key], let first = posts.first else { continue }
            let ids = Set(posts.map(\.id))
            if let index = rows.firstIndex(where: { identity($0.name) == identity(first.author) }) {
                rows[index].legacyIDs.formUnion(ids)
                rows[index].legacyPlatforms.append(first.platform)
                if rows[index].product == nil && rows[index].id.hasPrefix("publisher:"), first.platform == .x {
                    rows[index].name = first.author
                }
            } else {
                rows.append(Business(id: "publisher:" + key, name: first.author, product: nil,
                                     publisherStatus: "", legacyIDs: ids, legacyPlatforms: [first.platform]))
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
            if let business = businesses.first(where: { $0.id == selectedCompetitor }) {
                eligible.formUnion(business.legacyIDs)
            }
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
            let railWidth: CGFloat = 304
            let railInset: CGFloat = 18
            let columnGap: CGFloat = 9
            let timelineWidth = wide
                ? geometry.size.width - railWidth - railInset - columnGap
                : geometry.size.width
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) {
                    if store.selectedReference != nil { detailToolbar(wide: wide).zIndex(1) }
                    ZStack(alignment: .topLeading) {
                        timeline(wide: wide, wideMedia: timelineWidth >= 740)
                            .opacity(store.selectedReference == nil ? 1 : 0)
                            .allowsHitTesting(store.selectedReference == nil)
                            .accessibilityHidden(store.selectedReference != nil)
                        if let reference = store.selectedReference {
                            FollowingPostDetail(store: store, item: reference, officialURL: officialURL(for: reference),
                                                wideMedia: timelineWidth >= 740)
                                .id(reference.id)
                                .transition(.opacity)
                        }
                    }
                    .clipped()
                }.animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: store.selectedReference?.id)
                    .frame(width: max(1, timelineWidth), alignment: .topLeading)
                    .frame(maxHeight: .infinity)
                if wide {
                    Spacer().frame(width: columnGap)
                    sourcePanel.frame(width: railWidth)
                        .padding(.trailing, railInset)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .sheet(isPresented: $showSources, onDismiss: {
            if addAfterSources {
                addAfterSources = false
                store.showFollowingForm = true
            }
            if let business = editAfterSources {
                editAfterSources = nil
                editingBusiness = business
            }
        }) {
            sourcePanel.frame(width: 330, height: 530)
        }
        .alert("Official link", isPresented: Binding(get: { editingBusiness != nil }, set: {
            if !$0 { editingBusiness = nil }
        }), presenting: editingBusiness) { business in
            TextField("https://", text: $officialLink)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                store.setCompetitorLink(ResearchSource.publicURL(officialLink.trimmingCharacters(in: .whitespacesAndNewlines)),
                                        for: business.linkKey)
            }.disabled(!officialLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                       ResearchSource.publicURL(officialLink.trimmingCharacters(in: .whitespacesAndNewlines)) == nil)
        } message: { business in
            Text("Use \(business.name)’s website, App Store, or Google Play link to display their icon.")
        }
        .onChange(of: store.selectedProjectID) { _, _ in
            store.followingFilter = Filter.all.rawValue
            store.focusedCompetitorID = nil
            query = ""
        }
    }

    private func detailToolbar(wide: Bool) -> some View {
        HStack {
            Button { store.goBack() } label: {
                Label("Back to Following", systemImage: "arrow.left")
            }.buttonStyle(AppButtonStyle())
            Spacer(minLength: 0)
            if !wide {
                Button { showSources = true } label: {
                    Label("Sources", systemImage: "line.3.horizontal.decrease")
                }.buttonStyle(AppButtonStyle())
            }
        }.padding(.horizontal, 22).padding(.top, 15).padding(.bottom, 14)
            .background(Palette.background)
    }

    private func timeline(wide: Bool, wideMedia: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 23) {
                ForEach(Filter.allCases) { option in
                    Button {
                        store.followingFilter = option.rawValue
                        store.focusedCompetitorID = nil
                        store.focusedTargetID = nil
                    } label: {
                        VStack(spacing: 10) {
                            Text(option.rawValue).font(AppFont.ui(14, weight: filter == option ? .semibold : .medium))
                                .foregroundStyle(filter == option ? Palette.text : Palette.secondary)
                            Capsule().fill(filter == option ? Palette.mint : .clear).frame(height: 3)
                        }.fixedSize(horizontal: true, vertical: false).padding(.horizontal, 3)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(filter == option ? .isSelected : [])
                }
                Spacer(minLength: 6)
                if !wide {
                    Button { showSources = true } label: { Label("Sources", systemImage: "line.3.horizontal.decrease") }
                        .buttonStyle(AppButtonStyle())
                }
            }.overlay(alignment: .bottom) { Rectangle().fill(Palette.border.opacity(0.65)).frame(height: 1).allowsHitTesting(false) }
                .padding(.bottom, 12)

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
            if posts.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    Text("No matching posts yet").font(AppFont.ui(17, weight: .semibold))
                    Text(selectedCompetitor == nil ? "Matching originals will appear as they become available in this project."
                         : "This project hasn’t captured an original from this competitor yet.")
                        .font(AppFont.ui(14)).foregroundStyle(Palette.secondary)
                    if businesses.isEmpty && store.projectTargets.isEmpty {
                        Button { showSources = false; store.showFollowingForm = true } label: { Label("Add source", systemImage: "plus") }
                            .buttonStyle(AppButtonStyle()).padding(.top, 5)
                    }
                }.padding(.top, 34)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        let brands = businesses
                        let columns = wideMedia ? 3 : 2
                        ForEach(feedRows(posts, columns: columns)) { entry in
                            let row = entry.items
                            if let item = row.first, item.leadsWithMedia {
                                let tracks = Array(repeating: GridItem(.flexible(), spacing: 10), count: columns)
                                LazyVGrid(columns: tracks, spacing: 10) {
                                    ForEach(row) { ResearchFeedTile(store: store, item: $0) }
                                }
                            } else if let item = row.first {
                                FollowingPostCard(store: store, item: item, officialURL: officialURL(for: item, in: brands),
                                                  wideMedia: wideMedia)
                            }
                        }
                    }.padding(.bottom, 16)
                }
                .id(selectedCompetitor ?? store.focusedTargetID?.uuidString ?? filter.rawValue)
                .accessibilityIdentifier("following-timeline")
            }
        }.padding(.leading, wide ? 22 : 20).padding(.trailing, wide ? 10 : 20).padding(.top, 25)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private struct FeedRow: Identifiable {
        let id: String
        var items: [ReferenceItem]
    }

    private func feedRows(_ items: [ReferenceItem], columns: Int) -> [FeedRow] {
        var rows: [FeedRow] = []
        for item in items {
            if item.leadsWithMedia, let last = rows.indices.last, rows[last].items[0].leadsWithMedia,
               rows[last].items.count < columns {
                rows[last].items.append(item)
            } else {
                rows.append(FeedRow(id: item.id, items: [item]))
            }
        }
        return rows
    }

    private var sourcePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.secondary)
                TextField("Find a source", text: $query).textFieldStyle(.plain)
                    .font(AppFont.ui(14))
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(Palette.secondary).accessibilityLabel("Clear source search")
                }
            }.padding(.horizontal, 13).frame(height: 37)
                .background(Palette.conversationPaper, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.border))
                .padding(.bottom, 3)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Your sources").font(AppFont.ui(20, weight: .semibold)).tracking(-0.3).accessibilityAddTraits(.isHeader)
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
                }.buttonStyle(AppButtonStyle()).tint(Palette.mint)
                ScrollView {
                    VStack(alignment: .leading, spacing: 17) {
                        let mapped = businesses.filter { matches($0.name) }
                        if !businesses.isEmpty {
                            sourceGroup("Competitors", count: mapped.count, symbol: "building.2") {
                                ForEach(mapped) { business in
                                    HStack(spacing: 4) {
                                        sourceButton(business.name, selected: selectedCompetitor == business.id,
                                            subtitle: business.platforms.isEmpty ? business.publisherStatus : nil,
                                            platforms: business.platforms.count > 1 ? Array(business.platforms.dropFirst()) : []) {
                                            store.focusedCompetitorID = business.id
                                            store.focusedTargetID = nil
                                            store.selectedReference = nil
                                            store.followingFilter = Filter.accounts.rawValue
                                            showSources = false
                                        } mark: {
                                            FollowingBrandMark(name: business.name, officialURL: officialURL(for: business), size: 30)
                                                .overlay(alignment: .bottomTrailing) { cornerBadge(business.platforms.first) }
                                        }
                                        Menu {
                                            Button("Set official link…") {
                                                officialLink = officialURL(for: business)?.absoluteString ?? ""
                                                if showSources {
                                                    editAfterSources = business
                                                    showSources = false
                                                } else {
                                                    editingBusiness = business
                                                }
                                            }
                                        } label: { Image(systemName: "ellipsis").frame(width: 20) }
                                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                                            .accessibilityLabel("Manage \(business.name)")
                                    }
                                }
                            }
                        }
                        sources(kind: "Accounts", symbol: "person.crop.circle", account: true)
                        sources(kind: "Topics", symbol: "number", account: false)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(13)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(Palette.conversationPaper.opacity(0.75), in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Palette.border.opacity(0.75)).allowsHitTesting(false))
        }.padding(.top, 15).padding(.bottom, 17)
    }

    @ViewBuilder private func cornerBadge(_ platform: Platform?) -> some View {
        if let platform {
            PlatformBadge(platform: platform, size: 13)
                .padding(1).background(Palette.conversationPaper, in: RoundedRectangle(cornerRadius: 3))
                .offset(x: 3, y: 2)
        }
    }

    private func sources(kind: String, symbol: String, account: Bool) -> some View {
        let targets = store.projectTargets.filter { ($0.profileURL != nil) == account && matches($0.displayName) }
        return sourceGroup(kind, count: targets.count, symbol: symbol) {
            ForEach(targets) { target in
                HStack(spacing: 4) {
                    sourceButton(target.displayName, selected: store.focusedTargetID == target.id) {
                        store.focusedTargetID = target.id
                        store.focusedCompetitorID = nil
                        store.selectedReference = nil
                        store.followingFilter = (account ? Filter.accounts : Filter.topics).rawValue
                        showSources = false
                    } mark: {
                        Group {
                            if account {
                                FollowingBrandMark(name: target.displayName, avatarData: target.avatarData, size: 30)
                            } else {
                                Image(systemName: "number").font(.system(size: 12)).foregroundStyle(Palette.mint)
                                    .frame(width: 30, height: 30).background(Palette.mint.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                            }
                        }.overlay(alignment: .bottomTrailing) { cornerBadge(target.platform) }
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
            VStack(spacing: 3) { content }.padding(.top, 7)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                Text(title).font(AppFont.ui(14, weight: .semibold))
                Text(count.formatted()).font(AppFont.ui(11, weight: .medium)).foregroundStyle(Palette.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Palette.elevated, in: Capsule())
            }
        }.padding(9).tint(Palette.secondary)
            .background(Palette.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
    }

    private func officialURL(for business: Business) -> URL? {
        ResearchSource.publicURL(store.project?.competitorLinks?[business.linkKey])
            ?? ResearchSource.publicURL(business.product?.website)
            ?? ResearchSource.publicURL(business.name)
    }

    private func officialURL(for item: ReferenceItem, in rows: [Business]? = nil) -> URL? {
        (rows ?? businesses).first(where: { item.competitorIDs.contains($0.id) || $0.legacyIDs.contains(item.id) })
            .flatMap { officialURL(for: $0) }
    }

    private func sourceButton<Mark: View>(_ name: String, selected: Bool, subtitle: String? = nil,
                                         platforms: [Platform] = [],
                                         action: @escaping () -> Void, @ViewBuilder mark: () -> Mark) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                mark()
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(AppFont.ui(14, weight: .semibold)).lineLimit(1)
                    if let subtitle { Text(subtitle).font(AppFont.ui(11)).foregroundStyle(Palette.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
                ForEach(platforms) { platform in
                    PlatformBadge(platform: platform, size: 14).help(platform.rawValue)
                }
            }.padding(.vertical, 6).padding(.horizontal, 5)
                .contentShape(Rectangle())
                .background(selected ? Palette.mint.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

@MainActor
private final class FollowingLogoCache {
    static let shared = FollowingLogoCache()
    private let images = NSCache<NSURL, NSImage>()
    private var pending: [URL: Task<NSImage?, Never>] = [:]
    private var failures: [URL: Date] = [:]

    func image(for link: URL) async -> NSImage? {
        if let image = images.object(forKey: link as NSURL) { return image }
        if let request = pending[link] { return await request.value }
        if let failure = failures[link], Date().timeIntervalSince(failure) < 300 { return nil }
        let request = Task { () -> NSImage? in
            guard let client = try? ResearchClient(),
                  let icon = try? await client.sourceIcon(link)
            else { return nil }
            return await ReferenceThumbnailCache.download(icon, maxPixels: 128)
        }
        pending[link] = request
        let result = await request.value
        pending[link] = nil
        if let result {
            images.countLimit = 100
            images.setObject(result, forKey: link as NSURL)
            failures[link] = nil
        } else {
            if failures.count >= 150 { failures.removeAll() }
            failures[link] = Date()
        }
        return result
    }
}

private struct FollowingBrandMark: View {
    let name: String
    var officialURL: URL?
    var avatarData: Data?
    let size: CGFloat
    @State private var logo: NSImage?
    @Environment(\.colorScheme) private var scheme

    private var color: Color {
        let colors = BrandColor.allCases
        let hash = name.lowercased().unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        return colors[Int(UInt(bitPattern: hash) % UInt(colors.count))].color
    }

    var body: some View {
        Group {
            if let image = avatarData.flatMap(NSImage.init(data:)) ?? logo {
                Image(nsImage: image).resizable().scaledToFit()
                    .background(Palette.surface)
            } else {
                Text(String(name.first(where: { $0.isLetter || $0.isNumber }) ?? "?").uppercased())
                    .font(AppFont.ui(size * 0.45, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x33294A)).frame(width: size, height: size)
                    .background(color.opacity(scheme == .dark ? 0.88 : 0.7))
            }
        }.frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .accessibilityHidden(true)
            .task(id: officialURL) {
                logo = nil
                if avatarData == nil, let officialURL {
                    let image = await FollowingLogoCache.shared.image(for: officialURL)
                    if !Task.isCancelled { logo = image }
                }
            }
    }
}

private struct FollowingPostIdentity: View {
    let item: ReferenceItem
    let officialURL: URL?
    let avatarData: Data?
    var detail = false

    var body: some View {
        HStack(spacing: 11) {
            FollowingBrandMark(name: item.author, officialURL: officialURL, avatarData: avatarData, size: detail ? 44 : 38)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.author).font(AppFont.ui(detail ? 16 : 15, weight: .semibold)).lineLimit(1)
                HStack(spacing: 5) {
                    PlatformBadge(platform: item.platform, size: 14).accessibilityHidden(true)
                    Text(item.platform.rawValue)
                    if let date = item.publicationDate ?? (item.canonicalPublicationID == nil ? item.createdAt : nil) {
                        Text("·")
                        if detail { Text(date, format: .dateTime.month(.abbreviated).day().year()) }
                        else { Text(date, style: .relative).help(date.formatted()) }
                    }
                }.font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
            }
        }
    }
}

private struct FollowingPostCopy: View {
    let item: ReferenceItem
    var detail = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !item.title.isEmpty && item.hasSeparateHeadline {
                Text(item.title).font(AppFont.ui(detail ? 24 : 18, weight: .semibold))
                    .tracking(detail ? -0.45 : -0.2).lineLimit(detail ? nil : 3)
            }
            if !item.excerpt.isEmpty && (!item.hasSeparateHeadline || item.excerpt != item.title) {
                Text(item.readableBody).font(AppFont.ui(detail ? 17 : 15))
                    .foregroundStyle(!detail && item.hasSeparateHeadline ? Palette.secondary : Palette.text)
                    .lineSpacing(detail ? 5 : 3).lineLimit(detail ? nil : 5)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FollowingPostActions: View {
    @Bindable var store: WorkspaceStore
    let item: ReferenceItem
    var detail = false
    private var saved: Bool { store.savedIDs.contains(item.id) }

    var body: some View {
        HStack(spacing: 8) {
            if detail {
                if let url = ResearchSource.publicURL(item.sourceURL) {
                    Link(destination: url) { Label("Open original", systemImage: "arrow.up.right") }
                        .buttonStyle(AppButtonStyle())
                }
                Button { store.toggleSaved(item) } label: {
                    Label(saved ? "Saved" : "Save reference", systemImage: saved ? "bookmark.fill" : "bookmark")
                }.buttonStyle(AppButtonStyle())
            } else {
                IconButton(symbol: saved ? "bookmark.fill" : "bookmark", label: saved ? "Remove saved reference" : "Save reference") {
                    store.toggleSaved(item)
                }
                if let url = ResearchSource.publicURL(item.sourceURL) {
                    Link(destination: url) {
                        Image(systemName: "arrow.up.right").font(.system(size: 12)).frame(width: 25, height: 26)
                    }.buttonStyle(.plain).accessibilityLabel("Open original")
                }
            }
        }
    }
}

private struct FollowingPostMetrics: View {
    let item: ReferenceItem
    var body: some View {
        HStack(spacing: 12) {
            if let value = item.measuredLikes { metric(value, "heart", "Likes") }
            if let value = item.measuredComments { metric(value, "bubble", "Comments") }
            if let value = item.measuredShares { metric(value, "arrowshape.turn.up.right", "Shares") }
            if let value = item.measuredViews { metric(value, "chart.bar.xaxis", "Views") }
            if let value = item.measuredScore { metric(value, "arrow.up", "Score") }
        }.font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
    }

    private func metric(_ value: Int, _ symbol: String, _ label: String) -> some View {
        Label(value.formatted(.number.notation(.compactName)), systemImage: symbol)
            .accessibilityLabel("\(value.formatted()) \(label.lowercased())")
    }
}

private extension ReferenceItem {
    var leadsWithMedia: Bool { platform == .instagram || platform == .tiktok }
    func followingAvatar(in targets: [WatchTarget]) -> Data? {
        let handle = author.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        return targets.first { $0.platform == platform && SocialProfile.handle($0.profileURL) == handle }?.avatarData
    }
}

private struct FollowingPostCard: View {
    @Bindable var store: WorkspaceStore
    let item: ReferenceItem
    let officialURL: URL?
    let wideMedia: Bool
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { store.selectedReference = item } label: {
                VStack(alignment: .leading, spacing: 11) {
                    FollowingPostIdentity(item: item, officialURL: officialURL, avatarData: item.followingAvatar(in: store.projectTargets))
                    FollowingPostContent(item: item, wideMedia: wideMedia)
                }.padding(.top, 15).padding(.bottom, 8).padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("Open publication detail")
            HStack {
                FollowingPostMetrics(item: item)
                Spacer(minLength: 0)
                FollowingPostActions(store: store, item: item)
            }.padding(.horizontal, 15).padding(.bottom, 10)
        }
        .background(hovered ? Palette.selected : Palette.conversationPaper.opacity(0.75),
                    in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Palette.border.opacity(0.82)).allowsHitTesting(false))
        .onHover { hovered = $0 }
    }
}

private struct FollowingPostDetail: View {
    @Bindable var store: WorkspaceStore
    let item: ReferenceItem
    let officialURL: URL?
    let wideMedia: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        identity
                        Spacer(minLength: 20)
                        FollowingPostActions(store: store, item: item, detail: true)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        identity
                        FollowingPostActions(store: store, item: item, detail: true)
                    }
                }
                FollowingPostContent(item: item, detail: true, wideMedia: wideMedia)
                Divider()
                FollowingPostMetrics(item: item)
            }.padding(19).frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.conversationPaper.opacity(0.75), in: RoundedRectangle(cornerRadius: 17))
                .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(Palette.border.opacity(0.9)).allowsHitTesting(false))
                .padding(.horizontal, 22).padding(.bottom, 22)
        }.accessibilityIdentifier("following-post-detail")
    }

    private var identity: some View {
        FollowingPostIdentity(item: item, officialURL: officialURL,
                              avatarData: item.followingAvatar(in: store.projectTargets), detail: true)
    }
}

private struct FollowingPostContent: View {
    let item: ReferenceItem
    var detail = false
    let wideMedia: Bool
    @State private var attachmentRatio: CGFloat?

    var body: some View {
        let sideBySide = item.leadsWithMedia && wideMedia && (attachmentRatio.map { $0 < 1 } ?? item.hasVideo)
        let layout = sideBySide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: detail ? 22 : 16))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: detail ? 15 : 11))
        layout {
            if item.leadsWithMedia { attachment(sideBySide: sideBySide) }
            if detail { FollowingPostCopy(item: item, detail: true).textSelection(.enabled) }
            else { FollowingPostCopy(item: item) }
            if !item.leadsWithMedia { attachment(sideBySide: false) }
        }
    }

    private func attachment(sideBySide: Bool) -> some View {
        FollowingAttachment(item: item, detail: detail, onRatioChange: { attachmentRatio = $0 })
            .frame(maxWidth: sideBySide ? (detail ? 330 : 276) : .infinity, alignment: .leading)
    }
}

private struct FollowingAttachment: View {
    let item: ReferenceItem
    var detail = false
    let onRatioChange: (CGFloat?) -> Void
    @State private var loadedPreview: NSImage?
    @State private var recordedVideo = false
    private var key: String { item.sourceURL ?? item.id }
    private var preview: NSImage? { loadedPreview ?? ReferenceThumbnailCache.shared.cached(key) }
    @State private var playbackRatio: CGFloat?

    private var isVideo: Bool { item.hasVideo || recordedVideo || ReferenceThumbnailCache.shared.mediaType(key) == "video" }
    private var knownRatio: CGFloat? { isVideo || preview != nil ? ratio : nil }
    private var ratio: CGFloat {
        if let playbackRatio { return playbackRatio }
        if let preview, preview.size.width > 0, preview.size.height > 0 {
            return preview.size.width / preview.size.height
        }
        return item.leadsWithMedia ? 9.0 / 16 : 16.0 / 9
    }

    private var posterWidth: CGFloat {
        if ratio < 1 { return detail ? 330 : 276 }
        return isVideo ? .infinity : ratio * (detail ? 590 : 510)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if detail && isVideo {
                Color.clear.aspectRatio(ratio, contentMode: .fit)
                    .overlay {
                        var video = item
                        let _ = video.category = "Video"
                        NativeReferenceMedia(reference: video, onAspectRatioChange: { playbackRatio = $0 })
                    }.frame(maxWidth: ratio < 1 ? 330 : .infinity)
                    .background(Palette.elevated)
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if let preview {
                Image(nsImage: preview).resizable().aspectRatio(ratio, contentMode: .fit)
                    .frame(maxWidth: posterWidth)
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                    .overlay {
                        if isVideo {
                            Image(systemName: "play.fill").font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white).frame(width: 43, height: 43)
                                .background(.black.opacity(0.66), in: Circle())
                                .accessibilityLabel("Video")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if isVideo {
                Label("Video", systemImage: "play.rectangle").font(AppFont.ui(12, weight: .medium))
                    .foregroundStyle(Palette.secondary).padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Palette.elevated, in: RoundedRectangle(cornerRadius: 7))
            } else {
                Color.clear.frame(height: 0).accessibilityHidden(true)
            }
        }
        .onChange(of: knownRatio, initial: true) { _, newRatio in onRatioChange(newRatio) }
        .task(id: item.sourceURL ?? item.id) {
            guard item.thumbnailURL != nil || isVideo || item.platform == .x || item.category == "Image" else { return }
            let loaded = await ReferenceThumbnailCache.shared.load(item, key: key)
            if !Task.isCancelled {
                loadedPreview = loaded
                recordedVideo = ReferenceThumbnailCache.shared.mediaType(key) == "video"
            }
        }
    }
}
