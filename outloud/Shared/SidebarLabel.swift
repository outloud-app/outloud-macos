import SwiftUI

struct SidebarLabel: View {
    let title, symbol: String
    let selected: Bool
    var collapsed = false
    var saved = 0
    var body: some View {
        HStack(spacing: 11) {
            Group {
                if symbol == "house" { HomeSidebarIcon() }
                else { Image(systemName: symbol).font(.system(size: 15, weight: .medium)) }
            }.frame(width: 19, height: 19)
            if !collapsed {
                Text(title).font(AppFont.ui(14, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
                if title == "Saved", saved > 0 { Text("\(saved)").font(AppFont.ui(11)).foregroundStyle(Palette.muted) }
            }
        }.foregroundStyle(Color(hex: 0x514D58))
            .padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading).frame(height: 37)
            .background(selected ? Color.white.opacity(0.73) : .clear, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? Color.white.opacity(0.85) : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 9))
            .animation(.easeInOut(duration: 0.18), value: selected)
    }
}
