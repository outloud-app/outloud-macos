import AppKit
import Observation
import UniformTypeIdentifiers

@MainActor @Observable
final class WorkspaceStore {
    var page: WorkspacePage = .discover
    var area: GlobalArea = .workspace
    var showGlobalSearch = false
    var searchText = ""
    var researchTopic = ""
    var discoveryLane = "For You"
    var focusedTargetID: UUID?
    var focusedCompetitorID: String?
    var followingFilter: FollowingFilter = .all
    var projects: [Project] = []
    var redactedFeed = false
    var quota: ResearchClient.ResearchUsage?
    var projectLimit: Int? {
        if let quota { return quota.project_limit }
        switch LicenseController.shared.planID {
        case "launch": return 1
        case "founding", "growth": return 3
        default: return nil
        }
    }
    var usedProjects: Int { max(projects.count, quota?.saved_projects ?? 0) }
    var atProjectLimit: Bool { projectLimit.map { usedProjects >= $0 } ?? false }

    func refreshQuota() async {
        guard LicenseController.shared.unlocked, let usage = try? await ResearchClient().researchUsage(),
              !Task.isCancelled else { return }
        quota = usage
    }

    var selectedProjectID: UUID?
    var references: [ReferenceItem] = []
    var savedIDs: Set<String> = []
    var drafts: [StudioDraft] = []
    var watchTargets: [WatchTarget] = []
    var selectedReference: ReferenceItem?
    var editingDraftID: UUID?
    var showProjectForm = false
    var showProjectBrief = false
    var aboutSection = "Overview"
    var keywordFocusID = UUID()
    var showImportForm = false
    var showDraftForm = false
    var showSettings = false
    var settingsSection: WorkspaceSettingsSection = .general
    var discoverOpenedFromHome = false
    var showFollowingForm = false
    var persistenceError: String?
    var importProjectMessage: String?
    var isResearching: Bool { researchingProjectID != nil && researchingProjectID == selectedProjectID }
    var researchingProjectID: UUID?
    var researchErrors: [UUID: String] = [:]
    var researchCoverage: [UUID: ResearchWorkspaceReply.Results] = [:]
    var researchNeedsDetails: Set<UUID> = []
    private var researchGeneration = 0
    private(set) var preparingProjectID: UUID?
    private var selectionBeforePreparation: UUID?
    var preparationMilestones: [String: String] = [:]
    private(set) var preparationReady = false
    var isHydrating = false
    private var hydrationTask: Task<Void, Never>?
    private var researchTask: Task<Void, Never>?
    private var fileURL: URL?

