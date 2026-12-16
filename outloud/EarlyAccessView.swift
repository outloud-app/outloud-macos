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
    @AppStorage("outloud.previewDraft") private var draftID = ""
    @State private var previewStore: WorkspaceStore?
    @State private var keyFocused = false
    @State private var selectingPlan = false
    @State private var selectedPlan = ""
    @State private var consent = false
    @State private var inputError = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bellPulse = false
    private let website = URL(string: "https://tryoutloud.xyz/#pricing")!
    var body: some View {
        Group {
            if license.unlocked { ContentView() }
            else { reservationView }
        }.sheet(isPresented: Binding(get: { draftStore != nil }, set: { if !$0 { draftStore = nil } })) {
            if let draftStore {
                ProjectForm(store: draftStore, draftOnly: true, onClose: { self.draftStore = nil })
            }
        }.sheet(isPresented: Binding(get: { previewStore != nil }, set: { if !$0 { previewStore = nil } })) {
            if let previewStore {
                LockedResearchSheet(store: previewStore, activated: false)
            }
        }
    }
    private var reservationView: some View {
        ZStack {
            EarlyPalette.background.ignoresSafeArea()
            VStack(spacing: 45) {
                HStack(spacing: 10) {
                    OutloudMark(color: EarlyPalette.mint).frame(width: 31, height: 31)
                    Text("outloud").font(AppFont.ui(23, weight: .semibold)).tracking(-0.8)
                    Spacer()

                }
                if !license.hasCompletedInitialCheck { restoring }
                else if license.hasReservation { countdown } else { activation }
                HStack {
                    Link("Support", destination: SupportLinks.contact)
                    Button("Check for Updates…") { AppUpdater.shared.check() }.buttonStyle(.plain).padding(.leading, 16)
                    Spacer()
                    Label("License verified", systemImage: "checkmark.shield").opacity(license.hasReservation ? 1 : 0)
                }.font(AppFont.ui(11)).foregroundStyle(EarlyPalette.secondary)
            }.frame(maxWidth: 590).padding(48)
        }.foregroundStyle(Color.white)
        .frame(minWidth: 700, minHeight: 650)
        .preferredColorScheme(.dark)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: license.hasReservation)
        .task {
            #if DEBUG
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
    private var activation: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Activate Outloud")
                    .font(AppFont.ui(33, weight: .medium)).tracking(-1.2)
                Text("Enter your license key to activate Outloud on this Mac.")
                    .font(AppFont.ui(14)).foregroundStyle(EarlyPalette.secondary).lineSpacing(5)
            }
            VStack(alignment: .leading, spacing: 9) {
                Text("License key").font(AppFont.ui(12, weight: .medium))
                LicenseKeyField(text: $key, focused: $keyFocused, enabled: !license.busy, submit: save)
                    .frame(height: 21)
                    .padding(14).background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(keyFocused ? EarlyPalette.mint : EarlyPalette.border, lineWidth: 1))
                    
            }
            HStack(spacing: 12) {
                Button(action: save) {
                    HStack(spacing: 9) {
                        if license.busy { ProgressView().controlSize(.small).tint(Color.black) }
                        else { Image(systemName: "key.fill") }
                        Text(license.busy ? "Activating…" : "Activate")
                    }
                }.buttonStyle(ActivateButtonStyle())
                    .disabled(license.busy || key.isEmpty)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("outloud-activate")
                if !license.continuation.isEmpty {
                    Button("Continue monthly…") {
                        selectedPlan = ""
                        consent = false
                        inputError = ""
                        selectingPlan = true
                    }.disabled(license.busy || key.isEmpty)
                        .sheet(isPresented: $selectingPlan) { monthlyOptions }
                } else {
                Link("Purchase license", destination: website)
                    .font(AppFont.ui(13, weight: .medium)).padding(.horizontal, 17).padding(.vertical, 11)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(EarlyPalette.border))
                }
            }
            if !inputError.isEmpty {
                Label(inputError, systemImage: "exclamationmark.circle").font(AppFont.ui(12)).foregroundStyle(Color(red: 0.96, green: 0.67, blue: 0.53))
            }
            if license.message != "Enter the key from your license file." {
                Text(license.message).font(AppFont.ui(12)).foregroundStyle(EarlyPalette.secondary).lineSpacing(4)
            }
            Divider().overlay(EarlyPalette.border)
            HStack(spacing: 16) {
                Button("Create your first project") { draftStore = WorkspaceStore() }.buttonStyle(.plain)
                if !draftID.isEmpty {
                    Button("Preview invitation…") { previewStore = WorkspaceStore() }.buttonStyle(.link)
                }
            }
            Text("Save a draft on this Mac before activation. Research requires paid access and costs up to 400 credits. Open the draft and confirm a refresh when you’re ready.")
                .font(AppFont.ui(12)).foregroundStyle(EarlyPalette.secondary).lineSpacing(5)
            Link("Lost your key? Email us with your receipt.", destination: URL(string: "mailto:wirebuilds@icloud.com")!)
                .font(AppFont.ui(11)).foregroundStyle(EarlyPalette.mint)
        }.padding(.vertical, 4)
    }
    private var monthlyOptions: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Continue with Outloud · Test mode").font(AppFont.ui(21, weight: .semibold))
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
                Button("Open test checkout") {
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
        Task { await license.activate(formatted); if license.hasReservation { key = "" } }
    }
}

struct LockedResearchSheet: View {
    let store: WorkspaceStore
    let activated: Bool
    @AppStorage("outloud.previewDraft") private var draftID = ""
    @AppStorage("outloud.previewPending") private var pending = ""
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
                if report.credits > 0 {
                    Text("Unlock for \(report.credits) credits. Only qualifying sections count. Included credits are used first, then purchased credits. Research won’t run again.")
                    if activated {
                        Button("Unlock for \(report.credits) credits") { unlock(report.credits) }
                            .buttonStyle(AppButtonStyle()).disabled(draft?.remoteResearchID != nil || draft == nil)
                    } else {
                        Link("Purchase license", destination: URL(string: "https://tryoutloud.xyz/#pricing")!)
                        Button("Activate license") { dismiss() }.buttonStyle(AppButtonStyle())
                    }
                } else if ["failed", "partial", "complete"].contains(report.status) {
                    Text("No section met the target. No credits were charged. Your draft is saved.")
                }
            } else if pending.isEmpty {
                Text("An invitation covers one attempt for this draft. We’ll send the brief for research. Results stay locked until you activate and confirm up to 400 credits. The invitation expires 48 hours after issue.")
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
                    if activated && confirmed > 0 && report == nil {
                        Button("Recover unlock · \(confirmed) credits") { unlock(confirmed) }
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
