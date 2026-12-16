import SwiftUI

struct BillingSettings: View {
    let usage: ResearchClient.ResearchUsage?
    let reload: () async -> Void
    let manage: () -> Void
    @AppStorage("outloud.pendingCreditOrder." + LicenseEnvironment.mode + (LicenseEnvironment.welcomeDemo ? ".welcome" : "")) private var pending = ""
    @State private var selected: Int?
    @State private var busy = false
    @State private var accepted = false
    @State private var notice = ""
    @State private var history: LicenseController.History?
    @State private var unavailable = false
    private var license: LicenseController { LicenseController.shared }
    private var options: [Int] { usage?.packs ?? [] }
    private var displayedPacks: [Int] { options.isEmpty ? [1000, 2000, 5000, 10000] : options }
    let managing: Bool
    @State private var termsVisible = false
    @State private var custom = false
    @State private var input = ""
    @FocusState private var editing: Bool
    private var limit: Int { min(usage?.custom_limit ?? 0, 100_000) }
    private var amount: Int? {
        if !custom { return selected.flatMap { options.contains($0) ? $0 : nil } }
        guard input.count <= 6, input.utf8.allSatisfy({ (48...57).contains($0) }),
              let n = Int(input), n >= 1000, n <= limit else { return nil }
        return n
    }
    private func price(_ value: Int) -> String {
        (Decimal(value) / 100).formatted(.currency(code: "GBP").locale(Locale(identifier: "en_GB")))
    }
    private var order: UUID? { UUID(uuidString: String(pending.prefix(36))) }
    private var pack: Int? { Int(pending.dropFirst(37)) }

