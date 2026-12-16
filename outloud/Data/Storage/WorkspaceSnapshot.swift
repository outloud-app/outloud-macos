import Foundation

struct WorkspaceSnapshot: Codable {
    var version = 1
    var projects: [Project]
    var selectedProjectID: UUID?
    var references: [ReferenceItem]
    var savedIDs: Set<String>
    var drafts: [StudioDraft]
    var watchTargets: [WatchTarget]
}
