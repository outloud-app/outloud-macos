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
                        BillingSettings(usage: usage, reload: reload, manage: openBilling, managing: billingBusy)
                        billingStatus
                    case .license: planSettings
                    case .privacy: privacySettings
                    case .help: AppInformationView()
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

    private func feedback(_ title: String, _ caption: String, _ icon: String, _ binding: Binding<Bool>) -> some View {
        HStack(spacing: 14) {
            SettingsGlyph(name: icon)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(AppFont.ui(14, weight: .medium))
                Text(caption).font(AppFont.ui(13)).foregroundStyle(Palette.secondary)
            }
            Spacer()
            Toggle(title, isOn: binding).labelsHidden().toggleStyle(.switch).tint(Palette.mint)
        }.padding(.vertical, 4)
    }

    private func shortcut(_ title: String, _ keys: [String]) -> some View {
        HStack {
            Text(title)
            Spacer()
            ForEach(keys, id: \.self) { key in
                Text(key).font(.system(size: 13, weight: .medium)).frame(minWidth: 26, minHeight: 25)
                    .background(Palette.conversationPaper, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border.opacity(0.65)))
            }
        }
    }

    private var generalSettings: some View {
        Group {
            SettingsSection("Sound & feedback") {
                feedback("Project opening sound", "Play a sound when you open a project.", "speaker.wave.2", $setupSound)
                Divider()
                feedback("Trackpad haptics", "Feel a tap during project setup and when opening a project.", "hand.tap", $setupHaptics)
            }
            SettingsSection("Keyboard shortcuts") {
                shortcut("Open settings", ["⌘", ","])
                shortcut("Toggle sidebar", ["⌘", "B"])
                shortcut("Go back", ["⌘", "["])
                shortcut("Refresh research", ["⌘", "R"])
                shortcut("New project", ["⇧", "⌘", "N"])
            }
        }
    }

    private var planSettings: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let usage {
                HStack(spacing: 16) {
                    Image("OutloudMascot").resizable().scaledToFill().frame(width: 54, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(usage.plan ?? "Outloud").font(AppFont.ui(19, weight: .semibold))
                        Text(usage.renewal == "none" ? "No automatic renewal" : "Monthly subscription").foregroundStyle(Palette.secondary)
                    }
                    Spacer()
                    Button("Open Billing") { section = .billing }.buttonStyle(AppButtonStyle())
                }.padding(19).background(Palette.conversationPaper, in: RoundedRectangle(cornerRadius: 16))
                SettingsSection("Plan details") {
                    if let amount = usage.allowance { SettingValue("Monthly credits", amount.formatted()) }
                    if let count = usage.saved_projects {
                        SettingValue("Saved projects", String(count) + " of " + (usage.project_limit.map(String.init) ?? "unlimited"))
                    }
                    if let date = parsedDate(usage.access_starts_at) { SettingValue("Access began", date.formatted(date: .long, time: .omitted)) }
                    if let date = parsedDate(usage.access_ends_at) { SettingValue("Paid through", date.formatted(date: .long, time: .omitted)) }
                    SettingsAction("View plans", destination: URL(string: "https://tryoutloud.xyz/#pricing")!)
                }
            } else if usageUnavailable {
                Text("Your plan couldn’t be verified.")
                Button("Try again") { retry += 1 }.buttonStyle(AppButtonStyle())
            } else { ProgressView().controlSize(.small) }
            SettingsSection("Activation") {
                HStack(spacing: 12) {
                    SettingsGlyph(name: "laptopcomputer")
                    Text("This Mac")
                    Spacer()
                    Text(LicenseController.shared.unlocked ? "Active" : "Unlicensed").foregroundStyle(Palette.mint)
                }
                Divider()
                HStack {
                    SettingsAction("Recover or transfer a license", destination: SupportLinks.help)
                    Spacer()
                    Button("Deactivate this Mac…") { confirmRemoval = true }.buttonStyle(.plain).foregroundStyle(Color(hex: 0xA04438)).padding(.vertical, 8)
                }.disabled(billingBusy)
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
            }
            billingStatus
        }
    }

    private func openBilling() {
        guard !billingBusy else { return }
        billingBusy = true
        billingError = nil
        Task {
            defer { billingBusy = false }
            do {
                let url = try await LicenseController.shared.billingURL()
                if !NSWorkspace.shared.open(url) { billingError = "Couldn’t open your browser. Please try again." }
            } catch { billingError = "Billing is unavailable. Please try again or contact support." }
        }
    }

    @ViewBuilder private var billingStatus: some View {
        if let billingError { Text(billingError).foregroundStyle(.orange) }
    }

    private var privacySettings: some View {
        Group {
            SettingsSection("Projects") {
                HStack(spacing: 14) {
                    SettingsGlyph(name: "folder")
                    Text("Projects on this Mac")
                    Spacer()
                    Text(projects.count.formatted()).monospacedDigit()
                }
                Text("To remove a project and its linked research, delete it from Recent projects.")
                    .font(AppFont.ui(13)).foregroundStyle(Palette.secondary)
            }
            SettingsSection("Personal data") {
                SettingsLinkRow("Request or delete my data", symbol: "envelope", destination: URL(string: "mailto:wirebuilds@icloud.com?subject=Outloud%20data%20request")!)
                Text("Leave your license key and payment details out of your email.")
                    .font(AppFont.ui(13)).foregroundStyle(Palette.secondary)
                Divider()
                SettingsLinkRow("Privacy policy", symbol: "hand.raised", destination: URL(string: "https://tryoutloud.xyz/privacy/")!)
            }
        }
    }

    @ViewBuilder private var researchSettings: some View {
        SchedulePicker(store: store)
        SettingsSection("Research model") {
            if let registry {
                HStack {
                    Text("Model")
                    Spacer()
                    Picker("Model", selection: $modelID) {
                        Text("Automatic · " + displayModel(registry.default_model)).tag("")
                        ForEach(registry.models) { option in
                            Text(option.free ? option.label + " · Free" : option.label).tag(option.id)
                        }
                        if !modelID.isEmpty && !registry.models.contains(where: { $0.id == modelID }) {
                            Text("Previous model is unavailable").tag(modelID)
                        }
                    }.labelsHidden().frame(maxWidth: 290)
                }
            } else if modelUnavailable {
                Button("Retry loading models") { retry += 1 }.buttonStyle(AppButtonStyle())
            } else {
                ProgressView("Loading available models").controlSize(.small)
            }
            Text("Applies to your next research run.")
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
