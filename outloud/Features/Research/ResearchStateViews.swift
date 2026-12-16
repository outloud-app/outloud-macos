import SwiftUI
import AVKit

struct NativeResearchStatus: View {
    @Bindable var store: WorkspaceStore
    var body: some View {
        if let id = store.selectedProjectID, let error = store.researchErrors[id] {
            HStack(spacing: 12) {
                Image(systemName: store.researchNeedsDetails.contains(id) ? "text.badge.plus" : "wifi.exclamationmark").foregroundStyle(Palette.secondary)
                if error.localizedCaseInsensitiveContains("credit") { Button("Buy credits") { store.openSettings(.billing) } }
                Text(error).font(AppFont.ui(12)).foregroundStyle(Palette.secondary).lineLimit(3)
                Spacer()
                if store.researchNeedsDetails.contains(id) {
                    Button("Update product details") { store.showProjectBrief = true }.buttonStyle(AppButtonStyle())
                } else {
                    Button("Try again") { store.refreshResearch() }.buttonStyle(AppButtonStyle())
                }
            }.padding(15).background(Palette.surface).padding(.horizontal,22).padding(.bottom,12)
        } else if let message = coverageMessage {
            Text(message)
                .font(AppFont.ui(12))
                .foregroundStyle(Palette.secondary)
                .lineLimit(1)
                .padding(.horizontal, 22)
                .padding(.bottom, 8)
        }
    }

    private var coverageMessage: String? {
        if let state = store.project?.researchState {
            if let notice = state.notice { return notice }
            let section: ResearchSection = store.page == .conversations ? .conversations :
                (store.discoveryLane == "Competitors" && store.area != .home ? .competitors : .forYou)
            if state.sections[section.rawValue]?.status == "partial" { return "Some results are still unavailable." }
            if state.sections[section.rawValue]?.status == "blocked" { return "This section could not finish collecting posts." }
        }
        if let id = store.selectedProjectID {
            return store.researchCoverage[id]?.quality_report?.acquisitionMessage(conversations: store.page == .conversations)
        }
        return nil
    }
}

/// One gentle sweep over the placeholder shapes. No opacity pulsing or timers
/// survive once loading ends; Reduce Motion keeps the placeholders static.
struct ResearchShimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var motionReduced: Bool {
        #if DEBUG
        return reduceMotion || ProcessInfo.processInfo.environment["OUTLOUD_PREVIEW_REDUCE_MOTION"] == "1"
        #else
        return reduceMotion
        #endif
    }
    func body(content: Content) -> some View {
        content.overlay {
            if !motionReduced {
                GeometryReader { geometry in
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                        let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.1) / 2.1
                        LinearGradient(colors: [.clear, .white.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: geometry.size.width * 0.65, height: geometry.size.height * 2)
                            .rotationEffect(.degrees(12))
                            .offset(x: geometry.size.width * (phase * 2.2 - 0.8), y: -geometry.size.height / 2)
                    }
                }.mask(content).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

struct ResearchSkeletonTile: View {
    var conversations = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if conversations {
                HStack(spacing: 9) {
                    Circle().fill(Palette.elevated).frame(width: 25, height: 25)
                    Capsule().fill(Palette.elevated).frame(width: 110, height: 10)
                }
            } else {
                RoundedRectangle(cornerRadius: 10).fill(Palette.elevated).aspectRatio(1.15, contentMode: .fit)
            }
            RoundedRectangle(cornerRadius: 4).fill(Palette.elevated).frame(height: 12)
            RoundedRectangle(cornerRadius: 4).fill(Palette.elevated).frame(maxWidth: conversations ? 360 : 140).frame(height: 12)
            if conversations { Capsule().fill(Palette.elevated).frame(width: 95, height: 9).padding(.top, 5) }
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.border.opacity(0.4)))
            .accessibilityHidden(true)
    }
}

struct ResearchSkeletonGrid: View {
    var conversations = false
    var columns = 4
    var count = 6
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: columns), spacing: 16) {
            ForEach(0..<count, id: \.self) { _ in ResearchSkeletonTile(conversations: conversations) }
        }.modifier(ResearchShimmer())
            .accessibilityElement(children: .ignore).accessibilityLabel(conversations ? "Loading conversations" : "Loading project references")
    }
}

struct NativeResearchSkeleton: View {
    var conversations = false
    var body: some View {
        ScrollView {
            ResearchSkeletonGrid(conversations: conversations, columns: conversations ? 1 : 4, count: conversations ? 3 : 8)
                .padding(.horizontal, 28).padding(.vertical, 12)
        }
    }
}

private struct ReferencePlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.videoGravity = .resizeAspect
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player = nil
    }
}

struct NativeReferenceMedia: View {
    let reference: ReferenceItem
    var onAspectRatioChange: ((CGFloat) -> Void)?
    @State private var player: AVPlayer?
    @State private var webURL: URL?
    @State private var webReady = false
    @State private var playbackAttempt = 0
    @State private var unavailable = false