    private func choice(_ value: Int?) -> some View {
        let active = value == nil ? custom : !custom && value == selected
        return Button {
            accepted = false
            selected = value
            custom = value == nil
            editing = custom
            notice = ""
        } label: {
            VStack(spacing: 6) {
                Text(value.map(price) ?? "Custom").font(AppFont.ui(16, weight: .semibold))
                Text(value.map { $0.formatted() + " credits" } ?? "Enter credits")
                    .font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
            }.lineLimit(1).minimumScaleFactor(0.85).frame(maxWidth: .infinity, minHeight: 70)
                .background(active ? Palette.mint.opacity(0.09) : Palette.conversationPaper, in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(active ? Palette.mint : Palette.border.opacity(0.5), lineWidth: active ? 1.5 : 1))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            .disabled(value.map { !options.contains($0) } ?? (limit < 1000))
    }

    @ViewBuilder private var purchase: some View {
        HStack {
            Text("Buy credits").font(AppFont.ui(18, weight: .semibold))
            Spacer()
            if let usage, usage.included != nil {
                Label(usage.available.formatted() + " available", systemImage: "circle.hexagongrid")
                    .font(AppFont.ui(13, weight: .medium)).foregroundStyle(Palette.mint)
            }
        }
        if let pack, order != nil {
            Text("Pending · \(pack.formatted()) credits for \(price(pack))")
            HStack {
                Button("Resume checkout") { checkout(pack) }.buttonStyle(AppButtonStyle(primary: true))
                Button("Check payment") { Task { await check() } }
                Button("Cancel checkout") { Task { await check(cancel: true) } }
            }.disabled(busy)
        } else {
            HStack(spacing: 9) {
                ForEach(displayedPacks, id: \.self) { choice($0) }
                choice(nil)
            }
            if options.isEmpty && limit == 0 {
                Button("Check availability") { Task { await reload() } }.buttonStyle(AppButtonStyle())
            } else if let usage, custom || selected != nil {
                summary(usage)
            } else {
                Text("One-time purchase · Credits roll over · Final sale where permitted by law")
                    .font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
            }
        }
        if !notice.isEmpty { Text(notice).foregroundStyle(Palette.mint) }
    }

    private var customEntry: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Number of credits").font(AppFont.ui(14, weight: .medium))
            HStack(spacing: 12) {
                Image(systemName: "circle.hexagongrid").foregroundStyle(Palette.mint)
                TextField("Enter an amount", text: $input)
                    .textFieldStyle(.plain).focused($editing)
                    .font(AppFont.ui(19, weight: .medium)).monospacedDigit()
                    .onChange(of: input) { _, _ in accepted = false }
                    .accessibilityLabel("Number of credits")
                Text("credits").foregroundStyle(Palette.secondary)
            }.padding(.horizontal, 16).frame(minHeight: 52)
                .background(Palette.conversationPaper, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(editing ? Palette.mint : Palette.border, lineWidth: editing ? 1.5 : 1))
                .contentShape(Rectangle()).onTapGesture { editing = true }
            HStack {
                Text(input.isEmpty || amount != nil ? "1,000 to \(limit.formatted()) credits" : "Enter a whole number from 1,000 to \(limit.formatted()).")
                    .foregroundStyle(!input.isEmpty && amount == nil ? Color(hex: 0xA04438) : Palette.secondary)
                Spacer()
                Text("1p per credit").foregroundStyle(Palette.secondary)
            }.font(AppFont.ui(13))
        }
    }

    private func summary(_ usage: ResearchClient.ResearchUsage) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            if custom { customEntry }
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Balance after purchase").foregroundStyle(Palette.secondary)
                    Text(amount.map { (usage.available + $0).formatted() + " credits" } ?? "—")
                        .font(AppFont.ui(18, weight: .semibold)).monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 7) {
                    Text("One-time payment").foregroundStyle(Palette.secondary)
                    Text(amount.map(price) ?? "—").font(AppFont.ui(18, weight: .semibold)).monospacedDigit()
                }
            }.font(AppFont.ui(13))
            Divider()
            HStack(spacing: 14) {
                Toggle("I agree to the credit purchase terms.", isOn: $accepted)
                    .toggleStyle(.checkbox).disabled(amount == nil)
                Spacer()
                Button { termsVisible = true } label: {
                    Label("Review terms", systemImage: "doc.text")
                }.buttonStyle(AppButtonStyle()).popover(isPresented: $termsVisible) { terms }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    saleNote.fixedSize()
                    Spacer()
                    payButton
                }
                VStack(alignment: .leading, spacing: 16) { saleNote; payButton }
            }
        }.padding(.top, 10)
    }

    private var saleNote: some View {
        Text("Credits roll over. Sales are final where permitted by law.")
            .font(AppFont.ui(13)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private var payButton: some View {
        Button {
            if let amount { checkout(amount) }
        } label: {
            Text(amount.map { "Pay " + price($0) + " with Stripe" } ?? "Pay with Stripe")
                .fixedSize().frame(minWidth: 160, minHeight: 21)
        }.buttonStyle(AppButtonStyle(primary: true)).disabled(!accepted || busy || amount == nil)
    }

    private var terms: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Credit purchases").font(AppFont.ui(16, weight: .semibold))
            Text("One payment, no automatic top-ups. Purchased credits roll over even while inactive. You need active access to spend them. Included credits are used first.")
            Text("Sales are final, including unused credits. Credits cannot be transferred or exchanged for money. Your statutory rights are unaffected.")
            SettingsAction("Refund policy", destination: URL(string: "https://tryoutloud.xyz/refunds/")!)
        }.font(AppFont.ui(13)).lineSpacing(3).frame(width: 320).fixedSize(horizontal: false, vertical: true).padding(22)
    }

    private func payment(_ item: LicenseController.History.Payment) -> some View {
        let credit = item.title == "Credit purchase"
        let success = item.status == "succeeded"
        let accent = success ? Color(hex: 0x25745A) : Color(hex: 0xA45929)
        return HStack(spacing: 14) {
            SettingsGlyph(name: credit ? "circle.hexagongrid.fill" : "key.fill", tint: credit ? Palette.mint : Color(hex: 0x99652B))
            VStack(alignment: .leading, spacing: 5) {
                Text(credit ? item.pence.formatted() + " credits" : item.title).font(AppFont.ui(14, weight: .medium))
                Text(Date(timeIntervalSince1970: Double(item.date)).formatted(date: .abbreviated, time: .shortened))
                    .font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
            }
            Spacer()
            Text(success ? "Paid" : item.status.capitalized).font(AppFont.ui(12, weight: .medium))
                .foregroundStyle(accent).padding(.horizontal, 10).padding(.vertical, 5).background(accent.opacity(0.1), in: Capsule())
            Text(price(item.pence)).monospacedDigit().frame(minWidth: 82, alignment: .trailing)
            if let url = item.receipt, url.scheme == "https", url.host == "pay.stripe.com" {
                Link(destination: url) {
                    Label("Receipt", systemImage: "arrow.up.right").font(AppFont.ui(13, weight: .medium))
                }.foregroundStyle(Palette.mint).frame(width: 85, alignment: .trailing)
            }
        }.padding(.vertical, 4)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 16) { purchase }
            SettingsSection("Payment methods & renewal") {
                HStack {
                    SettingsGlyph(name: "creditcard")
                    Text(usage?.renewal == "monthly" ? "Monthly subscription" : usage?.renewal == "none" ? "No automatic renewal" : "Payment details")
                    Spacer()
                    if usage?.portal == true {
                        Button(action: manage) {
                            HStack(spacing: 8) {
                                if managing { ProgressView().controlSize(.mini) }
                                else { Image(systemName: "arrow.up.right") }
                                Text("Manage in Stripe")
                            }
                        }.buttonStyle(AppButtonStyle()).disabled(managing)
                    } else { Link("Billing support", destination: SupportLinks.help) }
                }
            }
            SettingsSection("Payment history") {
                if let history {
                    if history.entries.isEmpty { Text("No payments yet.").foregroundStyle(Palette.secondary) }
                    ForEach(Array(history.entries.enumerated()), id: \.offset) { index, item in
                        if index > 0 { Divider() }
                        payment(item)
                    }
                } else if unavailable {
                    Button("Retry payment history") { Task { await loadHistory() } }
                } else { ProgressView().controlSize(.small) }
            }
        }.task {
            #if DEBUG
            if ProcessInfo.processInfo.environment["OUTLOUD_SETTINGS_CAPTURE"] == "Billing",
               ProcessInfo.processInfo.environment["OUTLOUD_CAPTURE_PACK"] == "1000" {
                selected = 1000
            } else if ProcessInfo.processInfo.environment["OUTLOUD_CAPTURE_PACK"] == "custom" {
                custom = true
                input = "100000"
            }
            #endif
            await loadHistory()
        }
        .task(id: pending) {
            while order != nil && !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                if !busy { await check() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await check() }
        }
    }

    private func checkout(_ amount: Int) {
        guard !busy, (order != nil && amount == pack) || (accepted && amount == self.amount) else { return }
        let operation = order ?? UUID()
        pending = operation.uuidString + "/" + String(amount)
        busy = true
        Task {
            defer { busy = false }
            do {
                let url = try await license.billingURL(pack: amount, operation: operation)
                guard NSWorkspace.shared.open(url) else { throw URLError(.badURL) }
                notice = "Finish payment in Stripe. Your balance updates after verification."
            } catch { notice = "Couldn’t open checkout. Retry this order or check payment." }
        }
    }

    private func check(cancel: Bool = false) async {
        guard !busy, let order else { return }
        busy = true
        defer { busy = false }
        do {
            let result = try await license.order(order, cancel: cancel)
            guard result.state != "pending" else { return }
            notice = result.state == "paid" ? "Payment verified. Credits added." : result.state == "reversed" ? "Payment reversed." : "Checkout closed. No credits added."
            await reload()
            await loadHistory()
            custom = false
            input = ""
            pending = ""
            selected = nil
            accepted = false
        } catch { if !Task.isCancelled { notice = "Unable to confirm payment yet. We’ll keep checking." } }
    }

    private func loadHistory() async {
        do { history = try await license.history() }
        catch { unavailable = true }
    }
}
