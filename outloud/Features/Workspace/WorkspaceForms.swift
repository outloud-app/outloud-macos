import SwiftUI

struct SheetFrame<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 9) {
                Text(title).font(AppFont.ui(25, weight: .semibold)).tracking(-0.6)
                Text(subtitle).font(AppFont.ui(12)).foregroundStyle(Palette.secondary).lineSpacing(4)
            }
            content
        }.padding(30)
        }.frame(width: 510).frame(maxHeight: 700).fixedSize(horizontal: false, vertical: true).background(Palette.background)
            .foregroundStyle(Palette.text).preferredColorScheme(.light).tint(Palette.mint)
    }
}

struct FormInput: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var multiline = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(AppFont.ui(11, weight: .medium)).foregroundStyle(Palette.secondary)
            Group {
                if multiline { TextField(placeholder, text: $text, axis: .vertical).lineLimit(3...5) }
                else { TextField(placeholder, text: $text) }
            }.textFieldStyle(.plain).font(AppFont.ui(13)).padding(12)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.border))
        }
    }
}

struct ImportReferenceForm: View {
    @Bindable var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var url = ""
    @State private var note = ""
    @State private var platform: Platform = .web
    private var validURL: Bool {
        if url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        guard let value = URL(string: url.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = value.scheme?.lowercased() else { return false }
        return ["http", "https"].contains(scheme) && value.host != nil
    }
    var body: some View {
        SheetFrame(title: "Keep a useful reference.", subtitle: "Add a link and your own notes. This saves locally; it doesn't fetch or analyze the source.") {
            FormInput(label: "Title", placeholder: "What caught your attention?", text: $title)
            FormInput(label: "Source link · optional", placeholder: "https://", text: $url)
            if !validURL { Text("Use a complete http or https link.").font(AppFont.ui(11)).foregroundStyle(.orange) }
            Picker("Platform", selection: $platform) {
                ForEach(Platform.allCases) { Text($0.rawValue).tag($0) }
            }.font(AppFont.ui(12))
            FormInput(label: "Your notes", placeholder: "Paste the relevant text or describe what makes this useful.", text: $note, multiline: true)
            HStack {
                Button("Cancel") { dismiss() }.buttonStyle(AppButtonStyle()).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save reference") {
                    store.importReference(title: title, url: url.trimmingCharacters(in: .whitespacesAndNewlines), note: note, platform: platform)
                    dismiss()
                }.buttonStyle(AppButtonStyle(primary: true)).disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !validURL)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

struct NewDraftForm: View {
    @Bindable var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var format: DraftFormat = .xPost
    var body: some View {
        SheetFrame(title: "What do you want to make?", subtitle: "Start with a blank draft. No generation credits needed.") {
            FormInput(label: "Draft title", placeholder: "An idea worth sharing", text: $title)
            VStack(spacing: 8) {
                ForEach(DraftFormat.allCases) { value in
                    Button { format = value } label: {
                        HStack(spacing: 12) {
                            Image(systemName: value.symbol).frame(width: 20)
                            Text(value.rawValue)
                            Spacer()
                            if value == .image || value == .video {
                                Text(value == .image ? "Editable layout" : "Brief only").font(AppFont.ui(10)).foregroundStyle(Palette.muted)
                            }
                            Image(systemName: format == value ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(format == value ? Palette.mint : Palette.muted)
                        }.font(AppFont.ui(12)).padding(13).background(Palette.surface, in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(format == value ? Palette.mint.opacity(0.5) : Palette.border))
                    }.buttonStyle(.plain)
                }
            }
            HStack {
                Button("Cancel") { dismiss() }.buttonStyle(AppButtonStyle()).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Create draft") {
                    let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    let id = store.createDraft(title: trimmedTitle.isEmpty ? "Untitled draft" : trimmedTitle, format: format)
                    store.selectedReference = nil
                    store.page = .studio
                    dismiss()
                    store.editingDraftID = id
                }.buttonStyle(AppButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
            }
        }
    }
}

struct BrandColorPicker: View {
    @Binding var selection: BrandColor
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Project accent").font(AppFont.ui(11, weight: .medium)).foregroundStyle(Palette.secondary)
            HStack(spacing: 12) {
                ForEach(BrandColor.allCases) { value in
                    Button { selection = value } label: {
                        Circle().fill(value.color).frame(width: 26, height: 26)
                            .overlay {
                                if value == selection {
                                    Image(systemName: "checkmark").font(AppFont.ui(11, weight: .bold)).foregroundStyle(Palette.background)
                                }
                            }
                    }.buttonStyle(.plain).help(value.rawValue).accessibilityLabel(value.rawValue)
                }
                Text(selection.rawValue).font(AppFont.ui(11)).foregroundStyle(Palette.secondary)
            }
        }
    }
}

struct FollowingForm: View {
    @Bindable var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var platform: Platform = .x
    @State private var isAccount = true
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Text("Add source").font(AppFont.ui(23, weight: .semibold)).tracking(-0.5)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                        .frame(width: 27, height: 27).background(Palette.selected, in: Circle())
                }.buttonStyle(.plain).accessibilityLabel("Close").keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 4) {
                sourceType("Account", icon: "person.crop.circle", account: true)
                sourceType("Topic", icon: "number", account: false)
            }.padding(3).background(Palette.selected.opacity(0.57), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 6) {
                Text(isAccount ? "Username or profile link" : "Topic").font(AppFont.ui(13, weight: .medium))
                TextField(isAccount ? "@username" : "e.g. technical analysis", text: $name)
                    .textFieldStyle(.plain).font(AppFont.ui(15))
                    .padding(.horizontal, 12).frame(height: 39)
                    .background(Palette.background, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Palette.border))
            }
            HStack {
                Text("Platform").font(AppFont.ui(13, weight: .medium))
                Spacer()
                Picker("Platform", selection: $platform) {
                    ForEach(Platform.allCases.filter { !isAccount || $0 != .web }) { Text($0.rawValue).tag($0) }
                }.labelsHidden().fixedSize()
            }
            if let error {
                Label(error, systemImage: "exclamationmark.circle").font(AppFont.ui(12))
                    .foregroundStyle(Color(hex: 0x8F4B15)).accessibilityAddTraits(.updatesFrequently)
            }
            HStack {
                Spacer()
                Button("Add source") {
                    do {
                        try store.saveTarget(name: name, platform: platform, isAccount: isAccount)
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.buttonStyle(AppButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(22).frame(width: 400)
            .background(Palette.conversationPaper, in: RoundedRectangle(cornerRadius: 15))
        .onChange(of: isAccount) { _, account in if account && platform == .web { platform = .x } }
        .onChange(of: name) { _, _ in error = nil }
        .onChange(of: platform) { _, _ in error = nil }
    }
    private func sourceType(_ name: String, icon: String, account: Bool) -> some View {
        Button { isAccount = account } label: {
            Label(name, systemImage: icon).font(AppFont.ui(13, weight: isAccount == account ? .semibold : .medium))
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(isAccount == account ? Palette.background : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(isAccount == account ? .isSelected : [])
    }

}
