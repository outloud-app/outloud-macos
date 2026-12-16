import SwiftUI

struct WorkspaceSettings: View {
    @Binding var section: WorkspaceSettingsSection
    let store: WorkspaceStore
    var projects: [Project] { store.projects }
    let onBack: () -> Void
    @AppStorage("setupSound") private var setupSound = true
    @AppStorage("setupHaptics") private var setupHaptics = true
    @AppStorage("researchModel") private var modelID = ""
    @State private var registry: ResearchClient.ModelRegistry?
    @State private var usage: ResearchClient.ResearchUsage?
    @State private var modelUnavailable = false
    @State private var usageUnavailable = false
    @State private var billingBusy = false
    @State private var billingError: String?
    @State private var confirmRemoval = false
    @State private var pack: Int?
    @State private var operation = UUID()
    @State private var retry = 0

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Button(action: onBack) {
                    Label("Back to workspace", systemImage: "arrow.left")
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                    .font(AppFont.ui(13, weight: .medium)).padding(.bottom, 20)
                Text("Settings").font(AppFont.ui(21, weight: .semibold)).padding(.bottom, 10)
                ForEach(WorkspaceSettingsSection.allCases) { option in
                    Button { section = option } label: {
                        SidebarLabel(title: option.rawValue, symbol: option.symbol, selected: section == option)
                    }.buttonStyle(.plain).accessibilityAddTraits(section == option ? .isSelected : [])
                }
                Spacer()
                if LicenseEnvironment.mode == "test" {
                    Label("Stripe sandbox", systemImage: "testtube.2").foregroundStyle(Palette.mint).padding(.bottom, 26)
                }
            }.padding(.top, 61).padding(.horizontal, 20).frame(width: 235)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text(section.rawValue).font(AppFont.ui(30, weight: .semibold)).tracking(-0.8)
                        .accessibilityAddTraits(.isHeader)
                    Text(section.subtitle).foregroundStyle(Palette.secondary).padding(.top, -14)
                    switch section {
                    case .general: generalSettings
                    case .research: researchSettings
                    case .usage:
                        if let usage, usage.included != nil { UsageSettings(usage: usage) { section = .billing } }
                        else {
                            SettingsPanel("Shared credits", "circle.hexagongrid") {
                                Text(usageUnavailable ? "Your balance couldn’t be loaded." : usage == nil ? "Checking your balance…" : "An active paid license is required.")
                                Button("Check again") { retry += 1 }
                                Button("Go to Billing") { section = .billing }
                            }
                        }
                    case .billing:
                        BillingSettings(usage: usage, reload: reload, manage: { openBilling(nil) })
                        billingStatus
                    case .license: planSettings
                    case .privacy: privacySettings
                    case .help: SettingsPanel("About the app", "info.circle") { AppInformationView() }
                    }
                }.frame(maxWidth: 730, alignment: .leading).padding(38)
                    .frame(maxWidth: .infinity)
            }.id(section).background(Palette.background, in: RoundedRectangle(cornerRadius: 19))
                .padding(.top, 50).padding([.trailing, .bottom], 9)
        }.font(AppFont.ui(14)).foregroundStyle(Palette.text)
            .task(id: "\(section.rawValue):\(retry)") {
                if section == .research && registry == nil {
                    modelUnavailable = false
                    do { registry = try await ResearchClient().researchModels() }
                    catch { if !Task.isCancelled { modelUnavailable = true } }
                }
                if [.usage,.license,.billing].contains(section) { await reload() }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { await reload() }
            }
    }

    private func reload() async {
        usageUnavailable = false
        do { usage = try await ResearchClient().researchUsage() }
        catch { if !Task.isCancelled { usage = nil; usageUnavailable = true } }
    }

    private var generalSettings: some View {
        Group {
            SettingsPanel("Sound & feedback", "waveform") {
                Toggle("Project opening sound", isOn: $setupSound)
                Divider()
                Toggle("Trackpad feedback", isOn: $setupHaptics)
            }.toggleStyle(.switch)
            SettingsPanel("Keyboard shortcuts", "command") {
                SettingValue("Open settings", "⌘ ,")
                SettingValue("Toggle sidebar", "⌘ B")
                SettingValue("Go back", "⌘ [")
                SettingValue("Refresh research", "⌘ R")
                SettingValue("New project", "⇧ ⌘ N")
            }
        }
    }

    private var planSettings: some View {
        SettingsPanel("Access on this Mac", "key") {
            if let usage {
                detailRow("Activation", value: LicenseController.shared.unlocked ? "Active" : "Unlicensed")
                if let date = parsedDate(usage.access_starts_at) { detailRow("Access began", value: date.formatted(date: .abbreviated, time: .omitted)) }
                detailRow("Plan", value: usage.plan ?? "Unavailable")
                if let count = usage.saved_projects {
                    detailRow("Saved projects", value: String(count) + " of " + (usage.project_limit.map(String.init) ?? "unlimited"))
                }
                if let amount = usage.allowance { detailRow("Shared monthly credits", value: amount.formatted()) }
                if let date = parsedDate(usage.access_ends_at) { detailRow("Paid through", value: date.formatted(date: .abbreviated, time: .omitted)) }
                if let renewal = usage.renewal { detailRow("Renewal", value: renewal == "none" ? "No automatic renewal" : "Monthly") }
            } else if usageUnavailable {
                Text("Your plan couldn’t be verified.")
                Button("Try again") { retry += 1 }.buttonStyle(AppButtonStyle())
            } else { ProgressView("Checking your plan") }
            Divider()
            Link("View plans", destination: URL(string: "https://tryoutloud.xyz/#pricing")!)
            if usage?.portal == true {
                Button("Open Billing") { section = .billing }.buttonStyle(AppButtonStyle())
            }
            Link("Recover a key or move to another Mac", destination: SupportLinks.help)
            Button("Deactivate this Mac…") { confirmRemoval = true }.buttonStyle(.link)
                .alert("Deactivate this Mac?", isPresented: $confirmRemoval) {
                    Button("Cancel", role: .cancel) {}
                    Button("Deactivate", role: .destructive) {
                        Task {
                            billingBusy = true
                            defer { billingBusy = false }
                            do { try await LicenseController.shared.deactivate() }
                            catch { billingError = error.localizedDescription }
                        }
                    }
                } message: { Text("Your local projects stay on this Mac. Keep your key to activate again.") }
            billingStatus
        }
    }

    private func openBilling(_ amount: Int?) {
        guard !billingBusy else { return }
        billingBusy = true
        billingError = nil
        Task {
            defer { billingBusy = false }
            do {
                let url = try await LicenseController.shared.billingURL(pack: amount, operation: operation)
                if NSWorkspace.shared.open(url) { operation = UUID() }
                else { billingError = "Couldn’t open your browser. Please try again." }
            } catch { billingError = "Billing is unavailable. Please try again or contact support." }
        }
    }

    @ViewBuilder private var billingStatus: some View {
        if billingBusy { ProgressView("Contacting billing…") }
        if let billingError { Text(billingError).foregroundStyle(.orange) }
    }

    private var privacySettings: some View {
        SettingsPanel("Your data", "hand.raised") {
            detailRow("Projects on this Mac", value: projects.count.formatted())
            Text("Delete a project and its linked research from Recent projects. Contact the developer to request your data or remove other records. Never send your license key or card details.")
                .foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            Link("Request or delete my data", destination: URL(string: "mailto:wirebuilds@icloud.com?subject=Outloud%20data%20request")!)
            Divider()
            Link("Privacy policy", destination: URL(string: "https://tryoutloud.xyz/privacy/")!)
        }
    }

    @ViewBuilder private var researchSettings: some View {
        SchedulePicker(store: store)
        SettingsPanel("Research model", "sparkles") {
            if let registry {
                detailRow("Current model", value: displayModel(modelID.isEmpty ? registry.default_model : modelID))
                Divider()
                Picker("Model for future research", selection: $modelID) {
                    Text("Automatic · " + displayModel(registry.default_model)).tag("")
                    ForEach(registry.models) { option in
                        Text(option.free ? option.label + " · Free" : option.label).tag(option.id)
                    }
                    if !modelID.isEmpty && !registry.models.contains(where: { $0.id == modelID }) {
                        Text("Previous model is unavailable").tag(modelID)
                    }
                }
            } else if modelUnavailable {
                Button("Retry loading models") { retry += 1 }.buttonStyle(AppButtonStyle())
            } else {
                ProgressView("Loading available models").controlSize(.small)
            }
            Text("A model change applies to the next research session.")
                .font(AppFont.ui(13)).foregroundStyle(Palette.secondary)
        }
    }

    private func detailRow(_ label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(AppFont.ui(14, weight: .medium))
            Spacer(minLength: 14)
            Text(value).foregroundStyle(Palette.secondary).textSelection(.enabled)
        }.padding(.vertical, 5)
    }

    private func displayModel(_ id: String) -> String {
        registry?.models.first { $0.id == id }?.label ?? id
    }

    private func parsedDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }
}
