import SwiftUI

struct SchedulePicker: View {
    let store: WorkspaceStore
    @State private var selected: UUID?
    @State private var error: String?
    @State private var syncing = false
    private var project: Project? { store.projects.first { $0.id == selected } ?? store.project ?? store.projects.first }
    var body: some View {
        SettingsPanel("Project schedules", "calendar") {
            if let project {
                Picker("Project", selection: Binding(get: { project.id }, set: { selected = $0; error = nil })) {
                    ForEach(store.projects) { item in Text(item.name).tag(item.id) }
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
