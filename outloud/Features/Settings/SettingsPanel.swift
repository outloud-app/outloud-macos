import SwiftUI

struct SettingsPanel<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder var content: () -> Content
    init(_ title: String, _ icon: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(Palette.mint)
                    .frame(width: 30, height: 30).background(Palette.mint.opacity(0.09), in: Circle())
                Text(title).font(AppFont.ui(16, weight: .semibold))
            }
            content()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(22)
            .background(Palette.conversationPaper.opacity(0.75), in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(Palette.border.opacity(0.68)))
    }
}

struct SettingValue: View {
    let label, value: String
    init(_ label: String, _ value: String) { self.label = label; self.value = value }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Palette.secondary)
            Spacer(minLength: 12)
            Text(value).font(AppFont.ui(14, weight: .medium)).multilineTextAlignment(.trailing).monospacedDigit()
        }
    }
}

extension WorkspaceSettingsSection {
    var subtitle: String {
        switch self {
        case .general: "Personalise the way Outloud feels on this Mac."
        case .license: "Your access, project limits and activation."
        case .usage: "One shared balance for research across your projects."
        case .billing: "Add credits, find receipts and manage payments."
        case .research: "Choose when Outloud looks for new opportunities."
        case .privacy: "Manage your projects and the data behind them."
        case .help: "An independent Mac app by Jimmy Wire."
        }
    }
}

extension ResearchClient.ResearchUsage {
    var available: Int { (included ?? 0) + (purchased ?? 0) }
    var resetLabel: String {
        guard let reset else { return "Unavailable" }
        return Date(timeIntervalSince1970: Double(reset)).formatted(date: .abbreviated, time: .shortened)
    }
}

struct SettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(AppFont.ui(16, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Divider()
            content()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
    }
}

struct SettingsGlyph: View {
    let name: String
    var tint: Color = Palette.mint
    var body: some View {
        Image(systemName: name).font(.system(size: 16, weight: .medium))
            .foregroundStyle(tint).frame(width: 36, height: 36)
            .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
            .accessibilityHidden(true)
    }
}

struct SettingsAction: View {
    let title: String
    let destination: URL
    init(_ title: String, destination: URL) {
        self.title = title
        self.destination = destination
    }
    var body: some View {
        Link(destination: destination) {
            HStack(spacing: 8) {
                Text(title)
                Image(systemName: destination.scheme == "mailto" ? "envelope" : "arrow.up.right")
            }.contentShape(Rectangle())
        }.buttonStyle(AppButtonStyle())
    }
}

struct SettingsLinkRow: View {
    let title, symbol: String
    let destination: URL
    init(_ title: String, symbol: String, destination: URL) {
        self.title = title
        self.symbol = symbol
        self.destination = destination
    }
    var body: some View {
        Link(destination: destination) {
            HStack(spacing: 14) {
                SettingsGlyph(name: symbol)
                Text(title).font(AppFont.ui(14, weight: .medium))
                Spacer()
                Image(systemName: "arrow.up.right").foregroundStyle(Palette.mint)
                    .frame(width: 29, height: 29).background(Palette.conversationPaper, in: Circle())
            }.frame(maxWidth: .infinity, minHeight: 40).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
