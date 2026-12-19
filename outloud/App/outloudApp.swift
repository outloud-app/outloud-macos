//
//  outloudApp.swift
//  outloud
//
//  Created by wire-j on 29/10/2026.
//

import SwiftUI

extension Notification.Name {
    static let outloudCloseProject = Notification.Name("OutloudCloseProject")
    static let outloudNewProject = Notification.Name("OutloudNewProject")
    static let outloudImportProject = Notification.Name("OutloudImportProject")
    static let outloudShowSettings = Notification.Name("OutloudShowSettings")
    static let outloudWorkspaceAction = Notification.Name("OutloudWorkspaceAction")
    static let outloudExitFullScreen = Notification.Name("OutloudExitFullScreen")
}

struct WorkspaceProjectFocusKey: FocusedValueKey { typealias Value = Bool }
struct ProjectCreationFocusKey: FocusedValueKey { typealias Value = Bool }
extension FocusedValues {
    var outloudCanCreate: Bool? {
        get { self[ProjectCreationFocusKey.self] }
        set { self[ProjectCreationFocusKey.self] = newValue }
    }
    var outloudHasProject: Bool? {
        get { self[WorkspaceProjectFocusKey.self] }
        set { self[WorkspaceProjectFocusKey.self] = newValue }
    }
}

@main
struct outloudApp: App {
    @FocusedValue(\.outloudHasProject) private var hasProject
    @FocusedValue(\.outloudCanCreate) private var canCreate
    init() {
        AppFont.register()
        _ = AppUpdater.shared
    }
    #if DEBUG
    @NSApplicationDelegateAdaptor(PreviewCaptureDelegate.self) private var previewCapture
    #endif
    var body: some Scene {
        Window("Outloud", id: "workspace") {
            #if DEBUG
            if let phase = ProcessInfo.processInfo.environment["OUTLOUD_RELEASE_CHECK"],
               ProcessInfo.processInfo.environment["OUTLOUD_QA_MODE"] == "1",
               ProcessInfo.processInfo.environment["OUTLOUD_TEST_LICENSING"] == "1",
               LicenseEnvironment.mode == "test" {
                ProgressView("Checking test workspace…").task { await ReleaseCheck.run(phase) }
            } else if LicenseEnvironment.customerLab || ProcessInfo.processInfo.environment["OUTLOUD_TEST_LICENSING"] == "1" {
                EarlyAccessRootView()
            } else { ContentView() }
            #else
            EarlyAccessRootView()
            #endif
        }
        .defaultSize(width: 1080, height: 760)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Project…") { NotificationCenter.default.post(name: .outloudNewProject, object: nil) }
                    .keyboardShortcut("n", modifiers: [.command, .shift]).disabled(canCreate != true)
                Button("Import Project…") { NotificationCenter.default.post(name: .outloudImportProject, object: nil) }.disabled(canCreate != true)
                Button("Close Project") { NotificationCenter.default.post(name: .outloudCloseProject, object: nil) }
                    .keyboardShortcut("w", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { NotificationCenter.default.post(name: .outloudShowSettings, object: nil) }
                    .keyboardShortcut(",", modifiers: .command).disabled(hasProject != true)
            }
            CommandGroup(replacing: .help) {
                Button("Outloud Help") { NSWorkspace.shared.open(SupportLinks.help) }
                Button("About Outloud") { NSApp.orderFrontStandardAboutPanel(nil) }
            }
            CommandGroup(after: .newItem) {
                Group {
                Button("Add Reference…") { action("reference") }.keyboardShortcut("i", modifiers: [.command, .shift])
                Button("Add Account or Topic…") { action("source") }
                }.disabled(hasProject != true)
            }
            CommandGroup(before: .toolbar) {
                Group {
                Button("Home") { action("home") }.keyboardShortcut("1", modifiers: .command)
                Button("Discover") { action("Discover") }.keyboardShortcut("2", modifiers: .command)
                Button("Conversations") { action("Conversations") }.keyboardShortcut("3", modifiers: .command)
                Button("Saved") { action("Saved") }.keyboardShortcut("4", modifiers: .command)
                Button("Go Back") { action("back") }.keyboardShortcut("[", modifiers: .command)
                Divider()
                Button("Search Project…") { action("search") }
                Button("Refresh Research") { action("refresh") }.keyboardShortcut("r", modifiers: .command)
                }.disabled(hasProject != true)
            }
            #if !DEBUG
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { AppUpdater.shared.check() }
            }
            #endif
        }

    }
    private func action(_ name: String) {
        NotificationCenter.default.post(name: .outloudWorkspaceAction, object: name)
    }
}

#if DEBUG
@MainActor private enum ReleaseCheck {
    // Runs in place of the UI with isolated QA Keychain entries and no customer workspace.
    static func run(_ phase: String) async {
        let env = ProcessInfo.processInfo.environment
        let license = LicenseController.shared
        defer { NSApp.terminate(nil) }
        do {
            guard env["OUTLOUD_LICENSE_API_URL"] == "http://127.0.0.1:48734",
                  env["OUTLOUD_RESEARCH_API_URL"] == "http://127.0.0.1:48735",
                  let id = UUID(uuidString: env["OUTLOUD_QA_DRAFT"] ?? "") else { throw ResearchError.configuration }
            let client = try ResearchClient()
            if phase == "activate" {
                guard let key = env["OUTLOUD_QA_KEY"], let proof = env["OUTLOUD_QA_PROOF"] else { throw ResearchError.activation }
                try license.keepPreview(proof, for: id)
                let summary = try await client.lockedSummary(proof)
                guard summary.credits == 0, summary.sections == ["conversations"] else { throw ResearchError.response }
                await license.activate(key)
                guard license.unlocked else { throw ResearchError.activation }
                let usage = try await client.researchUsage()
                guard usage.included == 3000, usage.project_limit == 3, usage.saved_projects == 0 else { throw ResearchError.response }
                _ = try await client.claimPreview(proof, credits: summary.credits)
                // Terminate without persisting the returned ID to exercise recovery on restart.
            } else {
                await license.restore()
                guard phase == "recover", license.unlocked, let proof = license.previewProof(for: id) else { throw ResearchError.activation }
                let remote = try await client.claimPreview(proof, credits: 0)
                let usage = try await client.researchUsage()
                guard usage.included == 3000, usage.saved_projects == 1, usage.held == 0 else { throw ResearchError.response }
                try await client.delete(remote, name: "QA preview")
                guard try await client.researchUsage().saved_projects == 0 else { throw ResearchError.response }
                license.clearPreview(for: id)
                try await license.deactivate()
                guard !license.unlocked else { throw ResearchError.activation }
            }
            print("PASS release check " + phase)
        } catch {
            print("FAIL release check " + phase + " " + error.localizedDescription)
        }
    }
}
#endif
