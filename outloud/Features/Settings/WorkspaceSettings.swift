import SwiftUI

struct WorkspaceSettings: View {
    @Binding var section: WorkspaceSettingsSection
    let projects: [Project]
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
                        Label(option.rawValue, systemImage: option.symbol)
                            .font(AppFont.ui(14, weight: section == option ? .semibold : .medium))
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 11).padding(.vertical, 10)
                            .background(section == option ? Palette.selected : .clear, in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(section == option ? .isSelected : [])
                }
                Spacer()
            }.padding(.top, 61).padding(.horizontal, 20).frame(width: 235)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text(section.rawValue).font(AppFont.ui(30, weight: .semibold)).tracking(-0.8)
                        .accessibilityAddTraits(.isHeader)
                    switch section {
                    case .general: generalSettings
                    case .research: researchSettings
                    case .usage: usageSettings
                    case .license: planSettings
                    case .privacy: privacySettings
                    case .help: AppInformationView()
                    }
                }.frame(maxWidth: 730, alignment: .leading).padding(38)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.background(Palette.background, in: RoundedRectangle(cornerRadius: 19))
                .padding(.top, 50).padding([.trailing, .bottom], 9)
        }.font(AppFont.ui(14)).foregroundStyle(Palette.text)
            .task(id: "\(section.rawValue):\(retry)") {
                if (section == .research || section == .usage) && registry == nil {
                    modelUnavailable = false
                    do { registry = try await ResearchClient().researchModels() }
                    catch { if !Task.isCancelled { modelUnavailable = true } }
                }
                if (section == .usage || section == .license) && !Task.isCancelled {
                    usageUnavailable = false
                    do { usage = try await ResearchClient().researchUsage() }
                    catch { if !Task.isCancelled { usageUnavailable = true } }
                }
            }
    }

    private var generalSettings: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("Feedback").font(AppFont.ui(17, weight: .semibold))
            Toggle("Project opening sound", isOn: $setupSound)
            Divider()
            Toggle("Trackpad feedback", isOn: $setupHaptics)
            Divider()
            detailRow("Toggle sidebar", value: "⌘B")
            Divider()
            detailRow("Go back", value: "⌘[")
        }.toggleStyle(.switch).padding(21)
            .background(Palette.elevated, in: RoundedRectangle(cornerRadius: 15))
    }

    private var planSettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let usage {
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
                Button("Manage payments and renewal") { openBilling(nil) }.buttonStyle(AppButtonStyle())
            }
            Link("Billing and license help", destination: SupportLinks.help)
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
        }.padding(21).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.elevated, in: RoundedRectangle(cornerRadius: 15))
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
        VStack(alignment: .leading, spacing: 14) {
            detailRow("Projects on this Mac", value: projects.count.formatted())
            Text("Delete a project and its linked research from Recent projects. Contact the developer to request your data or remove other records. Never send your license key or card details.")
                .foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            Link("Request or delete my data", destination: URL(string: "mailto:wirebuilds@icloud.com?subject=Outloud%20data%20request")!)
            Divider()
            Link("Privacy policy", destination: URL(string: "https://tryoutloud.xyz/privacy/")!)
        }.padding(21).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.elevated, in: RoundedRectangle(cornerRadius: 15))
    }

    @ViewBuilder private var researchSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Set a schedule under About → Research in each project. New projects default to manual refresh.")
            detailRow("All sections", value: "400 credits")
            detailRow("Conversations", value: "150 credits")
            detailRow("Competitors", value: "150 credits")
            detailRow("For You", value: "100 credits")
            Text("Opening reports, Following, saving and searching collected posts use no credits.")
                .foregroundStyle(Palette.secondary)
        }.padding(21).background(Palette.elevated, in: RoundedRectangle(cornerRadius: 15))
        VStack(alignment: .leading, spacing: 12) {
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
        }.padding(21).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.elevated, in: RoundedRectangle(cornerRadius: 15))
    }

    private var usageSettings: some View {
        VStack(alignment: .leading, spacing: 13) {
            if let usage {
                detailRow("Current plan", value: usage.plan ?? "Unavailable")
                if let date = parsedDate(usage.access_ends_at) {
                    Divider()
                    detailRow("Access until", value: date.formatted(date: .abbreviated, time: .omitted))
                }
                Divider()
                detailRow("Research sessions recorded this month", value: usage.recorded_sessions.formatted())
                if let month = parsedDate(usage.period_start) {
                    Text("Month beginning \(month.formatted(.dateTime.month(.abbreviated).year())) UTC")
                        .font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
                }
                Text("Counts sessions recorded since usage tracking was enabled.")
                    .font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
                if let model = usage.last_model {
                    Divider()
                    detailRow("Last used model", value: displayModel(model))
                }
            } else if usageUnavailable {
                Text("Usage is temporarily unavailable.")
                Button("Try again") { retry += 1 }.buttonStyle(AppButtonStyle())
            } else {
                ProgressView("Loading usage").controlSize(.small)
            }
            Divider()
            if let usage, let included = usage.included, let purchased = usage.purchased, let held = usage.held {
                detailRow("Included remaining", value: included.formatted())
                detailRow("Purchased remaining", value: purchased.formatted())
                detailRow("Reserved for research", value: held.formatted())
                if let reset = usage.reset {
                    detailRow("Included credits reset", value: Date(timeIntervalSince1970: Double(reset)).formatted())
                }
                Text("Included credits expire at reset. Purchased credits carry over and require active access.")
                    .font(AppFont.ui(13)).foregroundStyle(Palette.secondary)
                if let packs = usage.packs, !packs.isEmpty {
                    Menu("Buy credits") {
                        ForEach(packs, id: \.self) { n in
                            Button("£\(n/100) · \(n.formatted()) credits") { pack = n }
                        }
                    }.disabled(billingBusy)
                    .alert("Buy \((pack ?? 0).formatted()) credits?", isPresented: Binding(get: { pack != nil }, set: { if !$0 { pack = nil } }), presenting: pack) { n in
                        Button("Cancel", role: .cancel) {}
                        Button("Continue to Stripe · £\(n/100)") { openBilling(n) }
                    } message: { _ in
                        let reset = usage.reset.map { Date(timeIntervalSince1970: Double($0)).formatted() } ?? "Unavailable"
                        Text("You have \(included.formatted()) included and \(purchased.formatted()) purchased credits. Included credits reset on \(reset).\n\nCredit purchases are final. We don’t offer discretionary refunds for unused or partially used credits. Credits cannot be transferred or redeemed for cash. Included credits have no cash redemption value. Your statutory rights are unaffected. Purchased credits carry over and require active access.")
                    }
                    billingStatus
                } else { Text("Top-ups are unavailable.").foregroundStyle(Palette.secondary) }
                if let activity = usage.activity, !activity.isEmpty {
                    Divider()
                    Text("Recent activity").font(AppFont.ui(17, weight: .semibold))
                    ForEach(activity.indices, id: \.self) { index in
                        let item = activity[index]
                        let name = projects.first { $0.remoteResearchID == item.project }?.name ?? "Project"
                        detailRow(name + " · " + item.lane.replacingOccurrences(of: "_", with: " ").capitalized, value: item.amount.formatted())
                    }
                }
            } else if usage != nil { Text("No balance information is available for this license.") }
        }.padding(21).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.elevated, in: RoundedRectangle(cornerRadius: 15))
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
        return ISO8601DateFormatter().date(from: value)
    }
}
