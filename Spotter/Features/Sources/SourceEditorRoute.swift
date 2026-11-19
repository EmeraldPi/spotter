import SpotterModels

enum SourceEditorRoute: Identifiable {
    case add
    case edit(SourceID)

    var id: String {
        switch self {
        case .add: "add"
        case .edit(let id): "edit-\(id.rawValue.uuidString)"
        }
    }
}
