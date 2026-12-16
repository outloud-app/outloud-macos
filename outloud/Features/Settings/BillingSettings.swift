import SwiftUI

struct BillingSettings: View {
    let usage: ResearchClient.ResearchUsage?
    let reload: () async -> Void
    let manage: () -> Void
    @AppStorage("outloud.pendingCreditOrder." + LicenseEnvironment.mode) private var pending = ""
    @State private var selected: Int?
    @State private var busy = false
    @State private var accepted = false
    @State private var notice = ""
    @State private var history: LicenseController.History?
    @State private var unavailable = false
    private var license: LicenseController { LicenseController.shared }
    private var options: [Int] { usage?.packs ?? [] }
    private var displayedPacks: [Int] { options.isEmpty ? [1000, 2000, 5000, 10000] : options }
    private func price(_ amount: Int) -> String { String(format: "£%d.%02d", amount / 100, amount % 100) }
    private var order: UUID? { UUID(uuidString: String(pending.prefix(36))) }
    private var pack: Int? { Int(pending.dropFirst(37)) }

    var body: some View {
        VStack(spacing: 18) {
            SettingsPanel("Buy research credits", "plus.circle") {
                if let usage, usage.included != nil {
                    SettingValue("Available now", usage.available.formatted() + " credits")
                }
                if let pack, order != nil {
                    Text("Awaiting confirmation · \(pack.formatted()) credits for \(price(pack))")
                    HStack {
                        Button("Resume checkout") { checkout(pack) }.buttonStyle(AppButtonStyle(primary: true))
                        Button("Check payment") { Task { await check() } }
                        Button("Cancel checkout") { Task { await check(cancel: true) } }
                    }.disabled(busy)
                } else {
                    HStack(spacing: 10) {
                        ForEach(displayedPacks, id: \.self) { amount in
                            Button {
                                selected = amount
                                accepted = false
                            } label: {
                                VStack(spacing: 6) {
                                    Text(price(amount)).font(AppFont.ui(18, weight: .semibold))
                                    Text(amount.formatted() + " credits").font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
                                }.frame(maxWidth: .infinity).padding(.vertical, 15)
                                    .background(selected == amount ? Palette.mint.opacity(0.09) : Palette.background, in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected == amount ? Palette.mint : Palette.border))
                            }.buttonStyle(.plain).disabled(!options.contains(amount)).accessibilityAddTraits(selected == amount ? .isSelected : [])
                        }
                    }
                    if options.isEmpty {
                        Text(usage == nil ? "Connect to Outloud to verify your balance and purchase credits." : "Credit purchases are unavailable for this account.")
                            .foregroundStyle(Palette.secondary)
                        Button("Check availability") { Task { await reload() } }.buttonStyle(AppButtonStyle())
                    } else if let usage, let selected, options.contains(selected) {
                        SettingValue("Balance after purchase", (usage.available + selected).formatted() + " credits")
                        Text("One payment. No automatic top-ups. Purchased credits roll over and need active access to use. Included credits expire at reset and are used first.")
                            .foregroundStyle(Palette.secondary)
                        Toggle("I agree that credit purchases are final, including unused or partially used credits, except where law requires a refund. Credits cannot be transferred or exchanged for money.", isOn: $accepted)
                            .toggleStyle(.checkbox).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Link("Refund policy", destination: URL(string: "https://tryoutloud.xyz/refunds/")!)
                            Spacer()
                            Button("Pay " + price(selected) + " with Stripe") { checkout(selected) }
                                .buttonStyle(AppButtonStyle(primary: true)).disabled(!accepted || busy)
                        }
                    } else {
                        Text("Choose a pack for a one-time payment. No automatic top-ups.").foregroundStyle(Palette.secondary)
                    }
                }
                if !notice.isEmpty { Text(notice).foregroundStyle(Palette.mint) }
            }
            SettingsPanel("Payment methods & renewal", "creditcard") {
                SettingValue("Renewal", usage?.renewal == "monthly" ? "Monthly" : usage?.renewal == "none" ? "No automatic renewal" : "Check your plan")
                Text("In Stripe you can update payment details, review invoices, pay outstanding balances or cancel future renewal. Access continues through the paid period.").foregroundStyle(Palette.secondary)
                if usage?.portal == true { Button("Manage in Stripe", action: manage).buttonStyle(AppButtonStyle()) }
                else { Link("Contact billing support", destination: SupportLinks.help) }
            }
            SettingsPanel("Payments & credit purchases", "doc.text") {
                if let history {
                    if history.entries.isEmpty { Text("No one-time payments found. Subscription invoices are in Stripe.") }
                    ForEach(Array(history.entries.enumerated()), id: \.offset) { _, item in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title == "Credit purchase" ? item.pence.formatted() + " credits" : item.title)
                                Text(Date(timeIntervalSince1970: Double(item.date)).formatted() + " · " + item.status.capitalized)
                                    .font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
                            }
                            Spacer()
                            Text(price(item.pence))
                            if let url = item.receipt, url.scheme == "https", url.host == "pay.stripe.com" { Link("Receipt", destination: url) }
                        }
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
        guard !busy, order != nil || (accepted && options.contains(amount)) else { return }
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
