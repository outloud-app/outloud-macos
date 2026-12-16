import SwiftUI

struct SchedulePicker: View {
    let store: WorkspaceStore
    @State private var selected: UUID?
    @State private var error: String?
    @State private var syncing = false
    private var project: Project? { store.projects.first { $0.id == selected } ?? store.project ?? store.projects.first }
    var body: some View {
        SettingsSection("Project schedule") {
            if let project {
                HStack(spacing: 12) {
                    ProjectIdentityIcon(project: project, size: 38)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(project.name).font(AppFont.ui(16, weight: .medium)).lineLimit(1)
                        Text(project.productPlatform == "Mac" ? "macOS" : project.productPlatform ?? "Project")
                            .font(AppFont.ui(12)).foregroundStyle(Palette.secondary)
                    }
                    Spacer()
                    if store.projects.count > 1 {
                        Menu("Switch project") {
                            ForEach(store.projects) { item in
                                Button(item.name) { selected = item.id; error = nil }
                            }
                        }.fixedSize()
                    }
                }
                if let id = project.remoteResearchID {
                    ProjectResearchControls(store: store, id: id, settings: true).id(id)
                } else {
                    ProjectResearchControls(store: store, id: "", settings: true)
                    Text("Sync this project to save schedules. Syncing doesn’t run research or cost credits.")
                    Button("Sync project") { Task { await sync(project) } }.disabled(syncing)
                    if let error { Text(error).foregroundStyle(.orange) }
                }
            } else {
                ProjectResearchControls(store: store, id: "", settings: true)
                Text("Create a project to schedule refreshes. New projects use manual research until you choose a frequency.")
                Button("Create project") { store.goBack(); store.beginProjectCreation() }.buttonStyle(AppButtonStyle())
            }
        }
    }
    private func sync(_ project: Project) async {
        syncing = true
        defer { syncing = false }
        do {
            let id = try await ResearchClient().prepare(project)
            guard let index = store.projects.firstIndex(where: { $0.id == project.id && $0.remoteResearchID == nil }) else { return }
            store.projects[index].remoteResearchID = id
            if !store.persist() { error = store.persistenceError }
        } catch { self.error = error.localizedDescription }
    }
}