    var body: some View {
        ZStack {
            if let player {
                ReferencePlayerView(player: player)
            } else if let webURL {
                PlatformMediaEmbed(url: webURL, platform: reference.platform,
                                   publicationID: mediaID(webURL)) { ratio in
                    webReady = true
                    onAspectRatioChange?(ratio)
                } onFailure: {
                    failPlayback()
                }
                .id(webURL)
                .opacity(webReady ? 1 : 0.01)
                .allowsHitTesting(webReady)
                .task(id: webURL) {
                    try? await Task.sleep(for: .seconds(16))
                    if !Task.isCancelled && !webReady { failPlayback() }
                }
                if !webReady { poster.allowsHitTesting(false) }
            } else {
                poster
            }
        }
        .background(Palette.elevated)
        .clipped()
        .task(id: playbackAttempt) {
            if playbackAttempt > 0 { await startPlayback() }
        }
        .onDisappear { player?.pause() }
    }

    private var poster: some View {
        ReferenceArtwork(reference: reference)
            .overlay {
                if reference.hasVideo, !reference.isExample {
                    if unavailable {
                        VStack(spacing: 9) {
                            Text("Video unavailable").font(AppFont.ui(13, weight: .semibold))
                            Button("Retry playback") {
                                unavailable = false
                                playbackAttempt += 1
                            }.buttonStyle(AppButtonStyle())
                        }.padding(12).background(Palette.elevated, in: RoundedRectangle(cornerRadius: 13))
                    } else if playbackAttempt > 0 {
                        ProgressView().controlSize(.regular).tint(.white)
                            .frame(width: 58, height: 58).background(.black.opacity(0.65), in: Circle())
                            .accessibilityLabel("Loading video")
                    } else {
                        Button { playbackAttempt += 1 } label: {
                            Image(systemName: "play.fill").font(.system(size: 21, weight: .semibold))
                                .offset(x: 1).foregroundStyle(.white).frame(width: 62, height: 62)
                                .background(.black.opacity(0.66), in: Circle())
                                .overlay(Circle().strokeBorder(.white.opacity(0.5)))
                        }.buttonStyle(.plain).accessibilityLabel("Play video")
                    }
                }
            }
    }

    private func startPlayback() async {
        let direct = ResearchSource.publicURL(reference.videoURL)
        var candidate: AVPlayer?
        if let direct { candidate = await readyPlayer(direct) }
        if candidate == nil, [.instagram, .x].contains(reference.platform), !Task.isCancelled,
           let original = reference.sourceURL, let client = try? ResearchClient(),
           let refreshed = try? await client.preview(original, includeVideo: true),
           let asset = ResearchSource.publicURL(refreshed.video), asset != direct {
            candidate = await readyPlayer(asset)
        }
        guard !Task.isCancelled else { return }
        if let candidate {
            player = candidate
            candidate.play()
            if let update = onAspectRatioChange, let asset = candidate.currentItem?.asset,
               let tracks = try? await asset.loadTracks(withMediaType: .video), let track = tracks.first,
               let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) {
                let displaySize = size.applying(transform)
                let ratio = abs(displaySize.width / displaySize.height)
                if ratio.isFinite && ratio > 0 { update(ratio) }
            }
            for await _ in NotificationCenter.default.notifications(named: .AVPlayerItemFailedToPlayToEndTime,
                                                                       object: candidate.currentItem) {
                if !Task.isCancelled { player = nil; loadOfficialPlayer() }
                return
            }
        } else {
            loadOfficialPlayer()
        }
    }

    private func loadOfficialPlayer() {
        webReady = false
        switch reference.platform {
        case .tiktok:
            webURL = PlatformMediaEmbed.publicPostURL(reference.sourceURL, platform: .tiktok)
        case .instagram:
            webURL = PlatformMediaEmbed.instagramURL(reference.sourceURL)
        case .x:
            webURL = PlatformMediaEmbed.xURL(reference.sourceURL)
        default: break
        }
        if webURL == nil { failPlayback() }
    }

    private func mediaID(_ url: URL) -> String {
        guard reference.platform == .tiktok, let id = url.path.split(separator: "/").last,
              id.allSatisfy({ $0.isASCII && $0.isNumber }) else { return "" }
        return String(id)
    }

    private func failPlayback() {
        unavailable = true
        webReady = false
        webURL = nil
    }

    private func readyPlayer(_ url: URL) async -> AVPlayer? {
        let candidate = AVPlayer(url: url)
        for _ in 0..<16 {
            if Task.isCancelled || candidate.currentItem?.status == .failed { return nil }
            if candidate.currentItem?.status == .readyToPlay { return candidate }
            try? await Task.sleep(for: .milliseconds(150))
        }
        return nil
    }
}

struct ReferenceMetrics: View {
    let reference: ReferenceItem
    var body: some View {
        HStack(spacing: 12) {
            if let views = reference.measuredViews { Text("\(views.formatted()) views") }
            if let likes = reference.measuredLikes { Text("\(likes.formatted()) likes") }
            if let comments = reference.measuredComments { Text("\(comments.formatted()) comments") }
        }.font(AppFont.ui(11)).foregroundStyle(Palette.secondary)
    }
}
