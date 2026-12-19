import SwiftUI

private enum EarlyPalette {
    static let background = Color(red: 0.045, green: 0.045, blue: 0.045)
    static let surface = Color(red: 0.075, green: 0.075, blue: 0.075)
    static let border = Color(white: 0.20)
    static let mint = Color(red: 0.67, green: 0.94, blue: 0.82)
    static let secondary = Color(white: 0.62)
}

struct EarlyAccessRootView: View {
    @State private var license = LicenseController.shared
    @State private var key = ""
    @State private var draftStore: WorkspaceStore?
    @AppStorage(LicenseEnvironment.previewDraftKey) private var draftID = ""
    @State private var previewStore: WorkspaceStore?
    @State private var keyFocused = false
    @State private var selectingPlan = false
    @State private var selectedPlan = ""
    @State private var consent = false
    @State private var inputError = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bellPulse = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var choice = ActivationChoice.project
    @State private var showingPreview = false
    @AppStorage(LicenseEnvironment.firstProjectKey + ".preparing") private var pendingPreparation = false
    private var preparingPreview: Bool { showingPreview && pendingPreparation }
    @State private var entering = false
    @State private var opening: UUID?
    @State private var readyToUnlock = false
    @State private var opportunity = false
    @AppStorage(LicenseEnvironment.firstProjectKey + ".completed") private var onboarded = false
    private var canCreate: Bool { first != nil || (!launcherCompleted && opportunity) }
    private var launcherCompleted: Bool { onboarded || !completedID.isEmpty || !launchStore.projects.isEmpty }
    @State private var reveal = false
    @State private var claiming = false
    @State private var claimError: String?
    @State private var launchStore = WorkspaceStore()
    @State private var completedID = UserDefaults.standard.string(forKey: LicenseEnvironment.firstProjectKey) ?? ""
    private var first: Project? {
        launchStore.projects.first { $0.id.uuidString == completedID }
    }
    private var launcher: Bool { launcherCompleted && !entering && !showingPreview }
    private var website: URL {
        #if DEBUG
        if LicenseEnvironment.mode == "test" { return URL(string: "http://127.0.0.1:48734/buy")! }
        #endif
        return URL(string: "https://tryoutloud.xyz/checkout/#mac")!
    }
    var body: some View {
        Group {
            if license.unlocked && !claiming && claimError == nil {
                ContentView(opening: opening)
                    .blur(radius: reveal && !reduceMotion ? 16 : 0)
                    .onAppear { withAnimation(.easeOut(duration: 0.85)) { reveal = false } }
            } else if let claimError {
                VStack(spacing: 20) {
                    Text(claimError)
                    Button("Retry unlock") { Task { await finishActivation() } }
                    Button("Open launcher") { self.claimError = nil }
                }.padding(36)
            } else if claiming {
                ProgressView(license.unlocked ? "Unlocking your research…" : "Verifying your license…").frame(minWidth: 460, minHeight: 460)
            } else if license.hasCompletedInitialCheck && !license.hasReservation {
                firstRun
            } else if license.hasReservation {
                countdown.padding(42).frame(width: 700, height: 590).preferredColorScheme(.dark)
            } else { restoring }
        }
        .modifier(CreditReturnMonitor())
        .sheet(isPresented: $selectingPlan) { monthlyOptions }
        .sheet(isPresented: Binding(get: { previewStore != nil }, set: { if !$0 { previewStore = nil } })) {
            if let previewStore { LockedResearchSheet(store: previewStore, activated: false) }
        }
        .task {
            #if DEBUG
            if let name = ProcessInfo.processInfo.environment["OUTLOUD_CAPTURE_CHOICE"],
               let option = ActivationChoice(rawValue: name) { choice = option }
            if ProcessInfo.processInfo.environment["OUTLOUD_STORAGE_SELFTEST"] == "1" {
                do { try LicenseController.storageSelfTest(); print("PASS: Data Protection Keychain round trip without a password prompt.") }
                catch { print("FAIL: Keychain self-test: \(error.localizedDescription)") }
                NSApp.terminate(nil)
                return
            }
            if ProcessInfo.processInfo.environment["OUTLOUD_PREVIEW_RESET"] == "1" { license.forget() }
            if let previewKey = ProcessInfo.processInfo.environment["OUTLOUD_PREVIEW_LICENSE_KEY"] {
                await license.activate(previewKey)
            }
            #endif
            await license.restore()
            if launcherCompleted { onboarded = true }
            if !license.unlocked && !launcherCompleted {
                opportunity = (try? await ResearchClient().previewAvailable()) == true
                if !opportunity && choice == .project { choice = .license }
            }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(300)) } catch { return }
                await license.restore()
            }
        }.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await license.restore() }
        }
    }
    private var restoring: some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.small).tint(EarlyPalette.mint)
            Text("Opening Outloud…").font(AppFont.ui(14)).foregroundStyle(EarlyPalette.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 390)
        .accessibilityIdentifier("outloud-restoring")
    }
    private var firstRun: some View {
        ZStack {
            if let draftStore {
                ProjectForm(store: draftStore, draftOnly: true, onDraft: { id in
                    onboarded = true
                    completedID = id.uuidString
                    UserDefaults.standard.set(completedID, forKey: LicenseEnvironment.firstProjectKey)
                    launchStore = draftStore
                    self.draftStore = nil
                    pendingPreparation = true
                    openPreview()
                }, onClose: closeSetup)
            } else if showingPreview, let first {
                LockedWorkspace(project: first, preparing: $pendingPreparation, activate: { ready in
                    readyToUnlock = ready
                    choice = .license
                    entering = true
                    showingPreview = false
                }, purchase: { NSWorkspace.shared.open(website) }, close: { showingPreview = false })
            } else if launcher {
                ProjectWelcomeView(store: launchStore, lockedProject: first, openPreview: openPreview, activate: {
                    choice = .license
                    entering = true
                })
            } else { activation }
        }
        .modifier(ProjectWindowLayout(starter: launcher && draftStore == nil && !reduceTransparency,
                                      setup: draftStore != nil, workspace: showingPreview && !preparingPreview))
        .preferredColorScheme(preparingPreview ? nil : draftStore != nil || showingPreview ? .light : launcher ? nil : .dark)
        #if DEBUG
        .task { await checkWelcomeMotion() }
        #endif
        .background(WorkspaceWindowMode(choosing: !showingPreview || preparingPreview, creating: draftStore != nil,
            preparing: preparingPreview,
            activating: !launcher && !showingPreview && draftStore == nil))
    }

    private func openPreview() {
        if pendingPreparation { ProjectWindowMorph.preparePreparation() }
        else { ProjectWindowMorph.prepareWorkspace() }
        showingPreview = true
    }

    private func openSetup() {
        guard canCreate, !ProjectWindowMorph.isTransitioning, draftStore == nil else { return }
        ProjectWindowMorph.begin(fromStarter: false)
        draftStore = launchStore
    }

    private func closeSetup() {
        guard !ProjectWindowMorph.isTransitioning else { return }
        ProjectWindowMorph.collapse { draftStore = nil }
    }

    #if DEBUG
    @MainActor private func checkWelcomeMotion() async {
        let env = ProcessInfo.processInfo.environment
        guard LicenseEnvironment.welcomeDemo, env["OUTLOUD_PREVIEW_MOTION_CHECK"] == "1",
              env["OUTLOUD_PREVIEW_PATH"] != nil else { return }
        try? await Task.sleep(for: .seconds(1))
        guard let window = ProjectWindowMorph.sourceWindow else { return }
        // Exercise the same off-centre position as a manually moved window.
        if let visible = window.screen?.visibleFrame, visible.width > 1100, visible.height > 870 {
            window.setFrameOrigin(CGPoint(x: visible.midX - window.frame.width / 2 - 100,
                                          y: visible.midY - window.frame.height / 2 + 30))
        }
        let origin = window.frame
        for opening in [true, false] {
            let start = window.frame
            if opening { openSetup() } else { closeSetup() }
            var samples = 0
            var prior = start.width
            for _ in 0..<75 {
                try? await Task.sleep(for: .milliseconds(16))
                let frame = window.frame
                if abs(frame.width - prior) > 0.5 { samples += 1 }
                precondition(abs(frame.midX - origin.midX) <= 1 && abs(frame.midY - origin.midY) <= 1, "Unexpected window movement")
                precondition(opening ? frame.width >= prior - 1 : frame.width <= prior + 1, "Resize reversed direction")
                prior = frame.width
            }
            precondition(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || samples >= 5)
            precondition(!ProjectWindowMorph.isTransitioning && window.contentView?.alphaValue == 1)
            precondition(window.contentView?.superview?.layer?.masksToBounds == true)
            precondition(window.contentView?.superview?.layer?.cornerRadius == WorkspaceWindowMode.panelCornerRadius)
            precondition(opening ? window.frame.width == 850 : window.frame == origin)
            fputs("Welcome motion passed opening=\(opening) samples=\(samples)\n", stderr)
        }
    }
    #endif

    private var activation: some View {
        VStack(spacing: 0) {
            Text(entering ? "Activate Outloud" : "Welcome to Outloud").font(AppFont.ui(28, weight: .semibold)).tracking(-0.8)
            Text(entering ? "Enter your license key or purchase a license." : "Start with your app, or activate your license.")
                .font(AppFont.ui(14)).foregroundStyle(.secondary).padding(.top, 12)
            VStack(spacing: 0) {
                ActivationChoices(choice: $choice, canCreate: canCreate).padding(10)
                if choice == .license {
                    Divider().opacity(0.65)
                    HStack(spacing: 9) {
                        Image(systemName: "key.fill").foregroundStyle(.secondary)
                        LicenseKeyField(text: $key, focused: $keyFocused, enabled: !license.busy, submit: save)
                            .frame(height: 21)
                            // AppKit otherwise redraws the hint in the field editor on focus.
                            .overlay(alignment: .leading) {
                                if key.isEmpty {
                                    Text("License Key")
                                        .font(Font(LicenseKeyField.keyFont))
                                        .foregroundStyle(.white.opacity(0.58))
                                        .padding(.leading, 4)
                                        .allowsHitTesting(false)
                                        .accessibilityHidden(true)
                                }
                            }
                    }
                    .padding(.horizontal, 14).frame(height: 42)
                    .background(keyFocused ? Color.mint.opacity(0.065) : .clear)
                }
            }
            .background(.white.opacity(0.065))
            .clipShape(RoundedRectangle(cornerRadius: 19))
            .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.09)))
            .padding(.top, 32)
            Spacer(minLength: 12)
            if !inputError.isEmpty { Text(inputError).foregroundStyle(.orange).font(AppFont.ui(12)) }
            if choice == .license {
                if !license.continuation.isEmpty {
                    Button("Continue monthly…") { selectedPlan = ""; consent = false; selectingPlan = true }.buttonStyle(.link)
                }

                HStack(spacing: 4) {
                    Image(systemName: "questionmark.circle.fill")
                    Text("Lost your key?")
                    Link("Recover license", destination: SupportLinks.help).foregroundStyle(EarlyPalette.mint)
                }.foregroundStyle(.secondary)
            } else if choice == .project {
                Label(first == nil ? "Describe your app." : "Your project is saved", systemImage: "folder")
                    .foregroundStyle(.secondary)
            } else {
                Label("Activate on up to 2 devices.", systemImage: "laptopcomputer").foregroundStyle(.secondary)
            }
            Button {
                switch choice {
                case .license: save()
                case .project:
                    if first != nil { entering = false; openPreview() }
                    else { openSetup() }
                case .purchase: NSWorkspace.shared.open(website)
                }
            } label: {
                Group {
                    if license.busy { ProgressView().controlSize(.small) }
                    else if choice == .purchase { PurchaseShine() }
                    else { Text(choice == .license ? (readyToUnlock ? "Activate & unlock" : "Activate license") : first == nil ? "Create project" : "Open project") }
                }.font(AppFont.ui(15, weight: .semibold)).frame(width: 236,height: 45)
                    .background(.white.opacity(0.1),in: RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.08)))
            }.buttonStyle(.plain).keyboardShortcut(.defaultAction).padding(.top, 16)
                .disabled(license.busy || (choice == .project && !canCreate) || (choice == .license && key.isEmpty))
                .accessibilityIdentifier(choice == .license ? "outloud-activate" : choice.rawValue)
            if entering { Button("Back to projects") { entering = false }.buttonStyle(.plain).padding(.top, 8) }
        }.font(AppFont.ui(14, weight: .medium)).padding(.horizontal, 56).padding(.vertical, 42)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if reduceTransparency { Color(white: 0.13).ignoresSafeArea() }
                else {
                    WelcomeWindowSurface().ignoresSafeArea()
                        .overlay(Color.black.opacity(0.14).ignoresSafeArea())
                }
            }
            .onChange(of: choice) { _, _ in inputError = "" }
    }

    private func finishActivation() async {
        claiming = true
        claimError = nil
        defer { claiming = false }
        if let first, first.remoteResearchID == nil, license.previewProof(for: first.id) != nil {
            UserDefaults.standard.set(first.id.uuidString, forKey: LicenseEnvironment.previewPendingKey)
        }
        guard let first, first.remoteResearchID == nil, readyToUnlock, let proof = license.previewProof(for: first.id),
              let index = launchStore.projects.firstIndex(where: { $0.id == first.id }) else { return }
        do {
            let remote = try await ResearchClient().claimPreview(proof, credits: 0)
            launchStore.projects[index].remoteResearchID = remote
            guard launchStore.persist() else {
                launchStore.projects[index].remoteResearchID = nil
                throw ResearchError.response
            }
            UserDefaults.standard.removeObject(forKey: LicenseEnvironment.previewPendingKey)
            license.clearPreview(for: first.id)
            opening = first.id
            reveal = true
        } catch { claimError = error.localizedDescription }
    }
    private var monthlyOptions: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Continue with Outloud").font(AppFont.ui(21, weight: .semibold))
            Text("Access starts after payment. Keep your key, projects and purchased credits. If you go over the project limit, choose which projects can run research.")
            Picker("Monthly plan", selection: $selectedPlan) {
                Text("Choose a plan").tag("")
                ForEach(license.continuation.keys.sorted(), id: \.self) { id in
                    if let plan = license.continuation[id] {
                        Text("\(plan.name) · \(plan.price) per month").tag(id)
                    }
                }
            }.onChange(of: selectedPlan) { _, _ in consent = false }
            if let plan = license.continuation[selectedPlan] {
                Text("Saved projects · \(plan.projects.map(String.init) ?? "Unlimited")    Shared monthly credits · \(plan.credits)")
                Text("Included credits expire each month. Cancel renewal in License & Plan. After checkout, activate again using this key.")
                Toggle("I agree to pay \(plan.price) each month until I cancel.", isOn: $consent)
            }
            if !inputError.isEmpty { Text(inputError).foregroundStyle(.orange) }
            HStack {
                Button("Cancel") { selectingPlan = false }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Open checkout") {
                    Task {
                        do {
                            let url = try await license.continueFounder(key, plan: selectedPlan)
                            guard NSWorkspace.shared.open(url) else { throw URLError(.badURL) }
                            selectingPlan = false
                            inputError = ""
                        } catch { inputError = "Couldn’t open checkout. Check for a pending order or contact support." }
                    }
                }.buttonStyle(AppButtonStyle()).disabled(!consent || selectedPlan.isEmpty)
            }
        }.padding(28).frame(width: 490).font(AppFont.ui(14)).disabled(license.busy)
    }
    private var countdown: some View {
        VStack(alignment: .leading, spacing: 30) {
            HStack(alignment: .center, spacing: 28) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("You’re in.").font(AppFont.ui(41, weight: .semibold)).tracking(-1.6)
                    Text("Welcome to the start of Outloud.")
                        .font(AppFont.ui(14)).foregroundStyle(EarlyPalette.secondary)
                }
                Spacer(minLength: 0)
                if let number = license.foundingNumber { FoundingPass(number: number) }
            }
            VStack(alignment: .leading, spacing: 16) {
                Text("TARGET LAUNCH · 20 DECEMBER 2026")
                    .font(AppFont.ui(9, weight: .medium)).tracking(1.4).foregroundStyle(EarlyPalette.secondary)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = max(0, Int(license.launchDate.timeIntervalSince(context.date)))
                    if remaining > 0 {
                        HStack(spacing: 12) {
                            unit(remaining / 86400, "DAYS")
                            unit(remaining / 3600 % 24, "HOURS")
                            unit(remaining / 60 % 60, "MINUTES")
                            unit(remaining % 60, "SECONDS")
                        }
                    } else {
                        Text("We’re preparing your full workspace. Check for an update here.")
                            .font(AppFont.ui(17)).foregroundStyle(EarlyPalette.mint).lineSpacing(5)
                    }
                }
            }
            LaunchUpdateNotification()
                .padding(.bottom, 9)
        }.padding(.vertical, 4)
    }
    private func unit(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 10) {
            Text(String(format: "%02d", value))
                .font(.system(size: 40, weight: .regular, design: .monospaced))
                .contentTransition(.numericText(countsDown: true))
                .frame(maxWidth: .infinity).padding(.vertical, 17)
                .background(EarlyPalette.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.045)))
            Text(label).font(AppFont.ui(8, weight: .medium)).tracking(1).foregroundStyle(EarlyPalette.secondary)
        }
    }
    private func save() {
        guard !license.busy, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let formatted = LicenseKeyFormat.formatted(key)
        key = formatted
        guard LicenseKeyFormat.isComplete(formatted) else {
            inputError = "Enter the complete key from your checkout confirmation."
            return
        }
        inputError = ""
        claiming = true
        Task {
            await license.activate(formatted)
            if license.unlocked { key = ""; await finishActivation() }
            else { claiming = false; inputError = license.message }
        }
    }
}

