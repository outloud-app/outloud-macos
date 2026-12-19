import SwiftUI

struct CreditReceipt: Identifiable {
    let id: UUID
    let state: String
    let credits: Int
    let balance: Int?
    var paid: Bool { state == "paid" }
    var reversed: Bool { state == "reversed" }
}

struct CreditReceiptView: View {
    let receipt: CreditReceipt
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var count = 0
    private var tint: Color { receipt.paid ? Color(hex: 0x267154) : Color(hex: 0x965428) }
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(tint.opacity(0.09))
                Circle().trim(from: 0, to: shown ? 1 : 0).stroke(tint.opacity(0.6), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: receipt.paid ? "checkmark" : "arrow.uturn.backward")
                    .font(.system(size: 26, weight: .semibold)).foregroundStyle(tint)
                    .scaleEffect(shown || reduceMotion ? 1 : 0.72).opacity(shown ? 1 : 0)
            }.frame(width: 66, height: 66)
            Text(receipt.paid ? "Payment successful" : receipt.reversed ? "Payment reversed" : "Checkout cancelled")
                .font(AppFont.ui(23, weight: .semibold)).padding(.top, 20)
            Text(receipt.paid ? "Your account has been loaded with \(receipt.credits.formatted()) credits." :
                    receipt.reversed ? "Review the transaction in Billing." : "No credits were added. You can try again anytime.")
                .font(AppFont.ui(14)).foregroundStyle(Palette.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 9)
            if receipt.paid, let balance = receipt.balance {
                HStack {
                    Label("Available credits", systemImage: "circle.hexagongrid")
                        .font(AppFont.ui(14, weight: .medium))
                    Spacer()
                    Text(count.formatted()).monospacedDigit().font(AppFont.ui(22, weight: .semibold))
                        .accessibilityLabel(balance.formatted())
                }.padding(18).background(Palette.selected, in: RoundedRectangle(cornerRadius: 14)).padding(.top, 24)
            }
            Button("Done") { dismiss() }.buttonStyle(AppButtonStyle(primary: true))
                .keyboardShortcut(.defaultAction).padding(.top, 26)
        }.padding(34).frame(width: 408).foregroundStyle(Palette.text).background(Palette.background)
        .task {
            let end = receipt.balance ?? 0
            let start = max(0, end - receipt.credits)
            count = reduceMotion ? end : start
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.45)) { shown = true }
            guard !reduceMotion, receipt.paid, end > start else { return }
            do {
                try await Task.sleep(for: .milliseconds(310))
                for frame in 1...48 {
                    try await Task.sleep(for: .milliseconds(16))
                    let progress = 1 - pow(1 - Double(frame) / 48, 3)
                    count = start + Int(Double(end - start) * progress)
                }
            } catch { return }
        }
    }
}

extension LicenseEnvironment {
    static var paymentKey: String { "outloud.pendingCreditOrder." + mode + fixtureSuffix + (welcomeDemo ? ".welcome" : "") }
}

// Keep checking even if the customer leaves Billing or relaunches the app.
extension Notification.Name {
    static let creditOrderUpdated = Notification.Name("creditOrderUpdated")
}

struct CreditReturnMonitor: ViewModifier {
    @AppStorage(LicenseEnvironment.paymentKey) private var pending = ""
    @State private var receipt: CreditReceipt?
    @State private var refresh = 0

    func body(content: Content) -> some View {
        content
            .onOpenURL { url in
                guard url.absoluteString == "outloud://billing/return" else { return }
                NSApp.activate(ignoringOtherApps: true)
                refresh += 1
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh += 1 }
            .onReceive(NotificationCenter.default.publisher(for: .creditOrderUpdated)) { _ in refresh += 1 }
            .task(id: pending + String(refresh)) {
                guard let id = UUID(uuidString: String(pending.prefix(36))) else { return }
                let operation = pending
                var attempts = 0
                while !Task.isCancelled && operation == pending {
                    if LicenseController.shared.unlocked,
                       let result = try? await LicenseController.shared.order(id),
                       ["paid", "expired", "reversed"].contains(result.state) {
                        let usage = result.state == "paid" ? try? await ResearchClient().researchUsage() : nil
                        guard !Task.isCancelled, operation == pending else { return }
                        receipt = CreditReceipt(id: id, state: result.state, credits: result.credits ?? Int(operation.dropFirst(37)) ?? 0,
                                                balance: usage?.included == nil ? nil : usage?.available)
                        pending = ""
                        return
                    }
                    attempts += 1
                    do { try await Task.sleep(for: .seconds(attempts < 15 ? 5 : 30)) } catch { return }
                }
            }
            .sheet(item: $receipt) { CreditReceiptView(receipt: $0) }
    }
}