    init(inMemory: Bool = false, storageURL: URL? = nil) {
        if let storageURL {
            fileURL = storageURL
        } else if !inMemory {
            do {
                let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                             appropriateFor: nil, create: true)
                    .appendingPathComponent("Outloud", isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                fileURL = directory.appendingPathComponent("workspace-v1" + LicenseEnvironment.fixtureSuffix + ".json")
                #if DEBUG
                if LicenseEnvironment.customerLab {
                    fileURL = directory.appendingPathComponent(LicenseEnvironment.welcomeDemo ? "welcome-workspace-v1.json" : "sandbox-workspace-v1.json")
                }
                #endif
            } catch { persistenceError = "Your workspace couldn't be opened: \(error.localizedDescription)" }
        }
        if let fileURL, FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                let snapshot = try JSONDecoder().decode(WorkspaceSnapshot.self, from: Data(contentsOf: fileURL))
                guard snapshot.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
                restore(snapshot)
            } catch {
                // Preserve unreadable workspaces instead of replacing them with fixtures.
                self.fileURL = nil
                persistenceError = "Your saved workspace couldn't be read. It has been preserved. Changes in this session won't be saved."
                area = .projects
            }
        } else if inMemory { restore(ExampleWorkspace.make()) }
        else { area = .projects }
        area = .projects
    }

    var project: Project? { projects.first { $0.id == selectedProjectID } }
    var projectReferences: [ReferenceItem] { references.filter { $0.projectID == selectedProjectID } }
    var projectDrafts: [StudioDraft] {
        drafts.filter { $0.projectID == selectedProjectID }.sorted { $0.updatedAt > $1.updatedAt }
    }
    var savedReferences: [ReferenceItem] { projectReferences.filter { savedIDs.contains($0.id) } }
    var projectTargets: [WatchTarget] { watchTargets.filter { $0.projectID == selectedProjectID } }

    private func restore(_ snapshot: WorkspaceSnapshot) {
        projects = snapshot.projects.map { project in
            var updated = project
            if let values = project.competitors {
                updated.competitors = CompetitorNames.parse(values.joined(separator: "\n"))
            }
            return updated
        }
        selectedProjectID = projects.contains(where: { $0.id == snapshot.selectedProjectID })
            ? snapshot.selectedProjectID : projects.first?.id
        references = snapshot.references
        savedIDs = snapshot.savedIDs
        drafts = snapshot.drafts
        watchTargets = snapshot.watchTargets
    }

    @discardableResult
    func persist() -> Bool {
        persist(includingPreparation: false)
    }

    private func persist(includingPreparation: Bool) -> Bool {
        guard let fileURL else { return persistenceError == nil }
        let provisional = includingPreparation ? nil : preparingProjectID
        let savedReferences = references.filter { $0.projectID != provisional }
        let snapshot = WorkspaceSnapshot(projects: projects,
                                         selectedProjectID: provisional != nil ? selectionBeforePreparation : selectedProjectID,
                                         references: savedReferences,
                                         savedIDs: provisional != nil ? savedIDs.intersection(savedReferences.map(\.id)) : savedIDs,
                                         drafts: drafts.filter { $0.projectID != provisional },
                                         watchTargets: watchTargets.filter { $0.projectID != provisional })
        do {
            try JSONEncoder().encode(snapshot).write(to: fileURL, options: .atomic)
            if !snapshot.projects.isEmpty && provisional == nil && fileURL.lastPathComponent.hasPrefix("workspace-v1") {
                UserDefaults.standard.set(true, forKey: LicenseEnvironment.firstProjectKey + ".completed")
            }
            persistenceError = nil
            return true
        } catch {
            persistenceError = "Changes couldn't be saved: \(error.localizedDescription)"
            return false
        }
    }

    private enum ProjectLimitError: Error { case reached }

    func chooseProjectArchive() {
        guard !atProjectLimit else {
            importProjectMessage = "All project slots are in use. Check your plan in Settings."
            return
        }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, size <= 30_000_000 else { throw CocoaError(.fileReadTooLarge) }
            let snapshot = try JSONDecoder().decode(WorkspaceSnapshot.self, from: Data(contentsOf: url))
            if let existing = try importProject(snapshot) {
                importProjectMessage = "\(existing.name) is already in Recent projects."
            }
        } catch {
            importProjectMessage = persistenceError ?? "Couldn’t import this project file."
        }
    }

    @discardableResult
    func importProject(_ archive: WorkspaceSnapshot) throws -> Project? {
        guard !atProjectLimit else { throw ProjectLimitError.reached }
        guard archive.version == 1, archive.projects.count == 1, var project = archive.projects.first,
              !project.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              archive.references.allSatisfy({ $0.projectID == project.id }),
              archive.drafts.allSatisfy({ $0.projectID == project.id }),
              archive.watchTargets.allSatisfy({ $0.projectID == project.id }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if let existing = projects.first(where: { $0.id == project.id }) { return existing }
        let ids = Set(archive.references.map(\.id))
        let draftsIDs = Set(archive.drafts.map(\.id))
        let targetsIDs = Set(archive.watchTargets.map(\.id))
        guard ids.count == archive.references.count, draftsIDs.count == archive.drafts.count,
              targetsIDs.count == archive.watchTargets.count,
              ids.isDisjoint(with: references.map(\.id)), draftsIDs.isDisjoint(with: drafts.map(\.id)),
              targetsIDs.isDisjoint(with: watchTargets.map(\.id)),
              archive.savedIDs.isSubset(of: ids),
              archive.drafts.allSatisfy({ $0.referenceID.map(ids.contains) ?? true }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        project.remoteResearchID = nil
        project.initialResearchPending = false
        if let supplied = project.competitors {
            project.competitors = CompetitorNames.parse(supplied.joined(separator: "\n"))
        }
        projects.insert(project, at: 0)
        references.append(contentsOf: archive.references)
        drafts.append(contentsOf: archive.drafts)
        watchTargets.append(contentsOf: archive.watchTargets)
        savedIDs.formUnion(archive.savedIDs)
        guard persist() else {
            projects.removeFirst()
            references.removeLast(archive.references.count)
            drafts.removeLast(archive.drafts.count)
            watchTargets.removeLast(archive.watchTargets.count)
            savedIDs.subtract(archive.savedIDs)
            throw CocoaError(.fileWriteUnknown)
        }
        return nil
    }

    func selectProject(_ id: UUID, settleWindow: Bool = false) {
        selectProject(id, settleWindow: settleWindow, saveSelection: true)
    }

    private func selectProject(_ id: UUID, settleWindow: Bool = false, saveSelection: Bool) {
        discoverOpenedFromHome = false
        showSettings = false
        area = .home
        showProjectBrief = false
        researchTopic = ""
        discoveryLane = "For You"
        selectedProjectID = id
        selectedReference = nil
        editingDraftID = nil
        searchText = ""
        focusedTargetID = nil
        focusedCompetitorID = nil
        followingFilter = .all
        if researchingProjectID != id {
            researchTask?.cancel()
            researchGeneration += 1
            researchingProjectID = nil
        }
        guard saveSelection else { return }
        if settleWindow {
            // Keep the feed and its media out of the native window resize transaction.
            isHydrating = true
            hydrationTask?.cancel()
            hydrationTask = Task { [weak self] in
                while ProjectWindowMorph.isTransitioning && !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(30))
                }
                guard let self, !Task.isCancelled else { return }
                isHydrating = false
                guard selectedProjectID == id, area != .projects else { return }
                saveSelectionAndResumeResearch(id)
            }
        } else {
            saveSelectionAndResumeResearch(id)
        }
    }

    private func saveSelectionAndResumeResearch(_ id: UUID) {
        persist()
        if project?.remoteResearchID != nil, project?.followedSourcesChanged != true, researchingProjectID != id {
            refreshResearch(retry: false, attachOnly: true)
        }
    }

    func openPreparedProject() {
        guard let id = preparingProjectID, let index = projects.firstIndex(where: { $0.id == id }) else { return }
        preparationReady = false
        projects[index].initialResearchPending = false
        guard persist(includingPreparation: true) else {
            projects[index].initialResearchPending = true
            researchErrors[id] = persistenceError ?? "The project couldn’t be saved."
            return
        }
        preparingProjectID = nil
        selectionBeforePreparation = nil
        showProjectForm = false
        isHydrating = true
        ProjectWindowMorph.prepareWorkspace()
        selectProject(id, saveSelection: false)
        hydrationTask?.cancel()
        hydrationTask = Task {
            while ProjectWindowMorph.isTransitioning && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(30))
            }
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled else { return }
            isHydrating = false
        }
    }

    @discardableResult
    func deleteProject(_ id: UUID, confirmedName: String) -> Bool {
        guard let project = projects.first(where: { $0.id == id }), confirmedName == project.name else { return false }
        if selectedProjectID == id {
            if area != .projects { closeProject() }
            else { researchTask?.cancel(); researchGeneration += 1; researchingProjectID = nil }
            selectedProjectID = nil
        }
        removeProjectRecords(id)
        persist()
        return true
    }

    private func removeProjectRecords(_ id: UUID) {
        let referenceIDs = Set(references.filter { $0.projectID == id }.map(\.id))
        projects.removeAll { $0.id == id }
        references.removeAll { $0.projectID == id }
        savedIDs.subtract(referenceIDs)
        drafts.removeAll { $0.projectID == id }
        watchTargets.removeAll { $0.projectID == id }
        researchErrors[id] = nil
        researchCoverage[id] = nil
        researchNeedsDetails.remove(id)
    }

    func editResearchKeywords() {
        aboutSection = "Research"
        keywordFocusID = UUID()
        selectedReference = nil; editingDraftID = nil
        area = .workspace; showProjectBrief = true
    }

    func updateBrief(id: UUID, name: String, description: String, audience: String, website: String, color: BrandColor, platform: String, status: String, keywords: [String], competitors: [String], iconURL: String? = nil, iconData: Data? = nil, replaceIcon: Bool = false, iconCustomized: Bool? = nil) {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return }
        let previous = projects[index]
        let researchChanged = previous.name != name || previous.description != description || previous.audience != audience
            || previous.website != website || previous.productPlatform != platform || previous.launchStatus != status
            || (previous.researchKeywords ?? []) != keywords || (previous.competitors ?? []) != competitors
        projects[index].iconCustomized = iconCustomized ?? (previous.website == website ? previous.iconCustomized : false)
        projects[index].name = name
        projects[index].description = description
        projects[index].audience = audience
        let sameWebsite = projects[index].website == website
        projects[index].iconURL = replaceIcon ? iconURL : iconURL ?? (sameWebsite ? projects[index].iconURL : nil)
        projects[index].iconData = replaceIcon ? iconData : iconData ?? (sameWebsite ? projects[index].iconData : nil)
        projects[index].website = website
        projects[index].brandColor = color
        projects[index].productPlatform = platform
        projects[index].launchStatus = status
        projects[index].researchKeywords = keywords
        projects[index].competitors = competitors
        if researchChanged { projects[index].followedSourcesChanged = true }
        guard persist() else { projects[index] = previous; return }
        if researchChanged {
            if researchingProjectID == id {
                researchTask?.cancel()
                researchGeneration += 1
                researchingProjectID = nil
            }
        }
    }

    func beginProjectCreation() {
        guard !atProjectLimit, !showProjectForm, preparingProjectID == nil, !ProjectWindowMorph.isTransitioning else { return }
        ProjectWindowMorph.begin(fromStarter: area == .projects)
        showProjectForm = true
    }

    func closeProject() {
        guard !ProjectWindowMorph.isTransitioning, area != .projects || showProjectForm else { return }
        if preparingProjectID != nil {
            returnToProjectSetup()
            return
        }
        ProjectWindowMorph.prepareReturn()
        showProjectForm = false
        hydrationTask?.cancel()
        isHydrating = false
        researchTask?.cancel()
        researchGeneration += 1
        researchingProjectID = nil
        selectedReference = nil
        editingDraftID = nil
        searchText = ""
        showProjectBrief = false
        showSettings = false
        area = .projects
    }

    func returnToProjectSetup() {
        guard let id = preparingProjectID, !ProjectWindowMorph.isTransitioning else { return }
        ProjectWindowMorph.prepareReturn()
        researchTask?.cancel()
        researchGeneration += 1
        researchingProjectID = nil
        removeProjectRecords(id)
        selectedProjectID = selectionBeforePreparation
        selectionBeforePreparation = nil
        preparationMilestones = [:]
        preparationReady = false
        preparingProjectID = nil
        persist()
    }

    var focusedConversationID: String?

    func navigate(_ page: WorkspacePage) {
        discoverOpenedFromHome = false
        showSettings = false
        area = .workspace
        showProjectBrief = false
        selectedReference = nil
        editingDraftID = nil
        focusedConversationID = nil
        self.page = page
    }

    var canGoBack: Bool {
        showSettings || selectedReference != nil || (area == .workspace && page == .discover && discoverOpenedFromHome)
    }

    func goBack() {
        if showSettings { showSettings = false }
        else if selectedReference != nil { selectedReference = nil }
        else if area == .workspace && page == .discover && discoverOpenedFromHome { showHome() }
    }

    func showHome() {
        discoverOpenedFromHome = false
        showSettings = false
        showProjectBrief = false
        selectedReference = nil
        editingDraftID = nil
        area = .home
    }

    func openDiscoverFromHome(lane: String) {
        let fromHome = area == .home
        navigate(.discover)
        discoveryLane = lane
        discoverOpenedFromHome = fromHome
    }

    func openFollowingFromHome() {
        focusedTargetID = nil
        focusedCompetitorID = nil
        followingFilter = .all
        navigate(.following)
    }

    func openSettings(_ section: WorkspaceSettingsSection = .general) {
        settingsSection = section
        showSettings = true
    }

    @discardableResult
    func addProject(name: String, description: String, audience: String, website: String, color: BrandColor, platform: String = "Mac", status: String = "unlaunched", keywords: [String] = [], competitors: [String] = [], iconURL: String? = nil, iconData: Data? = nil, prepareWorkspace: Bool = false) -> Bool {
        guard preparingProjectID == nil else { return false }
        guard !atProjectLimit else { persistenceError = "Your plan’s project limit has been reached."; return false }
        var project = Project(name: name.trimmingCharacters(in: .whitespacesAndNewlines), description: description,
                              audience: audience, website: website, brandColor: color)
        project.productPlatform = platform
        project.launchStatus = status
        project.researchCategory = "other"
        project.researchKeywords = keywords
        project.competitors = competitors
        project.iconURL = iconURL
        project.iconData = iconData
        if prepareWorkspace { project.initialResearchPending = true }
        let previousSelection = selectedProjectID
        projects.append(project)
        selectedProjectID = project.id
        if prepareWorkspace {
            guard persist(includingPreparation: true) else {
                projects.removeLast()
                selectedProjectID = previousSelection
                return false
            }
            selectionBeforePreparation = previousSelection
            preparingProjectID = project.id
            preparationMilestones = [:]
            showProjectForm = true
            ProjectWindowMorph.preparePreparation()
            refreshResearch(retry: false)
        } else {
            guard persist() else {
                projects.removeLast()
                selectedProjectID = previousSelection
                return false
            }
            page = .discover
            selectProject(project.id)
        }
        return true
    }

    func cacheProjectIcons() async {
        for candidate in projects where candidate.iconCustomized != true && candidate.iconData == nil && (candidate.iconURL != nil || !candidate.website.isEmpty) {
            guard !Task.isCancelled else { return }
            var url = candidate.iconURL
            if url == nil, let client = try? ResearchClient(), let metadata = try? await client.metadata(candidate.website) { url = metadata.icon }
            guard let url, let data = try? await ProjectIconAsset.download(url), !Task.isCancelled,
                  let index = projects.firstIndex(where: { $0.id == candidate.id }), projects[index].iconData == nil,
                  projects[index].iconCustomized != true, projects[index].website == candidate.website, projects[index].iconURL == candidate.iconURL else { continue }
            projects[index].iconURL = url
            projects[index].iconData = data
            persist()
        }
    }

    var requestedSection: String?
    var confirmResearch = false
    func refreshResearch(retry: Bool = true, attachOnly: Bool = false, confirmed: Bool = false) {
        if retry && !confirmed {
            requestedSection = nil
            guard let project, let remote = project.remoteResearchID else { confirmResearch = true; return }
            Task {
                let saved = try? await ResearchClient().schedule(remote)
                guard selectedProjectID == project.id, !showSettings else { return }
                if let saved, saved.enabled, saved.paused != true, !saved.intervals.isEmpty {
                    refreshResearch(retry: false, attachOnly: true)
                } else { confirmResearch = true }
            }
            return
        }
        let section = confirmed ? requestedSection : nil
        requestedSection = nil
        guard let project, !project.isExample, researchingProjectID != project.id else { return }
        researchTask?.cancel()
        researchGeneration += 1
        let generation = researchGeneration
        let projectID = project.id
        let deadline = Date().addingTimeInterval(ResearchClient.researchWindow)
        if !attachOnly { researchingProjectID = projectID }
        researchErrors[projectID] = nil
        researchNeedsDetails.remove(projectID)
        if preparingProjectID == projectID { preparationMilestones = ["product": "active"] }
        researchTask = Task {
            defer { if researchGeneration == generation { researchingProjectID = nil } }
            do {
                let client = try ResearchClient()
                let remoteID: String
                if let existing = project.remoteResearchID, !retry || project.followedSourcesChanged != true {
                    remoteID = existing
                }
                else {
                    remoteID = try await client.prepare(project, targets: watchTargets.filter { $0.projectID == projectID })
                    guard !Task.isCancelled, researchGeneration == generation,
                          let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
                    projects[index].remoteResearchID = remoteID
                    projects[index].followedSourcesChanged = false
                    if !persist(includingPreparation: true) {
                        throw ResearchError.rejected(persistenceError ?? "The project couldn’t be saved.")
                    }
                }
                let choice = UserDefaults.standard.string(forKey: "researchModel")
                let final = try await client.load(remoteID, deadline: deadline, model: choice, retry: retry, attachOnly: attachOnly, section: section) { [weak self] state in
                    guard let self, !Task.isCancelled, self.researchGeneration == generation else { return }
                    if self.preparingProjectID == projectID, let milestones = state.milestones {
                        self.preparationMilestones = milestones
                    }
                    if state.status == "running", let partial = state.workspace {
                        self.applyResearch(partial, to: projectID, preservingExisting: true)
                    }
                }
                guard !Task.isCancelled, researchGeneration == generation,
                      let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
                if let workspace = final.workspace {
                    applyResearch(workspace, to: projectID, preservingExisting: final.status != "complete")
                }
                let state = projects[index].researchState
                projects[index].researchState = ResearchProjectState(sections: state?.sections ?? [:],
                    competitors: state?.competitors ?? [:], targets: state?.targets ?? [], notice: final.error, status: final.status)
                if preparingProjectID != projectID {
                    projects[index].initialResearchPending = false
                    guard persist() else { throw ResearchError.rejected(persistenceError ?? "The project couldn’t be saved.") }
                }
                if final.status == "failed" {
                    researchErrors[projectID] = final.error ?? ResearchError.response.localizedDescription
                } else if preparingProjectID == projectID {
                    researchErrors[projectID] = nil
                    preparationReady = true
                }
            } catch {
                if !attachOnly, !Task.isCancelled, researchGeneration == generation {
                    if preparingProjectID == projectID {
                        preparationMilestones = preparationMilestones.mapValues { $0 == "active" ? "failed" : $0 }
                    }
                    researchErrors[projectID] = error.localizedDescription
                    if case ResearchError.invalidBrief = error { researchNeedsDetails.insert(projectID) }
                }
            }
        }
    }

    func applyResearch(_ workspace: ResearchWorkspaceReply, to projectID: UUID, preservingExisting: Bool = false) {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
        if workspace.results.quality_report != nil { researchCoverage[projectID] = workspace.results }
        let delivery = workspace.results.delivery.flatMap { $0.version == 1 ? $0 : nil }
        let previous = projects[index].researchState
        if let delivery {
            projects[index].researchState = ResearchProjectState(sections: delivery.sections,
                competitors: preservingExisting ? (previous?.competitors ?? [:]).merging(delivery.competitors ?? [:]) { _, new in new }
                    : delivery.competitors ?? [:],
                targets: delivery.competitor_targets ?? previous?.targets ?? [],
                notice: workspace.results.notice, status: previous?.status)
        }
        let matched = workspace.references(projectID: projectID)
        if matched.isEmpty {
            if preparingProjectID != projectID, projects[index].researchState != previous { persist() }
            return
        }
        let projectItems = references.filter { $0.projectID == projectID && $0.retrievedFromResearch == true }
        let legacyByURL = Dictionary(grouping: projectItems.compactMap { item in
            PublicationIdentity.key(item.sourceURL).map { ($0, item) }
        }, by: \.0)
        let existingByID = Dictionary(projectItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let draftReferences = Set(drafts.filter { $0.projectID == projectID }.compactMap(\.referenceID))
        var updated = references
        var aliases: [String: String] = [:]
        if !preservingExisting {
            updated.removeAll { $0.projectID == projectID && $0.retrievedFromResearch == true &&
                !savedIDs.contains($0.id) && !draftReferences.contains($0.id) && $0.conversationStatus == nil }
        }
        var positions = Dictionary(updated.enumerated().map { ($0.element.id, $0.offset) },
                                   uniquingKeysWith: { first, _ in first })
        for var item in matched {
            let siblings = delivery == nil ? [] : PublicationIdentity.key(item.sourceURL)
                .flatMap { legacyByURL[$0]?.map(\.1) } ?? []
            let previousItem = existingByID[item.id] ?? siblings.first(where: {
                savedIDs.contains($0.id) || draftReferences.contains($0.id)
            }) ?? siblings.first
            if let previousItem {
                // Keep the local identity used by Saved, drafts and conversation notes.
                item.id = previousItem.id
                item.conversationStatus = previousItem.conversationStatus ?? siblings.compactMap(\.conversationStatus).first
                for sibling in siblings where sibling.id != item.id { aliases[sibling.id] = item.id }
                if item.isIndexedOnly && !previousItem.isIndexedOnly {
                    var original = previousItem
                    original.conversationStatus = item.conversationStatus
                    original.canonicalPublicationID = item.canonicalPublicationID
                    original.indexedText = item.indexedText
                    original.sectionMemberships = (previousItem.sectionMemberships ?? [:])
                        .merging(item.sectionMemberships ?? [:]) { old, _ in old }
                    item = original
                } else if preservingExisting, let memberships = item.sectionMemberships {
                    item.sectionMemberships = (previousItem.sectionMemberships ?? [:]).merging(memberships) { _, new in new }
                }
            }
            if let position = positions[item.id] { updated[position] = item }
            else {
                positions[item.id] = updated.count
                updated.append(item)
            }
        }
        if !aliases.isEmpty {
            updated.removeAll { aliases[$0.id] != nil }
            for (old, canonical) in aliases where savedIDs.remove(old) != nil { savedIDs.insert(canonical) }
            for index in drafts.indices {
                if let previousID = drafts[index].referenceID, let canonical = aliases[previousID] {
                    drafts[index].referenceID = canonical
                }
            }
        }
        let changed = updated != references || projects[index].researchState != previous || !aliases.isEmpty
        references = updated
        if changed, preparingProjectID != projectID { persist() }
    }

    func searchReferences(_ query: String) -> [ReferenceItem] {
        let words = query.split(whereSeparator: \.isWhitespace)
        let products = project?.researchState?.competitors ?? [:]
        return projectReferences.filter { item in
            let names = item.competitorIDs.compactMap { products[$0]?.name }
            let haystack = ([item.title, item.excerpt, item.author, item.indexedText ?? ""] + names + (item.matchedTopics ?? []))
                .joined(separator: " ")
            return words.allSatisfy { haystack.localizedStandardContains(String($0)) }
        }
    }

    func sectionReferences(_ section: ResearchSection) -> [ReferenceItem] {
        let items = projectReferences.filter { $0.belongs(to: section) }
        guard let ids = project?.researchState?.sections[section.rawValue]?.publication_ids else { return items }
        let byID = Dictionary(items.compactMap { item in item.canonicalPublicationID.map { ($0, item) } },
                              uniquingKeysWith: { first, _ in first })
        let received = Set(ids)
        return ids.compactMap { byID[$0] } + items.filter { !received.contains($0.canonicalPublicationID ?? "") }
    }

    func setConversationStatus(_ reference: ReferenceItem, status: String) {
        guard let index = references.firstIndex(where: { $0.id == reference.id && $0.projectID == selectedProjectID }) else { return }
        references[index].conversationStatus = status
        persist()
    }

    func toggleSaved(_ reference: ReferenceItem) {
        if savedIDs.contains(reference.id) { savedIDs.remove(reference.id) }
        else { savedIDs.insert(reference.id) }
        persist()
    }

    func importReference(title: String, url: String, note: String, platform: Platform) {
        guard let projectID = selectedProjectID else { return }
        references.insert(ReferenceItem(id: UUID().uuidString, projectID: projectID, platform: platform,
            author: "Imported by you", title: title.trimmingCharacters(in: .whitespacesAndNewlines), excerpt: note,
            category: platform == .reddit ? "Conversation" : "Reference", isCompetitor: false, artwork: 6,
            sourceURL: url.isEmpty ? nil : url, isExample: false,
            hook: "Add your observations about the opening here.",
            approach: "This is a manually imported reference. Automatic analysis isn't connected yet.",
            adaptation: "What is useful about this approach, and how could you express it originally for your audience?"), at: 0)
        persist()
    }

    @discardableResult
    func createDraft(title: String, format: DraftFormat, reference: ReferenceItem? = nil) -> UUID? {
        guard let projectID = selectedProjectID else { return nil }
        let draft = StudioDraft(projectID: projectID, referenceID: reference?.id,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines), format: format,
            body: reference == nil ? "" : "Opening\n[Describe a real problem your audience recognizes.]\n\nYour perspective\n[Explain what you've learned or demonstrate your approach.]\n\nNext step\n[Offer something useful the reader can try.]")
        drafts.insert(draft, at: 0)
        persist()
        return draft.id
    }

    func updateDraft(_ id: UUID, title: String, body: String) {
        guard let index = drafts.firstIndex(where: { $0.id == id }) else { return }
        drafts[index].title = title
        drafts[index].body = body
        drafts[index].updatedAt = Date()
        persist()
    }

    func deleteDraft(_ id: UUID) { drafts.removeAll { $0.id == id }; persist() }

    func updateBrand(_ color: BrandColor) {
        guard let index = projects.firstIndex(where: { $0.id == selectedProjectID }) else { return }
        projects[index].brandColor = color
        persist()
    }

    enum SourceIssue: LocalizedError {
        case noProject, invalid, profile(Platform), duplicate, limit, storage
        var errorDescription: String? {
            switch self {
            case .noProject: "Open a project before adding a source."
            case .invalid: "Enter a name or link with up to 160 characters."
            case .profile(.x): "Enter an X username like @wirebuilds or a profile link such as x.com/wirebuilds."
            case .profile(let platform): "Enter a public \(platform.rawValue) username or profile link."
            case .duplicate: "This source is already in Following for this project."
            case .limit: "This project has reached its 100-source limit."
            case .storage: "The source couldn’t be saved. Try again."
            }
        }
    }

    @discardableResult
    func addTarget(name: String, platform: Platform, isAccount: Bool? = nil) -> Bool {
        (try? saveTarget(name: name, platform: platform, isAccount: isAccount)) != nil
    }

    func saveTarget(name: String, platform: Platform, isAccount: Bool? = nil) throws {
        guard let projectID = selectedProjectID, let index = projects.firstIndex(where: { $0.id == projectID }) else {
            throw SourceIssue.noProject
        }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 160, !name.contains(where: { $0.isNewline }) else { throw SourceIssue.invalid }
        guard projectTargets.count < 100 else { throw SourceIssue.limit }
        // Older programmatic callers use explicit handles or links for accounts and plain text for topics.
        let profile = (isAccount == true || isAccount == nil && (name.hasPrefix("@") || name.contains("/")))
            ? SocialProfile.resolve(name, platform: platform) : nil
        if isAccount == true && profile == nil { throw SourceIssue.profile(platform) }
        guard !projectTargets.contains(where: { target in
            target.platform == (profile?.platform ?? platform)
                && (profile == nil
                    ? target.profileURL == nil && target.name.caseInsensitiveCompare(name) == .orderedSame
                    : target.profileURL != nil && SocialProfile.handle(target.profileURL) == SocialProfile.handle(profile?.url.absoluteString))
        }) else { throw SourceIssue.duplicate }
        let target = WatchTarget(projectID: projectID, name: name, platform: profile?.platform ?? platform, profileURL: profile?.url.absoluteString)
        let previous = projects[index].followedSourcesChanged
        watchTargets.append(target)
        projects[index].followedSourcesChanged = true
        guard persist() else {
            watchTargets.removeLast()
            projects[index].followedSourcesChanged = previous
            throw SourceIssue.storage
        }
        Task { await cacheSourceAvatar(target.id) }
    }

    func cacheSourceAvatars() async {
        for target in watchTargets where target.avatarData == nil { await cacheSourceAvatar(target.id) }
    }
    private func cacheSourceAvatar(_ id: UUID) async {
        guard let target = watchTargets.first(where: { $0.id == id }), target.avatarData == nil,
              let url = target.profileURL, let profile = SocialProfile.resolve(url, platform: target.platform),
              let client = try? ResearchClient(), let metadata = try? await client.metadata(profile.url.absoluteString),
              let image = metadata.profile_image, !image.isEmpty,
              let data = try? await ProjectIconAsset.download(image), !Task.isCancelled,
              let index = watchTargets.firstIndex(where: { $0.id == id }) else { return }
        watchTargets[index].platform = profile.platform
        watchTargets[index].profileURL = profile.url.absoluteString
        watchTargets[index].avatarData = data
        persist()
    }

    func removeTarget(_ id: UUID) {
        guard let removed = watchTargets.first(where: { $0.id == id }) else { return }
        watchTargets.removeAll { $0.id == id }
        if focusedTargetID == id { focusedTargetID = nil }
        if let index = projects.firstIndex(where: { $0.id == removed.projectID }) { projects[index].followedSourcesChanged = true }
        persist()
    }

    func setCompetitorLink(_ link: URL?, for identity: String) {
        guard let index = projects.firstIndex(where: { $0.id == selectedProjectID }) else { return }
        let previous = projects[index].competitorLinks
        var links = previous ?? [:]
        links[identity] = link?.absoluteString
        projects[index].competitorLinks = links.isEmpty ? nil : links
        if !persist() { projects[index].competitorLinks = previous }
    }

    func references(for target: WatchTarget) -> [ReferenceItem] {
        projectReferences.filter { item in
            guard item.platform == target.platform else { return false }
            if target.profileURL != nil {
                guard let expected = SocialProfile.handle(target.profileURL) else { return false }
                let author = item.author.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "@ "))
                    .replacingOccurrences(of: "^u/", with: "", options: .regularExpression)
                let url = URL(string: item.sourceURL ?? "")
                let components = url?.path.split(separator: "/").map(String.init) ?? []
                let host = url?.host?.replacingOccurrences(of: "www.", with: "") ?? ""
                let accountInURL = (target.platform == .x && ["x.com", "twitter.com"].contains(host))
                    || (target.platform == .tiktok && host == "tiktok.com")
                let pathHandle = components.first?.trimmingCharacters(in: CharacterSet(charactersIn: "@")).lowercased()
                return (accountInURL ? pathHandle ?? author : author) == expected
            }
            let text = ([item.title, item.excerpt, item.indexedText ?? ""] + (item.matchedTopics ?? [])).joined(separator: " ").lowercased()
            let words = target.name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            let tokens = Set(text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }))
            return !words.isEmpty && words.allSatisfy { tokens.contains($0) }
        }
    }

    func followingReferences(filter: FollowingFilter = .all, targetID: UUID? = nil,
                             competitorID: String? = nil, legacyCompetitorPostIDs: Set<String> = []) -> [ReferenceItem] {
        var eligible = Set<String>()
        if let competitorID {
            eligible = legacyCompetitorPostIDs
            eligible.formUnion(sectionReferences(.competitors)
                .filter { $0.competitorIDs.contains(competitorID) }.map(\.id))
        } else if let targetID, let target = projectTargets.first(where: { $0.id == targetID }) {
            eligible.formUnion(references(for: target).map(\.id))
        } else {
            if filter != .topics {
                eligible.formUnion(sectionReferences(.competitors).map(\.id))
            }
            for target in projectTargets where filter == .all || (filter == .accounts) == (target.profileURL != nil) {
                eligible.formUnion(references(for: target).map(\.id))
            }
        }
        return projectReferences.filter { eligible.contains($0.id) && !$0.isIndexedOnly }
            .sorted {
                if $0.createdAt == $1.createdAt { return $0.id < $1.id }
                return $0.createdAt > $1.createdAt
            }
    }

    func exportDraft(_ draft: StudioDraft) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = (draft.title.isEmpty ? "Untitled draft" : draft.title)
            .replacingOccurrences(of: "/", with: "-") + ".txt"
        if panel.runModal() == .OK, let url = panel.url {
            do { try draft.body.write(to: url, atomically: true, encoding: .utf8) }
            catch { persistenceError = "Export failed: \(error.localizedDescription)" }
        }
    }
}