struct LockedResearchSheet: View {
    let store: WorkspaceStore
    let activated: Bool
    @AppStorage(LicenseEnvironment.previewDraftKey) private var draftID = ""
    @AppStorage(LicenseEnvironment.previewPendingKey) private var pending = ""
    @AppStorage("outloud.previewClaimCost") private var confirmed = 0
    @State private var proof = ""
    @State private var report: ResearchClient.LockedSummary?
    @State private var message: String?
    @State private var busy = false
    @State private var removing = false
    @State private var polling: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss
    private var id: UUID? { UUID(uuidString: pending.isEmpty ? draftID : pending) }
    private var draft: Project? { store.projects.first { $0.id == id } }
    private var license: LicenseController { LicenseController.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("Research preview", systemImage: "lock").font(AppFont.ui(18, weight: .semibold))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let draft { Text(draft.name).font(AppFont.ui(14, weight: .medium)) }
            if let report {
                ForEach(["conversations", "competitors", "for_you"], id: \.self) { key in
                    HStack {
                        Text(key.replacingOccurrences(of: "_", with: " ").capitalized)
                        Spacer()
                        Text(report.sections.contains(key) ? "Ready" :
                            ["pending", "running"].contains(report.status) ? "Checking" : "Below target")
                            .foregroundStyle(.secondary)
                    }
                }
                if let expires = report.expires {
                    Text("Preview expires " + Date(timeIntervalSince1970: Double(expires)).formatted())
                        .foregroundStyle(.secondary)
                }
                if !report.sections.isEmpty {
                    Text("Your saved results are ready. Unlocking uses no credits.")
                    if activated {
                        Button("Unlock results") { unlock(report.credits) }
                            .buttonStyle(AppButtonStyle()).disabled(draft?.remoteResearchID != nil || draft == nil)
                    } else {
                        Link("Purchase license", destination: URL(string: "https://tryoutloud.xyz/#pricing")!)
                        Button("Activate license") { dismiss() }.buttonStyle(AppButtonStyle())
                    }
                } else if ["failed", "partial", "complete"].contains(report.status) {
                    Text("No section met the target. No credits were charged. Your draft is saved.")
                }
            } else if pending.isEmpty {
                Text("An invitation covers one attempt for this draft. We’ll send the brief for research. Results stay locked until you activate your license. The invitation expires 48 hours after issue.")
                SecureField("Preview invitation", text: $proof).textFieldStyle(.roundedBorder)
                Button("Start invited preview") { load(start: true) }.buttonStyle(AppButtonStyle())
                    .disabled(proof.count < 43 || draft == nil || activated)
            }
            if busy { ProgressView().controlSize(.small) }
            if !pending.isEmpty && report == nil && confirmed > 0 {
                Text("An unlock was interrupted. Activate the same license to recover it. A completed unlock never charges twice.")
            }
            if let message { Text(message).foregroundStyle(.secondary) }
            if !pending.isEmpty && !busy {
                HStack {
                    Button("Check status") { load(start: false) }
                    if activated && report == nil {
                        Button("Recover unlock") { unlock(0) }
                    }
                    Spacer()
                    if confirmed == 0 || report != nil {
                        Button("Delete preview…", role: .destructive) { removing = true }
                    }
                }
            }
        }
        .font(AppFont.ui(13)).fixedSize(horizontal: false, vertical: true)
        .padding(28).frame(width: 480).disabled(busy).interactiveDismissDisabled(busy)
        .onAppear {
            if let id, !pending.isEmpty {
                proof = license.previewProof(for: id) ?? ""
                load(start: false)
            }
        }
        .onDisappear { polling?.cancel() }
        .alert("Delete the locked preview?", isPresented: $removing) {
            Button("Cancel", role: .cancel) {}
            Button("Delete preview", role: .destructive) { remove() }
        } message: {
            Text("Your draft stays on this Mac. Deleting the preview doesn’t restore your invitation.")
        }
    }

    private func load(start: Bool) {
        guard let id, !busy else { return }
        polling?.cancel()
        busy = true
        message = nil
        polling = Task {
            defer { if !Task.isCancelled { busy = false } }
            do {
                let client = try ResearchClient()
                if start {
                    guard let draft, draft.remoteResearchID == nil else { throw ResearchError.response }
                    try license.keepPreview(proof, for: id)
                }
                let result = try await client.lockedSummary(proof, start: start ? draft : nil)
                try Task.checkCancellation()
                pending = id.uuidString
                report = result
                busy = false
                while ["pending", "running"].contains(report?.status ?? "") {
                    try await Task.sleep(for: .seconds(4))
                    try Task.checkCancellation()
                    let update = try await client.lockedSummary(proof)
                    try Task.checkCancellation()
                    report = update
                }
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }

    private func unlock(_ credits: Int) {
        guard let id, let index = store.projects.firstIndex(where: { $0.id == id }),
              store.projects[index].remoteResearchID == nil else {
            message = "Keep this draft separate from other research. Contact support for help."
            return
        }
        confirmed = credits
        busy = true
        Task {
            defer { busy = false }
            do {
                let remote = try await ResearchClient().claimPreview(proof, credits: credits)
                guard store.projects.indices.contains(index), store.projects[index].id == id else { throw ResearchError.response }
                store.projects[index].remoteResearchID = remote
                guard store.persist() else {
                    store.projects[index].remoteResearchID = nil
                    throw ResearchError.response
                }
                clear(id)
            } catch { message = error.localizedDescription }
        }
    }

    private func remove() {
        guard let id else { return }
        polling?.cancel()
        busy = true
        Task {
            defer { busy = false }
            do {
                try await ResearchClient().discardPreview(proof)
                clear(id)
            } catch { message = error.localizedDescription }
        }
    }

    private func clear(_ id: UUID) {
        license.clearPreview(for: id)
        pending = ""
        draftID = ""
        confirmed = 0
        dismiss()
    }
}
