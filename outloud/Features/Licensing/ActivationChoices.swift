import SwiftUI

enum ActivationChoice: String, CaseIterable {
    case license = "License", project = "New Project", purchase = "Purchase"
    var icon: String {
        switch self {
        case .license: "key.fill"
        case .project: "folder.fill.badge.plus"
        case .purchase: "bag.fill"
        }
    }
    var color: Color {
        switch self {
        case .license: Color(hex: 0x25B8B5)
        case .project: Color(hex: 0xF18E59)
        case .purchase: Color(hex: 0xEA6688)
        }
    }
}

struct ActivationChoices: View {
    @Binding var choice: ActivationChoice
    var canCreate = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: 10) {
            ForEach(ActivationChoice.allCases, id: \.self) { option in
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { choice = option }
                } label: {
                    VStack(spacing: 8) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 13).fill(choice == option ? Color.mint.opacity(0.1) : Color.white.opacity(0.07))
                            Image(systemName: option.icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                                .frame(width: 31, height: 31)
                                .background(LinearGradient(colors: [.white.opacity(0.48), .clear, .black.opacity(0.12)], startPoint: .top, endPoint: .bottom))
                                .background(option.color).clipShape(RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.4)))
                                .shadow(color: option.color.opacity(0.32), radius: 7, y: 3)
                        }.frame(height: 66)
                            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(choice == option ? Color.mint : .white.opacity(0.06), lineWidth: choice == option ? 2 : 1))
                        Text(option.rawValue).font(AppFont.ui(14, weight: choice == option ? .semibold : .medium))
                            .foregroundStyle(.white.opacity(choice == option ? 1 : 0.65))
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .disabled(option == .project && !canCreate)
                    .opacity(option == .project && !canCreate ? 0.34 : 1)
                    .saturation(option == .project && !canCreate ? 0 : 1)
                    .accessibilityAddTraits(choice == option ? .isSelected : [])
            }
        }
    }
}

struct PurchaseShine: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var moving = false
    var body: some View {
        Text("Purchase Outloud").foregroundStyle(.white.opacity(0.72))
            .overlay {
                if !reduceMotion {
                    LinearGradient(colors: [.clear,.white,.clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 58).rotationEffect(.degrees(14)).offset(x: moving ? 125 : -125)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .mask(Text("Purchase Outloud"))
                        .onAppear { withAnimation(.easeInOut(duration: 2.25).delay(0.45).repeatForever(autoreverses: false)) { moving = true } }
                }
            }
    }
}
