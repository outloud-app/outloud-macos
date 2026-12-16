import Foundation
import AppKit

@main
struct WorkspaceChecks {
    @MainActor static func main() throws {
        if let path = ProcessInfo.processInfo.environment["OUTLOUD_CHECK_RESPONSE_JSON"] {
            let reply = try JSONDecoder().decode(ResearchWorkspaceReply.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("outloud-response-\(UUID()).json")
            defer { try? FileManager.default.removeItem(at: file) }
            let store = WorkspaceStore(storageURL: file)
            let project = Project(name: "Offline research check", description: "A temporary workspace for testing research delivery.", audience: "", website: "")
            store.projects = [project]
            store.selectedProjectID = project.id
            let mapped = reply.references(projectID: project.id)
            store.applyResearch(reply, to: project.id)
            let reopened = WorkspaceStore(storageURL: file).references.filter { $0.projectID == project.id }
            let outputTiers = Dictionary(uniqueKeysWithValues: mapped.map { ($0.id, $0.matchTier) })
            let storedTiers = Dictionary(uniqueKeysWithValues: reopened.map { ($0.id, $0.matchTier) })
            precondition(outputTiers == storedTiers)
            let media = mapped.filter { !$0.isCompetitor && $0.category != "Conversation" }
            let competitors = mapped.filter(\.isCompetitor)
            let discussions = mapped.filter { $0.category == "Conversation" }
            if let lanes = reply.results.quality_report?.lane_counts {
                precondition(lanes["discover"] == media.count)
                precondition(lanes["competitors"] == competitors.count)
                precondition(lanes["conversations"] == discussions.count)
            }
            print("Backend payload decoded, stored and filtered: \(media.count) For You, \(competitors.count) Competitors, \(discussions.count) Conversations")
            return
        }
        func shortfalls(_ reddit: Int, _ x: Int) -> [String] {
            ResearchWorkspaceReply.QualityReport(lane_counts: ["conversations": reddit + x],
                conversation_platform_counts: ["Reddit": reddit, "X": x],
                release_minimum: nil, blockers: nil, retrieval: nil, stopping_condition: nil).conversationShortfalls
        }
        precondition(shortfalls(25, 5).isEmpty)
        precondition(shortfalls(15, 0).isEmpty)
        precondition(shortfalls(0, 14) == ["Conversations 14 of 15"])
        let paused = try JSONDecoder().decode(ResearchWorkspaceReply.QualityReport.self, from: Data(#"{"stopping_condition":"apify_monthly_capacity"}"#.utf8))
        precondition(paused.acquisitionMessage(conversations: true) == "The research provider has reached its monthly allowance.")
        precondition(PlatformMediaEmbed.publicPostURL("https://evil.example/@creator/video/1234567890123456789", platform: .tiktok) == nil)
        precondition(PlatformMediaEmbed.publicPostURL("https://tiktok.com/@creator/video/1234567890123456789?share=1", platform: .tiktok)?.absoluteString == "https://www.tiktok.com/@creator/video/1234567890123456789")
        precondition(PlatformMediaEmbed.xURL("https://twitter.com/creator/status/1234567890123456789")?.host == "platform.twitter.com")
        precondition(PlatformMediaEmbed.xURL("https://x.com.evil.example/creator/status/1234567890123456789") == nil)
        precondition(PlatformMediaEmbed.instagramURL("https://www.instagram.com/reel/source123/")?.absoluteString == "https://www.instagram.com/reel/source123/embed/")
        precondition(PlatformMediaEmbed.instagramURL("https://www.instagram.com/accounts/login/") == nil)
        precondition(PlatformMediaEmbed.instagramURL("https://user:password@www.instagram.com/p/source123/") == nil)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("outloud-checks-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("workspace.json")
        let store = WorkspaceStore(storageURL: file)
        precondition(store.projects.isEmpty && store.references.isEmpty)
        let sample = ExampleWorkspace.make()
        store.projects = sample.projects
        store.selectedProjectID = sample.selectedProjectID
        store.references = sample.references
        let exampleID = store.project!.id
        let reference = store.projectReferences[0]
        store.toggleSaved(reference)
        let draftID = store.createDraft(title: "A real draft", format: .xPost, reference: reference)!
        store.updateDraft(draftID, title: "Edited", body: "Original content")
        store.addTarget(name: "Habit building", platform: .reddit)
        store.addProject(name: "Second project", description: "Another product", audience: "Developers", website: "", color: .peach, iconURL: "https://example.com/product.png")
        precondition(store.projectReferences.isEmpty && store.projectDrafts.isEmpty && store.savedReferences.isEmpty)
        precondition(store.projectTargets.isEmpty)
        precondition(store.followingReferences().isEmpty)
        store.importReference(title: "Reference", url: "https://example.com", note: "My notes", platform: .web)
        precondition(store.projectReferences.count == 1 && !store.projectReferences[0].isExample)
        let restored = WorkspaceStore(storageURL: file)
        precondition(restored.projects.count == 2 && restored.project?.brandColor == .peach)
        precondition(restored.project?.iconURL == "https://example.com/product.png")
        precondition(restored.projectReferences.count == 1)
        restored.selectProject(exampleID)
        precondition(restored.savedReferences.count == 1)
        precondition(restored.projectDrafts.first?.body == "Original content")
        precondition(restored.projectDrafts.first?.title == "Edited")
        precondition(restored.projectTargets.count == 1)
        let sourceBrief = ResearchBrief(project: restored.project!, targets: restored.watchTargets)
        precondition(sourceBrief.followed_sources.count == 1)
        precondition(sourceBrief.followed_sources[0].kind == "topic")
        let otherBrief = ResearchBrief(project: restored.projects.first { $0.id != exampleID }!, targets: restored.watchTargets)
        precondition(otherBrief.followed_sources.isEmpty)
        restored.addTarget(name: "Habit building", platform: .reddit)
        precondition(restored.projectTargets.count == 1) // no duplicate subscriptions
        let referencesBeforeFollowingCheck = restored.references
        var accountTarget = WatchTarget(projectID: exampleID, name: "@maker", platform: .x)
        accountTarget.profileURL = "https://x.com/maker"
        let accountBrief = ResearchBrief(project: restored.project!, targets: [accountTarget])
        precondition(accountBrief.followed_sources[0].kind == "account")
        var accountPost = restored.projectReferences[0]
        accountPost.platform = .x; accountPost.author = "someoneelse"
        accountPost.sourceURL = "https://x.com/maker/status/1234567890"
        restored.references.append(accountPost)
        precondition(restored.references(for: accountTarget).contains { $0.sourceURL == accountPost.sourceURL })
        accountPost.sourceURL = "https://x.com/notmaker/status/1234567891"
        restored.references = [accountPost]
        precondition(restored.references(for: accountTarget).isEmpty)
        restored.references = referencesBeforeFollowingCheck
        restored.deleteDraft(draftID)
        precondition(WorkspaceStore(storageURL: file).projectDrafts.isEmpty)
        let corrupt = directory.appendingPathComponent("corrupt.json")
        let original = Data("preserve these bytes".utf8)
        try original.write(to: corrupt)
        let recovery = WorkspaceStore(storageURL: corrupt)
        precondition(recovery.persistenceError != nil)
        recovery.addProject(name: "Unsaved", description: "", audience: "", website: "", color: .mint)
        let preserved = try Data(contentsOf: corrupt)
        precondition(preserved == original)
        // Legacy snapshots remain readable after adding remote research fields.
        let legacyData = try JSONEncoder().encode(sample)
        let legacy = try JSONDecoder().decode(WorkspaceSnapshot.self, from: legacyData)
        precondition(legacy.projects.first?.remoteResearchID == nil)
        precondition(legacy.references.first?.thumbnailURL == nil)
        precondition(legacy.references.first?.matchTier == nil)
        let resultJSON = #"""
        {"id":"workspace123","results":{"discover":[
            {"id":"video1","platform":"X","kind":"Video","match_tier":"adjacent","title":"Real video","author":"Creator","url":"https://example.com/video","summary":"Source caption","competitor":false,"metrics":{"views":42000,"likes":820,"comments":40,"provider":"apify","checked_at":"2026-11-06T05:00:00Z"},"published_at":"2026-11-06T05:00:00.123Z","media":{"type":"video","url":"https://example.com/video.mp4","poster":"https://example.com/poster.jpg"}},
            {"id":"locked","platform":"X","kind":"Text","title":"Locked","author":"Creator","url":"https://example.com/locked","summary":"Do not expose","competitor":false,"locked":true},
            {"id":"unsafe","platform":"X","kind":"Text","title":"Unsafe","author":"Creator","url":"file:///private/data","summary":"Do not open","competitor":false}
        ],"conversations":[
            {"id":"need1","platform":"Reddit","kind":"Discussion","match_tier":"category","title":"Need a solution","author":"Person","url":"https://example.com/discussion","summary":"Unresolved problem","competitor":false},
            {"id":"pitch","platform":"Reddit","kind":"Discussion","title":"Buy my tool","author":"Vendor","url":"https://example.com/promotion","summary":"Promotion","competitor":true}
        ]}}
        """#
        let response = try JSONDecoder().decode(ResearchWorkspaceReply.self, from: Data(resultJSON.utf8))
        let projectID = restored.selectedProjectID!
        let mapped = response.references(projectID: projectID)
        precondition(mapped.count == 2)
        precondition(mapped[0].videoURL == "https://example.com/video.mp4")
        precondition(mapped[0].thumbnailURL == "https://example.com/poster.jpg")
        precondition(mapped[0].platform == .x && mapped[0].matchTier == .adjacent)
        precondition(mapped[1].matchTier == .category)
        precondition(mapped[0].transcript == nil)
        precondition(mapped[0].measuredViews == 42000 && mapped[0].measuredLikes == 820)
        precondition(mapped[1].measuredViews == nil)
        precondition(mapped[1].category == "Conversation") // No section property in payload.
        precondition(mapped[0].createdAt.timeIntervalSince1970 > 1_790_000_000)
        precondition(ResearchSource.publicURL("https://user:password@example.com") == nil)
        precondition(ResearchSource.publicURL("https://example.com:8080") == nil)
        restored.applyResearch(response, to: projectID)
        restored.setConversationStatus(mapped[1], status: "lead")
        restored.applyResearch(response, to: projectID)
        precondition(restored.references.first(where: { $0.id == mapped[1].id })?.conversationStatus == "lead")
        let persistedResearch = WorkspaceStore(storageURL: file).references
        precondition(persistedResearch.first(where: { $0.id == mapped[1].id })?.conversationStatus == "lead")
        precondition(persistedResearch.first(where: { $0.id == mapped[0].id })?.matchTier == .adjacent)
        restored.setConversationStatus(mapped[1], status: "new")
        let empty = try JSONDecoder().decode(ResearchWorkspaceReply.self, from: Data(#"{"id":"workspace123","results":{"discover":[],"conversations":[]}}"#.utf8))
        let retainedBeforePartial = restored.projectReferences.count
        restored.applyResearch(empty, to: projectID, preservingExisting: true)
        precondition(restored.projectReferences.count == retainedBeforePartial, "Partial refresh must keep visible existing cards")
        restored.applyResearch(empty, to: projectID)
        precondition(restored.references.contains(where: { $0.id == mapped[0].id }), "An empty refresh must preserve unsaved research cards")
        restored.toggleSaved(mapped[0])
        precondition(restored.references.first(where: { $0.id == mapped[1].id })?.conversationStatus == "new")
        // Another project's manual reference survived both refreshes.
        precondition(restored.references.contains(where: { $0.title == "Reference" }))
        restored.updateBrief(id: projectID, name: "Edited product", description: "Product research for a real audience", audience: "Developers", website: "https://example.com", color: .blue, platform: "Web", status: "launched", keywords: ["time spent researching"], competitors: ["Example competitor"])
        let reopened = WorkspaceStore(storageURL: file)
        precondition(reopened.area == .projects)
        precondition(reopened.project?.researchKeywords == ["time spent researching"])
        precondition(reopened.project?.competitors == ["Example competitor"])
        let brief = ResearchBrief(project: reopened.project!)
        let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(brief)) as? [String: Any]
        precondition(payload?["problem"] == nil && payload?["features"] == nil)
        precondition(brief.keywords == ["time spent researching"] && brief.competitors == ["Example competitor"])
        precondition(!ResearchKeywords.valid(" , ， "))
        precondition(ResearchKeywords.valid(String(repeating: "a", count: 100)))
        precondition(!ResearchKeywords.valid(String(repeating: "a", count: 101)))
        precondition(ResearchKeywords.parse("chart，price,Chart, forex") == ["chart", "price", "forex"])
        precondition(ResearchKeywords.parse("a,b,c,d,e,f,g,h,i,j").count == 10)
        reopened.selectProject(projectID)
        reopened.closeProject()
        precondition(reopened.area == .projects && reopened.researchingProjectID == nil && reopened.selectedReference == nil)
        precondition(reopened.project?.id == projectID)
        var briefProject = reopened.project!
        briefProject.description = "An analysis tool"
        do {
            try ResearchClient.validateBrief(briefProject)
            preconditionFailure("A short briefProject description must be identified before making a request")
        } catch ResearchError.invalidBrief(let message) {
            precondition(message.contains("30–1200") && message.contains("Product details"))
        }
        briefProject.description = String(repeating: "a", count: 30)
        try ResearchClient.validateBrief(briefProject)
        briefProject.description = String(repeating: "a", count: 1200)
        try ResearchClient.validateBrief(briefProject)
        briefProject.description += "a"
        do {
            try ResearchClient.validateBrief(briefProject)
            preconditionFailure("Descriptions above 1,200 characters must be rejected")
        } catch ResearchError.invalidBrief { }
        briefProject.description = String(repeating: "a", count: 30)
        let savedKeywords = briefProject.researchKeywords
        briefProject.researchKeywords = []
        do {
            try ResearchClient.validateBrief(briefProject)
            preconditionFailure("Keywords are mandatory even with a usable product description")
        } catch ResearchError.invalidBrief { }
        briefProject.researchKeywords = savedKeywords
        briefProject.productPlatform = "SteamOS"
        precondition(ResearchBrief(project: briefProject).platform == "Other")
        briefProject.productPlatform = "macOS"
        precondition(ResearchBrief(project: briefProject).platform == "Mac")
        let validationReply = Data(#"{"detail":[{"loc":["body","description"],"msg":"String should have at least 30 characters"}]}"#.utf8)
        precondition(ResearchClient.validationMessage(validationReply).contains("product description"))
        let metadata = try JSONDecoder().decode(ResearchClient.Metadata.self, from: Data(#"{"title":"Product","description":"A detailed product summary describing what it does.","icon":"https://example.com/icon.png","details":{"description":"A full publisher description of useful features.","categories":["Productivity"]}}"#.utf8))
        precondition(metadata.icon == "https://example.com/icon.png")
        precondition(metadata.researchDescription.contains("full publisher description") && metadata.researchDescription.contains("Productivity"))
        let legacyMetadata = try JSONDecoder().decode(ResearchClient.Metadata.self, from: Data(#"{"title":"Legacy","description":"A product without a published icon."}"#.utf8))
        precondition(legacyMetadata.icon == nil)
        precondition(ResearchClient.validationMessage(Data(#"{"detail":"This page could not be read."}"#.utf8)) == "This page could not be read.")
        let imageSource = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aPioAAAAASUVORK5CYII=")!
        let localIcon = try ProjectIconAsset.pngData(imageSource)
        precondition(localIcon.starts(with: [137, 80, 78, 71]))
        let iconStore = WorkspaceStore(storageURL: directory.appendingPathComponent("icons.json"))
        iconStore.addProject(name: "Icon check", description: "Help people organise their notes into useful project folders.", audience: "Everyone", website: "https://example.com", color: .mint, iconURL: "https://example.com/icon.png", iconData: localIcon)
        let iconID = iconStore.project!.id
        iconStore.projects[0].remoteResearchID = "existing-research"
        iconStore.updateBrief(id: iconID, name: "Icon check", description: "Help people organise their notes into useful project folders.", audience: "Everyone", website: "https://example.com", color: .lilac, platform: "Mac", status: "unlaunched", keywords: [], competitors: [], iconURL: nil, iconData: localIcon, replaceIcon: true, iconCustomized: true)
        precondition(iconStore.project?.remoteResearchID == "existing-research", "Icon-only edits must not restart research")
        precondition(WorkspaceStore(storageURL: directory.appendingPathComponent("icons.json")).project?.iconData == localIcon)
        iconStore.updateBrief(id: iconID, name: "Icon check", description: "Help people organise their notes into useful project folders.", audience: "Everyone", website: "https://example.com", color: .lilac, platform: "Mac", status: "unlaunched", keywords: [], competitors: [], replaceIcon: true, iconCustomized: true)
        let iconReload = WorkspaceStore(storageURL: directory.appendingPathComponent("icons.json"))
        precondition(iconReload.project?.iconData == nil && iconReload.project?.iconURL == nil && iconReload.project?.iconCustomized == true)
        precondition(CompetitorNames.parse("Alpha\nBeta\nGamma\nDelta\nEpsilon\nAlpha").count == 5)
        precondition(CompetitorNames.parse("TrendIQ, ChartScanner\nTrendIQ") == ["TrendIQ", "ChartScanner"])
        try iconReload.saveTarget(name: "wirebuilds", platform: .x, isAccount: true)
        precondition(iconReload.projectTargets.last?.profileURL == "https://x.com/wirebuilds")
        do {
            try iconReload.saveTarget(name: "https://twitter.com/WireBuilds", platform: .x, isAccount: true)
            preconditionFailure("Aliases for the same X profile should be rejected as duplicates")
        } catch WorkspaceStore.SourceIssue.duplicate {}
        let officialLink = URL(string: "https://example.com/product")!
        iconReload.setCompetitorLink(officialLink, for: "peer")
        precondition(WorkspaceStore(storageURL: directory.appendingPathComponent("icons.json")).project?.competitorLinks?["peer"] == officialLink.absoluteString)
        precondition(SocialProfile.resolve("@designer", platform: .instagram)?.url.absoluteString == "https://www.instagram.com/designer")
        precondition(SocialProfile.resolve("https://instagram.com/designer/", platform: .x)?.platform == .instagram)
        precondition(SocialProfile.resolve("design tools", platform: .x) == nil)
        precondition(SocialProfile.resolve("https://127.0.0.1/person", platform: .x) == nil)
        precondition(SocialProfile.resolve("https://x.com/person/status/123", platform: .x) == nil)
        let deletionFile = directory.appendingPathComponent("deletion.json")
        let deletionStore = WorkspaceStore(storageURL: deletionFile)
        deletionStore.projects = sample.projects
        deletionStore.references = sample.references
        deletionStore.selectProject(sample.projects[0].id)
        precondition(deletionStore.area == .home)
        deletionStore.toggleSaved(sample.references[0])
        _ = deletionStore.createDraft(title: "Delete with project", format: .xPost)
        deletionStore.addTarget(name: "Design topic", platform: .web)
        deletionStore.addProject(name: "Keep me", description: "A description for another project", audience: "Everyone", website: "", color: .mint)
        precondition(deletionStore.area == .home)
        let keptID = deletionStore.selectedProjectID!
        precondition(!deletionStore.deleteProject(sample.projects[0].id, confirmedName: "wrong name"))
        precondition(deletionStore.projects.count == 2)
        precondition(deletionStore.deleteProject(sample.projects[0].id, confirmedName: sample.projects[0].name))
        let deletionReload = WorkspaceStore(storageURL: deletionFile)
        precondition(deletionReload.projects.map(\.id) == [keptID])
        precondition(deletionReload.references.isEmpty && deletionReload.savedIDs.isEmpty && deletionReload.drafts.isEmpty && deletionReload.watchTargets.isEmpty)
        let closeRoutes = WorkspaceStore(storageURL: directory.appendingPathComponent("close-routes.json"))
        closeRoutes.showHome()
        closeRoutes.openDiscoverFromHome(lane: "For You")
        closeRoutes.selectedReference = sample.references.first
        closeRoutes.goBack()
        precondition(closeRoutes.area == .workspace && closeRoutes.selectedReference == nil && closeRoutes.canGoBack)
        closeRoutes.goBack()
        precondition(closeRoutes.area == .home && !closeRoutes.canGoBack)
        closeRoutes.area = .projects
        closeRoutes.closeProject()
        precondition(closeRoutes.area == .projects && !closeRoutes.showProjectForm)
        closeRoutes.beginProjectCreation()
        precondition(closeRoutes.showProjectForm)
        closeRoutes.closeProject()
        precondition(closeRoutes.area == .projects && !closeRoutes.showProjectForm)
        closeRoutes.closeProject()
        precondition(closeRoutes.area == .projects && !closeRoutes.showProjectForm)
        ProjectWindowMorph.isTransitioning = true
        closeRoutes.beginProjectCreation()
        precondition(!closeRoutes.showProjectForm, "Repeated menu commands must not restart an in-flight window transition")
        ProjectWindowMorph.isTransitioning = false

        let preparationFile = directory.appendingPathComponent("project-preparation.json")
        let preparation = WorkspaceStore(storageURL: preparationFile)
        preparation.addProject(name: "Existing project", description: "", audience: "", website: "", color: .mint)
        let originalSelection = preparation.selectedProjectID
        preparation.beginProjectCreation()
        precondition(preparation.addProject(name: "Draft project", description: "A draft that is still being prepared.",
                                            audience: "Writers", website: "", color: .mint, prepareWorkspace: true))
        let cancelledID = preparation.preparingProjectID!
        preparation.importReference(title: "Staged research", url: "https://example.com/post", note: "", platform: .web)
        preparation.toggleSaved(preparation.projectReferences[0])
        let whilePreparing = WorkspaceStore(storageURL: preparationFile)
        precondition(whilePreparing.projects.count == 2 && whilePreparing.projects.last?.initialResearchPending == true)
        precondition(whilePreparing.projects.last?.id == cancelledID)
        precondition(whilePreparing.selectedProjectID == originalSelection && whilePreparing.references.isEmpty && whilePreparing.savedIDs.isEmpty)
        preparation.returnToProjectSetup()
        precondition(WorkspaceStore(storageURL: preparationFile).projects.count == 1)
        precondition(preparation.showProjectForm && preparation.preparingProjectID == nil && preparation.selectedProjectID == originalSelection)
        precondition(!preparation.projects.contains { $0.id == cancelledID } && preparation.references.isEmpty && preparation.savedIDs.isEmpty)
        precondition(preparation.addProject(name: "Finished project", description: "A workspace ready to save and open.",
                                            audience: "Writers", website: "", color: .mint, prepareWorkspace: true))
        let committedID = preparation.preparingProjectID!
        preparation.importReference(title: "Completed research", url: "https://example.com/post", note: "", platform: .web)
        preparation.openPreparedProject()
        let afterPreparation = WorkspaceStore(storageURL: preparationFile)
        precondition(!preparation.showProjectForm && preparation.area == .home && preparation.preparingProjectID == nil)
        precondition(afterPreparation.selectedProjectID == committedID && afterPreparation.project?.initialResearchPending == false)
        precondition(afterPreparation.projects.count == 2 && afterPreparation.projectReferences.count == 1)
        print("Close-route checks passed: repeated launcher close is a no-op; Close Project dismisses setup.")
        print("Project deletion checks passed: exact name required, related records removed, other project preserved after restart. Home is the default on create/open.")
        var legacyProfile = Project(name: String(repeating: "Spotify", count: 12), description: "Legacy brief", audience: "", website: "", brandColor: .mint)
        let baseline = legacyProfile
        precondition(ProjectEditRules.same(legacyProfile, baseline))
        legacyProfile.brandColor = .blue
        precondition(!ProjectEditRules.same(legacyProfile, baseline))
        precondition(ProjectEditRules.issue(legacyProfile, original: baseline, keywords: "") == nil, "Unchanged legacy fields must not block appearance edits")
        legacyProfile.name = "x"
        precondition(ProjectEditRules.issue(legacyProfile, original: baseline, keywords: "") != nil)
        legacyProfile.name = baseline.name
        legacyProfile.researchKeywords = [String(repeating: "a", count: 101)]
        precondition(ProjectEditRules.issue(legacyProfile, original: baseline, keywords: String(repeating: "a", count: 101)) != nil)
        let squareIcon = try ProjectIconAsset.pngData(imageSource, requireSquare: true)
        precondition(!squareIcon.isEmpty)
        let rectangular = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 1, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let rectangularData = rectangular.representation(using: .png, properties: [:])!
        do { _ = try ProjectIconAsset.pngData(rectangularData, requireSquare: true); preconditionFailure("Non-square uploads must be rejected") } catch IconImportError.squareRequired { }
        do { _ = try ProjectIconAsset.pngData(Data(repeating: 0, count: 10_000_001)); preconditionFailure("Oversized images must be rejected") } catch IconImportError.tooLarge { }
        deletionReload.editResearchKeywords()
        precondition(deletionReload.showProjectBrief && deletionReload.aboutSection == "Research")
        try checkVersionedDelivery(at: directory.appendingPathComponent("versioned.json"))
        print("Edit checks passed: dirty-state comparison, legacy Spotify-style profiles, changed-field validation, focused research navigation and icon size/aspect checks.")
        print("Project icon checks passed: image import, local persistence, removal, custom overrides and no research restart for icon edits.")
        print("Product metadata checks passed: publisher descriptions, optional icons, persisted project icons, actionable link errors.")
        print("Research validation checks passed: legacy short descriptions, minimum valid brief, custom platforms, structured rejection messages.")
        print("Project chooser and brief checks passed: restart chooser, persisted keywords/competitors, request mapping, close without data loss.")
        print("Research mapping checks passed: locked/unsafe sources rejected, lane routing, actual media, saved-reference retention, project isolation.")
        print("Workspace checks passed: project isolation, imports, saves, edits, watchlists, restart persistence, deletion, corrupt-file preservation.")
    }

    @MainActor private static func checkVersionedDelivery(at file: URL) throws {
        let store = WorkspaceStore(storageURL: file)
        let project = Project(name: "Stockroom", description: "Inventory research for small stores.", audience: "Store owners", website: "")
        store.projects = [project]
        store.selectedProjectID = project.id
        let legacy = try JSONDecoder().decode(ResearchWorkspaceReply.self, from: Data(#"""
        {"id":"workspace123","results":{"discover":[
          {"id":"old1","platform":"X","kind":"Post","title":"A new barcode scanner","summary":"Firsthand observations","author":"builder","url":"https://twitter.com/builder/status/10921328514","competitor":true},
          {"id":"old2","platform":"X","kind":"Post","title":"A new barcode scanner","summary":"Firsthand observations","author":"builder","url":"https://x.com/builder/status/10921328514/","competitor":true}
        ],"conversations":[]}}
        """#.utf8))
        store.applyResearch(legacy, to: project.id)
        store.toggleSaved(store.projectReferences[0])
        let draftID = store.createDraft(title: "Keep this draft", format: .xPost, reference: store.projectReferences[1])
        let versioned = try JSONDecoder().decode(ResearchWorkspaceReply.self, from: Data(#"""
        {"id":"workspace123","results":{"delivery":{"version":1,
         "sections":{
          "competitors":{"status":"finished","completion_seconds":3,"publication_ids":["text","video"]},
          "conversations":{"status":"partial","completion_seconds":4,"publication_ids":["text","indexed"]},
          "for_you":{"status":"finished","completion_seconds":2,"publication_ids":["video","image"]}},
         "competitors":{"business":{"id":"business","product_name":"InventoryKit","title":"A stock counter"}},
         "competitor_targets":[{"id":"supplied-1","competitor_id":"business","input":"InventoryKit","status":"collected"}],
         "publications":{
          "text":{"id":"text","platform":"X","url":"https://x.com/builder/status/10921328514/","original":{"kind":"Post","title":"New barcode scanner","summary":"We launched a streamlined barcode scanner","author":"builder"},
             "sections":{"conversations":{"retrieval_status":"verified_original","ranking":null},"competitors":{"retrieval_status":"verified_original","ranking":{"score":8,"reason":"Founding team release"},"attribution":[{"competitor_id":"business","publisher_role":"founder","attribution_evidence":["https://example.com/team"]}]}}},
          "video":{"id":"video","platform":"TikTok","url":"https://www.tiktok.com/@builder/video/1234567890987654321/","original":{"kind":"Video","title":"A live demo","author":"builder"},
             "sections":{"for_you":{"retrieval_status":"verified_original"},"competitors":{"retrieval_status":"verified_original"}}},
          "image":{"id":"image","platform":"Instagram","url":"https://www.instagram.com/p/testimage/","original":{"kind":"Image","title":"A still image","author":"builder"},
             "sections":{"for_you":{"retrieval_status":"verified_original"}}},
          "indexed":{"id":"indexed","platform":"Reddit","url":"https://www.reddit.com/r/tools/comments/ab987/sample/","indexed":{"title":"Count items","excerpt":"Spreadsheet alternatives discussed here"},
             "sections":{"conversations":{"retrieval_status":"indexed_only"}}}
        }}}}
        """#.utf8))
        store.applyResearch(versioned, to: project.id)
        let reopened = WorkspaceStore(storageURL: file)
        reopened.selectProject(project.id)
        precondition(reopened.researchingProjectID == nil)
        precondition(reopened.sectionReferences(.competitors).map(\.canonicalPublicationID) == ["text", "video"])
        precondition(reopened.sectionReferences(.conversations).map(\.canonicalPublicationID) == ["text", "indexed"])
        precondition(reopened.sectionReferences(.forYou).map(\.canonicalPublicationID) == ["video"])
        let saved = reopened.savedReferences[0]
        precondition(saved.id.hasSuffix(":old1") && saved.belongs(to: .conversations) && saved.belongs(to: .competitors))
        precondition(reopened.projectDrafts.first(where: { $0.id == draftID })?.referenceID == saved.id)
        precondition(reopened.projectReferences.filter { $0.platform == .x }.count == 1)
        precondition(reopened.searchReferences("barcode InventoryKit").map(\.id) == [saved.id])
        precondition(reopened.searchReferences("spreadsheet").first?.isIndexedOnly == true)
        precondition(saved.sectionMemberships?["competitors"]?.attribution?.first?.publisher_role == "founder")
        precondition(reopened.addTarget(name: "@builder", platform: .x, isAccount: true))
        precondition(reopened.addTarget(name: "spreadsheet", platform: .reddit, isAccount: false))
        precondition(reopened.addTarget(name: "still image", platform: .instagram, isAccount: false))
        precondition(reopened.followingReferences().compactMap(\.canonicalPublicationID).sorted() == ["image", "text", "video"])
        precondition(reopened.followingReferences(filter: .topics).compactMap(\.canonicalPublicationID) == ["image"])
        precondition(reopened.followingReferences(competitorID: "business").compactMap(\.canonicalPublicationID) == ["text"])
        reopened.followingFilter = .topics
        reopened.focusedCompetitorID = "business"
        reopened.focusedTargetID = reopened.projectTargets.first?.id
        reopened.showHome()
        reopened.openFollowingFromHome()
        precondition(reopened.area == .workspace && reopened.page == .following && reopened.followingFilter == .all)
        precondition(reopened.focusedCompetitorID == nil && reopened.focusedTargetID == nil)
        precondition(reopened.addTarget(name: "nutrition tracking", platform: .x, isAccount: false))
        precondition(reopened.researchingProjectID == nil)
        precondition(SupportLinks.contact.path == "wirebuilds@icloud.com")
        precondition(URLComponents(url: SupportLinks.feedback, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "Outloud feedback")
        print("Versioned checks passed: canonical migration, saves and draft references, explicit memberships, ranked order, indexed search, supplied competitors and founder attribution.")
    }

}
